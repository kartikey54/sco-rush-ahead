/// One-step setup, run by the IPM module (module.xml) and so by the Docker build:
///   do ##class(RushAhead.Setup.Installer).Run("/usr/irissys/mgr/rushahead/")
/// 1. contest snapshot into SC_Data (downloaded from sc-developer-contest-setup; skipped if loaded)
/// 2. Rush Ahead dataset into RushAhead_Data
/// 3. web apps /rushahead (page) and /rushahead/api (REST)
/// 4. first refresh: humidity forecast, baseline simulation, cubes, SCO issues
/// 5. SCO production: the what-if advisor process and the 6-hourly refresh service
/// 6. Business KPIs registered with SCO
/// 7. IRIS BI and DeepSee Web: Analytics enabled on the namespace web app, BI items compiled,
///    the DeepSee Web addon "reportPages" installed into /dsw/addons (PDF reports inside DSW),
///    the "Monday pack" PDF report of DSW widgets saved
Class RushAhead.Setup.Installer
{

Parameter WEBAPP = "/rushahead";

Parameter APIAPP = "/rushahead/api";

Parameter ROLE = "RushAheadApp";

ClassMethod Run(appDir As %String, liveWeather As %Boolean = 1) As %Status
{
    set sc = $$$OK
    // IPM runs this inside a transaction; SCO and interoperability APIs commit on their own,
    // so remember the level and restore it before returning
    set tlevel = $tlevel
    try {
        set appDir = ##class(%File).NormalizeDirectory(appDir)
        set ^RushAhead("appDir") = appDir
        write "Rush Ahead setup from ", appDir, !

        write "1/7 contest snapshot: "
        &sql(SELECT COUNT(*) INTO :n FROM SC_Data.SalesOrder)
        if n < 100 {
            set dir = appDir_"cache/dataset/"
            set dl = {}.%FromJSON(##class(RushAhead.Setup.Loader).Download(dir))
            write dl.%ToJSON(), !, "    "
            if dl.failed.%Size() { $$$ThrowStatus($$$ERROR($$$GeneralError, "dataset download failed: "_dl.failed.%ToJSON())) }
            write ##class(RushAhead.Setup.Loader).LoadContest(dir), !
        } else {
            write "already in SC_Data (", n, " sales orders), not reloaded", !
        }

        write "2/7 own dataset: ", ##class(RushAhead.Setup.Loader).LoadOwn(appDir_"data/rush-ahead/"), !

        write "3/7 web apps", !
        set s = ..WebApps(appDir_"web/")
        write:'s "    ", $system.Status.GetErrorText(s), !
        set:'s sc = $system.Status.AppendStatus(sc, s)

        write "4/7 refresh (weather, baseline simulation, cubes, issues)", !
        set r = ##class(RushAhead.Sim.Engine).Refresh(liveWeather)
        if r.skipped '= "" { write "    ", r.skipped, ! } else {
        write "    weather: ", r.weather.%ToJSON(), !
        write "    baseline: run ", r.baseline.runId, " in ", r.baseline.seconds, " s: ", r.baseline.summary.%ToJSON(), !
        write "    cubes: ", r."cube_RAOrderRisk", " / ", r."cube_RAPartRisk", !
        write "    issues: ", r.issues.%Size(), !
        }

        write "5/7 production items", !
        set s = ..AddProductionItems()
        write "    ", $select(s: "ok", 1: $system.Status.GetErrorText(s)), !

        write "6/7 KPIs: ", ##class(RushAhead.Setup.KPIs).Install().%ToJSON(), !
        write "7/7 IRIS BI and DeepSee Web", !
        set s = ..BIAccess()
        write "    ", $select(s: "ok", 1: $system.Status.GetErrorText(s)), !
        set:'s sc = $system.Status.AppendStatus(sc, s)
        set s = ..InstallDSWAddon(appDir)
        write "    DeepSee Web addon reportPages: ", $select(s: "installed", 1: $system.Status.GetErrorText(s)), !
        set:'s sc = $system.Status.AppendStatus(sc, s)
        set err = ##class(RushAhead.BI.DSWReport).SeedDefault()
        write "    report ""Monday pack"": ", $select(err = "": "saved", 1: err), !
        &sql(SELECT COUNT(*) INTO :rows FROM RushAhead_Data.OrderRisk)
        if rows = 0 { $$$ThrowStatus($$$ERROR($$$GeneralError, "no baseline was produced (0 order-risk rows)")) }
        write "Done. Open http://localhost:52780/rushahead/index.html (Docker) or http://<host>:<port>/rushahead/index.html", !
    } catch ex {
        set sc = ex.AsStatus()
        write "Setup failed: ", $system.Status.GetErrorText(sc), !
    }
    while $tlevel < tlevel { tstart }
    quit sc
}

/// Web applications: the page (static files) and the REST API, unauthenticated for the demo,
/// both limited to one narrow role.
ClassMethod WebApps(webDir As %String) As %Status
{
    set ns = $namespace
    new $namespace
    set $namespace = "%SYS"
    set sc = $$$OK
    set resources = "%DB_"_ns_":RW,%DB_IRISLIB:R,%DeepSee_Portal:U,%DeepSee_Analyzer:U"
    if '##class(Security.Roles).Exists(..#ROLE) {
        set sc = ##class(Security.Roles).Create(..#ROLE, "Rush Ahead page and API", resources)
    } else {
        set p("Resources") = resources
        set sc = ##class(Security.Roles).Modify(..#ROLE, .p)
    }
    quit:'sc sc

    set target = ##class(%File).NormalizeDirectory($system.Util.ManagerDirectory()_"rushahead/web")
    set webDir = ##class(%File).NormalizeDirectory(webDir)
    if webDir '= target {
        do ##class(%File).CreateDirectoryChain(target)
        set rs = ##class(%File).FileSetFunc(webDir)
        while rs.%Next() {
            continue:rs.Type'="F"
            do ##class(%File).CopyFile(rs.Name, target_rs.ItemName, 1)
        }
    }

    set $namespace = ns
    for stmt = "GRANT SELECT ON SCHEMA SC_Data TO "_..#ROLE,
               "GRANT SELECT, INSERT, UPDATE ON SC_Data.Issue TO "_..#ROLE,
               "GRANT SELECT, INSERT, UPDATE ON SCHEMA SC_Core_Data_Internal TO "_..#ROLE,
               "GRANT SELECT ON SCHEMA SC_Core_Analytics_KPI TO "_..#ROLE,
               "GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA RushAhead_Data TO "_..#ROLE {
        set r = ##class(%SQL.Statement).%ExecDirect(, stmt)
        write:r.%SQLCODE<0 "    ", stmt, ": ", r.%Message, !
    }
    set $namespace = "%SYS"

    kill props
    set props("NameSpace") = ns, props("Path") = target, props("Description") = "Rush Ahead page"
    set props("AutheEnabled") = 64, props("MatchRoles") = ":"_..#ROLE, props("CookiePath") = ..#WEBAPP_"/"
    set props("ServeFiles") = 1, props("Recurse") = 1, props("Enabled") = 1
    set sc = $select(##class(Security.Applications).Exists(..#WEBAPP): ##class(Security.Applications).Modify(..#WEBAPP, .props), 1: ##class(Security.Applications).Create(..#WEBAPP, .props))
    quit:'sc sc

    kill props
    set props("NameSpace") = ns, props("DispatchClass") = "RushAhead.API.REST", props("Description") = "Rush Ahead REST API"
    set props("AutheEnabled") = 64, props("MatchRoles") = ":"_..#ROLE, props("Enabled") = 1
    set sc = $select(##class(Security.Applications).Exists(..#APIAPP): ##class(Security.Applications).Modify(..#APIAPP, .props), 1: ##class(Security.Applications).Create(..#APIAPP, .props))
    quit sc
}

/// Lets IRIS BI open the Monday briefing dashboard: the namespace's default web application
/// (/csp/sc) gets "Analytics" (DeepSee) enabled, otherwise the dashboard viewer answers
/// 403 Forbidden; the BI library items are recompiled so the folder items exist; DSW's
/// MDX2JSON application is pointed at this namespace when it is installed.
ClassMethod BIAccess() As %Status
{
    set ns = $namespace, sc = $$$OK
    // the pivots and the dashboard are folder items created when RushAhead.BI.Library compiles
    set s = $system.OBJ.Compile("RushAhead.BI.Library", "ck-d")
    set:'s sc = $system.Status.AppendStatus(sc, s)
    new $namespace
    set $namespace = "%SYS"
    set app = $zconvert("/csp/"_ns, "L")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM Security.Applications WHERE NameSpace = ? AND (DispatchClass IS NULL OR DispatchClass = '')", ns)
    kill apps
    set apps(app) = ""
    while rs.%Next() { set:rs.Name'="" apps(rs.Name) = "" }
    set a = "" for { set a = $order(apps(a)) quit:a=""
        continue:'##class(Security.Applications).Exists(a)
        continue:(a = ..#WEBAPP)
        kill p
        set s = ##class(Security.Applications).Get(a, .p)
        continue:'s
        // DeepSeeEnabled is the "Analytics" checkbox of the web application
        if 'p("DeepSeeEnabled") {
            kill q
            set q("DeepSeeEnabled") = 1
            set s = ##class(Security.Applications).Modify(a, .q)
            set:'s sc = $system.Status.AppendStatus(sc, s)
        }
    }
    quit sc
}

/// Name of the DeepSee Web addon (file reportPages.js, portlet DSW.Addons.reportPages).
Parameter DSWADDON = "reportPages";

/// Folder "addons" of the DeepSee Web web application (/dsw), "" when DSW is not installed.
ClassMethod DSWAddonsDir() As %String
{
    new $namespace
    set $namespace = "%SYS"
    quit:'##class(Security.Applications).Exists("/dsw") ""
    kill p
    set s = ##class(Security.Applications).Get("/dsw", .p)
    quit:'s ""
    quit:$get(p("Path"))="" ""
    quit ##class(%File).SubDirectoryName(##class(%File).NormalizeDirectory(p("Path")), "addons", 1)
}

/// Installs the DeepSee Web addon "reportPages" (PDF reports inside DSW, Ideas Portal DPI-I-282):
/// copies the built file into the addons folder of the /dsw web application, where DSW loads
/// every .js file as a widget type, and creates its portlet class DSW.Addons.reportPages with
/// MDX2JSON's own generator (the same call DSW makes when it starts).
ClassMethod InstallDSWAddon(dir As %String) As %Status
{
    set file = ..#DSWADDON_".js"
    set src = ##class(%File).NormalizeFilename("dsw-addon/"_file, dir)
    quit:'##class(%File).Exists(src) $$$ERROR($$$GeneralError, "addon file not found: "_src)
    set target = ..DSWAddonsDir()
    quit:target="" $$$ERROR($$$GeneralError, "DeepSee Web (/dsw) is not installed")
    if '##class(%File).DirectoryExists(target) {
        quit:'##class(%File).CreateDirectoryChain(target) $$$ERROR($$$GeneralError, "cannot create "_target)
    }
    quit:'##class(%File).CopyFile(src, target_file, 1) $$$ERROR($$$GeneralError, "cannot copy "_file_" to "_target)
    set class = "DSW.Addons."_..#DSWADDON
    if '##class(%Dictionary.CompiledClass).%ExistsId(class) {
        set sc = ##class(MDX2JSON.Utils).CreateAddonClass(class)
        quit:'sc sc
        set sc = $system.OBJ.Compile(class, "cuk-d")
        quit:'sc sc
    }
    quit $$$OK
}

