/// Rush Ahead REST API, web application /rushahead/api
Class RushAhead.API.REST Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter HandleCorsRequest = 0;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/health" Method="GET" Call="Health"/>
  <Route Url="/overview" Method="GET" Call="Overview"/>
  <Route Url="/whatif" Method="POST" Call="WhatIf"/>
  <Route Url="/plan" Method="GET" Call="Plan"/>
  <Route Url="/issues" Method="GET" Call="Issues"/>
  <Route Url="/issues/:uid/analyze" Method="POST" Call="Analyze"/>
  <Route Url="/issues/:uid/close" Method="POST" Call="Close"/>
  <Route Url="/refresh" Method="POST" Call="Refresh"/>
  <Route Url="/report.pdf" Method="GET" Call="Report"/>
  <Route Url="/bi/catalog" Method="GET" Call="BICatalog"/>
  <Route Url="/bi/reports" Method="GET" Call="BIReports"/>
  <Route Url="/bi/reports" Method="POST" Call="BISave"/>
  <Route Url="/bi/reports/:name" Method="GET" Call="BIReport"/>
  <Route Url="/bi/reports/:name/delete" Method="POST" Call="BIDelete"/>
  <Route Url="/bi/reports/:name/pdf" Method="GET" Call="BIPdf"/>
</Routes>
}

/// Every POST must carry the header "X-Rush-Ahead: 1" (the page sends it). A plain HTML form
/// or a cross-site text/plain POST cannot set a custom header, so other sites cannot drive it.
ClassMethod OnPreDispatch(pUrl As %String, pMethod As %String, ByRef pContinue As %Boolean) As %Status
{
    if (pMethod = "POST") && (%request.GetCgiEnv("HTTP_X_RUSH_AHEAD") = "") {
        set pContinue = 0
        set %response.Status = "403 Forbidden"
        set %response.ContentType = "application/json"
        write {"error": "POST requests need the header X-Rush-Ahead: 1"}.%ToJSON()
    }
    quit $$$OK
}

