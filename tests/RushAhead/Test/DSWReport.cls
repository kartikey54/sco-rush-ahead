/// PDF reports organised from DeepSee Web widgets on the Rush Ahead report page, and IRIS BI access
/// for the Monday briefing dashboard (Open Exchange review, 2026-12-12).
Class RushAhead.Test.DSWReport Extends %UnitTest.TestCase
{

Parameter DASH = "Rush Ahead/Monday briefing.dashboard";

/// DeepSee Web and MDX2JSON are installed with the module (IPM dependency "dsw").
Method TestDSWInstalled()
{
    do $$$AssertTrue(##class(RushAhead.BI.DSWReport).HasDSW(), "MDX2JSON (DeepSee Web server side) is installed")
    new $namespace
    set $namespace = "%SYS"
    do $$$AssertTrue(##class(Security.Applications).Exists("/dsw"), "web application /dsw exists")
}

/// The dashboard viewer needs Analytics on the namespace web app, or it answers 403 Forbidden.
Method TestAnalyticsEnabled()
{
    set app = $zconvert("/csp/"_$namespace, "L")
    new $namespace
    set $namespace = "%SYS"
    set sc = ##class(Security.Applications).Get(app, .p)
    do $$$AssertStatusOK(sc, app_" exists")
    do $$$AssertEquals(+$get(p("DeepSeeEnabled")), 1, app_" has Analytics (DeepSee) enabled")
}

/// Every pivot runs its own query in the viewer and in DSW, not the empty "SELECT FROM cube".
Method TestPivotsRunTheirQuery()
{
    set dash = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(..#DASH, .sc)
    do $$$AssertTrue($isobject(dash), "dashboard opens")
    quit:'$isobject(dash)
    do $$$AssertTrue(dash.snapTo, "dashboard uses the snap grid, so widgets get their places")
    for i = 1:1:dash.widgets.Count() {
        set w = dash.widgets.GetAt(i)
        continue:w.type="portlet"
        set mdx = ""
        set sc = ##class(MDX2JSON.Dashboard).GetMdx(w.dataSource, .mdx)
        do $$$AssertTrue(mdx [ " ON 1", w.name_": DSW runs "_mdx)
    }
}

Method TestCatalog()
{
    set cat = ##class(RushAhead.BI.DSWReport).Catalog()
    set found = ""
    set it = cat.%GetIterator()
    while it.%GetNext(, .d) { set:d.dashboard=..#DASH found = d }
    do $$$AssertTrue($isobject(found), "Monday briefing is in the catalog")
    quit:'$isobject(found)
    do $$$AssertEquals(found.widgets.%Size(), 5, "five widgets")
    set w = found.widgets.%Get(1)
    do $$$AssertEquals(w.type, "barChart", "DSW widget type")
    do $$$AssertTrue(w.dswUrl [ "/dsw/index.html#/SC/Rush%20Ahead/Monday%20briefing.dashboard?widget=blockers", w.dswUrl)
}

Method TestSaveAndPrint()
{
    set def = {"name": "unit test pack", "title": "Unit test", "pages": [
        {"title": "One", "widgets": [{"dashboard": (..#DASH), "widget": "blockers", "size": "half"}, {"dashboard": (..#DASH), "widget": "byWeek", "size": "half"}]},
        {"title": "Two", "widgets": [{"dashboard": (..#DASH), "widget": "ordersByStore"}, {"dashboard": (..#DASH), "widget": "nope"}]}]}
    do $$$AssertEquals(##class(RushAhead.BI.DSWReport).Save(def), "", "saved")
    do $$$AssertEquals(##class(RushAhead.BI.DSWReport).Save({"name": "", "pages": [{}]}), "a report needs a name", "name required")
    set back = ##class(RushAhead.BI.DSWReport).Get("unit test pack")
    do $$$AssertEquals(back.pages.%Size(), 2, "two pages back")
    do $$$AssertEquals(back.pages.%Get(0).widgets.%Get(0).size, "half", "size kept")
    set data = ##class(RushAhead.BI.DSWReport).Data(back)
    set w = data.pages.%Get(0).widgets.%Get(0)
    do $$$AssertTrue((w.error = "") && (w.rows.%Size() > 0), "blockers has rows "_w.error)
    do $$$AssertEquals(data.pages.%Get(1).widgets.%Get(1).error, "no widget nope on "_..#DASH, "unknown widget reported, not fatal")
    set file = ##class(%File).TempFilename("pdf")
    set sc = ##class(RushAhead.BI.DSWReport).Print("unit test pack", file)
    do $$$AssertStatusOK(sc, "printed")
    set f = ##class(%Stream.FileBinary).%New()
    do f.LinkToFile(file)
    do $$$AssertEquals(f.Read(5), "%PDF-", "file is a PDF")
    set body = f.Read(2000000)
    do $$$AssertTrue($length(body, "/Type /Page ") - 1 = 2, "one PDF page per report page")
    kill f
    do ##class(%File).Delete(file)
    do ##class(RushAhead.BI.DSWReport).Delete("unit test pack")
    do $$$AssertTrue('$isobject(##class(RushAhead.BI.DSWReport).Get("unit test pack")), "deleted")
}

Method TestDefaultReport()
{
    set def = ##class(RushAhead.BI.DSWReport).Get("Monday pack")
    do $$$AssertTrue($isobject(def), "Monday pack is installed")
}

}
