/// The DeepSee Web addon "reportPages" (Ideas Portal DPI-I-282: organise the widgets of a
/// dashboard on lists and print them in a PDF file, inside DeepSee Web) is installed where
/// DSW loads addons, and the Monday briefing dashboard carries it.
/// The addon itself runs in the browser: tests/e2e/dsw-report.mjs drives it in DeepSee Web.
Class RushAhead.Test.DSWAddon Extends %UnitTest.TestCase
{

Parameter DASH = "Rush Ahead/Monday briefing.dashboard";

Method TestAddonFileInDSW()
{
    set dir = ##class(RushAhead.Setup.Installer).DSWAddonsDir()
    do $$$AssertTrue(dir '= "", "DeepSee Web has an addons folder: "_dir)
    set file = dir_"reportPages.js"
    do $$$AssertTrue(##class(%File).Exists(file), file_" is installed")
    do $$$AssertTrue(##class(%File).GetFileSize(file) > 20000, "the addon file is complete ("_##class(%File).GetFileSize(file)_" bytes)")
    // DSW's own addons are still there: we add a file, we do not replace the folder
    do $$$AssertTrue(##class(%File).Exists(dir_"htmlViewer.js"), "DSW's own addons are untouched")
}

Method TestPortletClass()
{
    do $$$AssertTrue(##class(%Dictionary.CompiledClass).%ExistsId("DSW.Addons.reportPages"), "portlet class DSW.Addons.reportPages is compiled")
    do $$$AssertTrue($classmethod("DSW.Addons.reportPages", "%Extends", "%DeepSee.Component.Portlet.abstractPortlet"), "it is an IRIS BI portlet")
}

/// What DeepSee Web gets from MDX2JSON for the dashboard: the addon widget with its default lists.
Method TestDashboardCarriesTheAddon()
{
    set dash = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(..#DASH, .sc)
    do $$$AssertTrue($isobject(dash), "dashboard opens")
    quit:'$isobject(dash)
    set found = "", names = ""
    for i = 1:1:dash.widgets.Count() {
        set w = dash.widgets.GetAt(i)
        if w.subtype = "DSW.Addons.reportPages" { set found = w } else { set names(w.name) = "" }
    }
    do $$$AssertTrue($isobject(found), "the dashboard has a DSW.Addons.reportPages widget")
    quit:'$isobject(found)
    do $$$AssertEquals(found.type, "portlet", "as a portlet")
    set obj = ##class(MDX2JSON.Dashboard).WidgetToProxyObject(found, "")
    do $$$AssertEquals(obj.type, "DSW.Addons.reportPages", "MDX2JSON gives DSW the addon as the widget type")
    set def = {}.%FromJSON(found.properties.GetAt("Data"))
    do $$$AssertEquals(def.lists.%Size(), 2, "default arrangement: two lists")
    set n = 0, bad = ""
    set li = def.lists.%GetIterator()
    while li.%GetNext(, .list) {
        set wi = list.widgets.%GetIterator()
        while wi.%GetNext(, .item) {
            set name = $select($isobject(item): item.name, 1: item)
            set n = n + 1
            set:'$data(names(name)) bad = bad_" "_name
        }
    }
    do $$$AssertEquals(n, 5, "all five widgets are on the lists")
    do $$$AssertEquals(bad, "", "every listed widget exists on the dashboard")
}

}