ClassMethod Health() As %Status
{
    &sql(SELECT COUNT(*) INTO :orders FROM RushAhead_Data.OrderRisk)
    &sql(SELECT COUNT(*) INTO :parts FROM RushAhead_Data.PartRisk)
    &sql(SELECT COUNT(*) INTO :lots FROM SC_Data.ProductInventory)
    write {"ok": 1, "app": "rush-ahead", "asOf": (##class(RushAhead.Config).AsOf()), "baselineRun": ($get(^RushAhead("baseline"))),
           "refreshed": ($get(^RushAhead("refreshed"))), "orderRiskRows": (+orders), "partRiskRows": (+parts), "inventoryLots": (+lots)}.%ToJSON()
    quit $$$OK
}

ClassMethod Overview() As %Status
{
    set o = {}.%FromJSON(##class(RushAhead.Sim.Engine).Overview())
    set o.issues = ##class(RushAhead.Issues).List()
    do o.%ToJSON()
    quit $$$OK
}

/// Body: {"scenario": {...levers...}, "runs": 60}
ClassMethod WhatIf() As %Status
{
    set body = ..Body()
    set scenario = $select($isobject(body.scenario): body.scenario.%ToJSON(), 1: "{}")
    set runs = $select(body.runs > 0: body.runs, 1: ##class(RushAhead.Config).#WHATIFRUNS)
    set out = ##class(RushAhead.Sim.Engine).WhatIf(scenario, runs, 0)
    do ..WriteLong(out)
    quit $$$OK
}

ClassMethod Plan() As %Status
{
    do ..WriteLong($get(^RushAhead("plan"), "{}"))
    quit $$$OK
}

ClassMethod Issues() As %Status
{
    write ##class(RushAhead.Issues).List($get(%request.Data("all", 1), 0)).%ToJSON()
    quit $$$OK
}

/// Runs the advisor for this issue now (through SCO's issue analysis when SCO accepts the
/// request; directly otherwise) and returns the issue with its scenarios.
ClassMethod Analyze(uid As %String) As %Status
{
    set r = ##class(RushAhead.Issues).Analyze(uid)
    if r.error '= "" { set %response.Status = "404 Not Found" write r.%ToJSON() quit $$$OK }
    // SCO's queue service picks the analysis up within a minute; wait up to 8 s, then run the
    // advisor directly on the same analysis row (same result, just sooner)
    set an = ##class(SC.Core.Data.Internal.IssueAnalysis).%OpenId(r.analysisId)
    for i = 1:1:16 {
        do an.%Reload()
        quit:(an.status="completed")||(an.status="failed")
        hang 0.5
    }
    if (an.status '= "completed") && (an.status '= "failed") {
        do ##class(RushAhead.Process.WhatIfAdvisor).Analyze(an, uid, ##class(RushAhead.Config).#PROCESSNAME)
        set r.direct = 1
    }
    set r.analysis = ##class(RushAhead.Issues).LatestAnalysis(an.issueId)
    write r.%ToJSON()
    quit $$$OK
}

ClassMethod Close(uid As %String) As %Status
{
    set body = ..Body()
    &sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
    if SQLCODE '= 0 { set %response.Status = "404 Not Found" write {"error": ("no issue "_uid)}.%ToJSON() quit $$$OK }
    set issue = ##class(SC.Data.Issue).%OpenId(id)
    set issue.status = "closed"
    set issue.closeTime = $zdatetime($horolog, 3)
    set issue.resolutionType = "manual"
    set issue.resolutionNote = $extract($select(body.note '= "": body.note, 1: "Handled from Rush Ahead"), 1, 512)
    set sc = issue.%Save()
    write {"uid": (uid), "closed": ($select(sc: 1, 1: $system.Status.GetErrorText(sc)))}.%ToJSON()
    quit $$$OK
}

ClassMethod Refresh() As %Status
{
    set body = ..Body()
    set live = $select(body.%IsDefined("liveWeather"): body.liveWeather, 1: 1)
    write ##class(RushAhead.Sim.Engine).Refresh(live).%ToJSON()
    quit $$$OK
}

/// The Monday briefing as PDF: headline numbers, the top actions, then every widget of the
/// IRIS BI dashboard "Rush Ahead/Monday briefing".
ClassMethod Report() As %Status
{
    set file = ##class(%File).TempFilename("pdf")
    set sc = ##class(RushAhead.BI.PDFReport).PrintDashboard("Rush Ahead/Monday briefing.dashboard", file, ..ReportExtra())
    if 'sc {
        set %response.Status = "500 Internal Server Error"
        write {"error": ($system.Status.GetErrorText(sc))}.%ToJSON()
        quit $$$OK
    }
    set %response.ContentType = "application/pdf"
    do %response.SetHeader("Content-Disposition", "inline; filename=""rush-ahead-monday-briefing.pdf""")
    set stream = ##class(%Stream.FileBinary).%New()
    do stream.LinkToFile(file)
    do stream.OutputToDevice()
    kill stream
    do ##class(%File).Delete(file)
    quit $$$OK
}

/// Dashboards and their widgets in the DeepSee Web widget model, for the report designer.
ClassMethod BICatalog() As %Status
{
    do ..WriteLong({"dsw": (##class(RushAhead.BI.DSWReport).HasDSW()), "namespace": ($namespace), "dashboards": (##class(RushAhead.BI.DSWReport).Catalog())}.%ToJSON())
    quit $$$OK
}

ClassMethod BIReports() As %Status
{
    write ##class(RushAhead.BI.DSWReport).List().%ToJSON()
    quit $$$OK
}

ClassMethod BIReport(name As %String) As %Status
{
    set def = ##class(RushAhead.BI.DSWReport).Get(name)
    if '$isobject(def) { set %response.Status = "404 Not Found" write {"error": ("no report "_name)}.%ToJSON() quit $$$OK }
    write def.%ToJSON()
    quit $$$OK
}

/// Body: {"name", "title", "subtitle", "pages": [{"title", "widgets": [{"dashboard", "widget", "size"}]}]}
ClassMethod BISave() As %Status
{
    set err = ##class(RushAhead.BI.DSWReport).Save(..Body())
    if err '= "" { set %response.Status = "400 Bad Request" write {"error": (err)}.%ToJSON() quit $$$OK }
    write {"saved": 1}.%ToJSON()
    quit $$$OK
}

ClassMethod BIDelete(name As %String) As %Status
{
    set sc = ##class(RushAhead.BI.DSWReport).Delete(name)
    write {"deleted": ($select(sc: 1, 1: 0))}.%ToJSON()
    quit $$$OK
}

/// The report as a PDF file: every page, every widget drawn as its DSW type.
ClassMethod BIPdf(name As %String) As %Status
{
    set file = ##class(%File).TempFilename("pdf")
    set sc = ##class(RushAhead.BI.DSWReport).Print(name, file)
    if 'sc {
        set %response.Status = "404 Not Found"
        write {"error": ($system.Status.GetErrorText(sc))}.%ToJSON()
        quit $$$OK
    }
    set safe = $translate($zconvert(name, "L"), " /\:*?""<>|", "----------")
    set %response.ContentType = "application/pdf"
    do %response.SetHeader("Content-Disposition", "inline; filename="""_safe_".pdf""")
    set stream = ##class(%Stream.FileBinary).%New()
    do stream.LinkToFile(file)
    do stream.OutputToDevice()
    kill stream
    do ##class(%File).Delete(file)
    quit $$$OK
}

ClassMethod ReportExtra() As %String
{
    set runId = $get(^RushAhead("baseline"))
    set run = $select(runId '= "": ##class(RushAhead.Data.Run).%OpenId(runId), 1: "")
    set s = $select($isobject(run): {}.%FromJSON(run.SummaryJson), 1: {})
    set extra = {"subtitle": ("CrunchCo Distribution, as of "_##class(RushAhead.Config).AsOf()_" to "_##class(RushAhead.Config).HorizonEnd()_". "_s.runs_" simulated runs of the warehouse, nothing changed."),
                 "tiles": [], "actions": [], "footer": ("Rush Ahead for SCO, baseline run "_runId_", "_$get(^RushAhead("refreshed")))}
    do extra.tiles.%Push(["Store orders on time", (s.onTimePct_"%"), (s.lateOrdersExpected_" of "_s.openOrders_" open orders late")])
    do extra.tiles.%Push(["Order value at risk", ("$"_$fnumber(s.valueAtRisk, ",", 0)), (s.ordersAtRisk_" orders late in most runs")])
    do extra.tiles.%Push(["Forecast baskets lost", ($fnumber(s.forecastLostBaskets, ",", 0)), ("$"_$fnumber(s.forecastLostRevenue, ",", 0)_" of revenue")])
    do extra.tiles.%Push(["Write-off to Jan 31", ("$"_$fnumber(s.wasteValue, ",", 0)), ("$"_$fnumber(s.unshippableNowValue, ",", 0)_" already too short-dated")])
    set plan = {}.%FromJSON($get(^RushAhead("plan"), "{}"))
    if $isobject(plan.options) {
        set it = plan.options.%GetIterator(), n = 0
        while it.%GetNext(, .o) && (n < 5) {
            continue:o.net<=0
            set n = n + 1
            do extra.actions.%Push([(o.title), ("Protects $"_$fnumber(o.protected, ",", 0)_" for $"_$fnumber(o.cost, ",", 0)_"; "_o.lateOrdersAvoided_" fewer late store orders. "_o.detail)])
        }
    }
    quit extra.%ToJSON()
}

ClassMethod Body() As %DynamicObject
{
    try {
        set body = {}.%FromJSON(%request.Content)
    } catch {
        set body = {}
    }
    quit $select($isobject($get(body)): body, 1: {})
}

/// Write a JSON string that may be longer than one write.
ClassMethod WriteLong(s As %String)
{
    for i = 1:30000:$length(s) { write $extract(s, i, i + 29999) }
}

}