/// Adds the advisor process and the refresh service to the running SCO production.
ClassMethod AddProductionItems() As %Status
{
    set sc = $$$OK
    try {
        set prodName = ##class(Ens.Director).GetActiveProductionName()
        set:prodName="" prodName = "SC.Core.BP.SCDefaultProduction"
        set prod = ##class(Ens.Config.Production).%OpenId(prodName)
        if '$isobject(prod) { set sc = $$$ERROR($$$GeneralError, "no production "_prodName) quit }
        kill have
        for i = 1:1:prod.Items.Count() { set have(prod.Items.GetAt(i).Name) = 1 }
        set changed = 0
        if '$data(have(##class(RushAhead.Config).#PROCESSNAME)) {
            set item = ##class(Ens.Config.Item).%New()
            set item.Name = ##class(RushAhead.Config).#PROCESSNAME
            set item.ClassName = "RushAhead.Process.WhatIfAdvisor"
            set item.PoolSize = 1, item.Enabled = 1
            set item.Comment = "Rush Ahead: re-simulates each resolution option of a Rush Ahead issue and writes them back as SCO action scenarios"
            do prod.Items.Insert(item)
            set changed = 1
        }
        if '$data(have("RushAhead.RefreshService")) {
            set item = ##class(Ens.Config.Item).%New()
            set item.Name = "RushAhead.RefreshService"
            set item.ClassName = "RushAhead.Interop.RefreshService"
            set item.PoolSize = 1, item.Enabled = 1
            set item.Comment = "Rush Ahead: every 6 h pulls the humidity forecast, re-runs the baseline, rebuilds cubes, raises issues"
            set s = ##class(Ens.Config.Setting).%New()
            set s.Name = "CallInterval", s.Target = "Adapter", s.Value = 21600
            do item.Settings.Insert(s)
            do prod.Items.Insert(item)
            set changed = 1
        }
        if changed {
            set sc = prod.%Save()
            quit:'sc
            set sc = prod.SaveToClass()
            quit:'sc
        }
        if ##class(Ens.Director).IsProductionRunning() {
            set sc = ##class(Ens.Director).UpdateProduction(30)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

}
