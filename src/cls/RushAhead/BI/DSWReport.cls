/// PDF reports built from DeepSee Web (DSW) widgets on a Rush Ahead page, outside DeepSee Web.
/// (Ideas Portal DPI-I-282 asks for this inside DeepSee Web: that is the addon in src/dsw-addon.)
///
/// A report is a list of pages; each page holds widgets picked from any IRIS BI / DSW dashboard
/// in the namespace, in the order and size (full or half width) the user chose on
/// /rushahead/report.html. The page shows every widget live, rendered by DSW itself
/// (/dsw/index.html#/SC/<dashboard>?widget=<n>), and prints that view; the server prints the
/// same report to a PDF file, drawing each widget as its DSW type (bar, column, line, area,
/// pie chart or pivot table) from the same query DSW runs (MDX2JSON.Dashboard:GetMdx).
///   do ##class(RushAhead.BI.DSWReport).Print("Monday pack", "/tmp/monday.pdf")
Class RushAhead.BI.DSWReport
{

/// Every dashboard in this namespace with its widgets, in the DSW widget model
/// (index, name, title, type = DSW widget type, dataSource) and the DSW URL of each widget.
ClassMethod Catalog() As %DynamicArray
{
    set out = []
    kill names
    // embedded SQL: the dashboards this process can open (%OpenFolderItem checks access)
    &sql(DECLARE dc CURSOR FOR SELECT ID INTO :id FROM %DeepSee_Dashboard.Definition)
    &sql(OPEN dc)
    for { &sql(FETCH dc) quit:SQLCODE'=0
        set d = ##class(%DeepSee.Dashboard.Definition).%OpenId(id)
        continue:'$isobject(d)
        set:d.fullName'="" names(d.fullName) = ""
    }
    &sql(CLOSE dc)
    set n = "" for { set n = $order(names(n)) quit:n=""
        set d = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(n, .sc)
        continue:'$isobject(d)
        set o = {"dashboard": (n), "title": ($select(d.title '= "": d.title, 1: d.name)), "folder": (d.folderName), "dswUrl": (..DSWUrl(n)), "widgets": []}
        for i = 1:1:d.widgets.Count() {
            set w = d.widgets.GetAt(i)
            continue:w.type="portlet"
            do o.widgets.%Push({"index": (i - 1), "name": (w.name), "title": ($select(w.title '= "": w.title, 1: w.name)), "type": (..DSWType(w)), "dataSource": (w.dataSource), "dswUrl": (..DSWUrl(n, $select(w.name '= "": w.name, 1: i - 1)))})
        }
        do out.%Push(o)
    }
    quit out
}

/// DSW widget type: the IRIS BI widget subtype (barChart, columnChart, pivot, ...), as DSW's
/// widget-type service uses it; portlets and meters keep their own type.
ClassMethod DSWType(w As %DeepSee.Dashboard.Widget) As %String
{
    quit $select(w.subtype '= "": w.subtype, 1: w.type)
}

/// URL of a dashboard, or of one widget of it, in DeepSee Web (installed by IPM as module "dsw").
/// DSW matches the widget parameter against the widget name, so pass the name.
ClassMethod DSWUrl(dashboard As %String, widget As %String = "") As %String
{
    set u = "/dsw/index.html#/"_$namespace_"/"_$replace($zconvert(dashboard, "O", "URL"), "%2F", "/")
    set:widget'="" u = u_"?widget="_$zconvert(widget, "O", "URL")_"&disableContextMenu=1"
    quit u
}

/// Is DeepSee Web installed in this instance?
ClassMethod HasDSW() As %Boolean
{
    quit ##class(%Dictionary.CompiledClass).%ExistsId("MDX2JSON.Dashboard")
}

/// One widget of one dashboard with its data, ready to print.
/// ref: {"dashboard": "Folder/Name.dashboard", "widget": "<name or 0-based index>", "size": "full|half"}
ClassMethod Widget(ref As %DynamicObject, maxRows As %Integer = 12) As %DynamicObject
{
    set o = {"dashboard": (ref.dashboard), "widget": (ref.widget), "size": ($select(ref.size = "half": "half", 1: "full")), "columns": [], "rows": []}
    set:ref.title'="" o.title = ref.title
    set dash = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(ref.dashboard, .sc)
    if '$isobject(dash) { set o.error = "cannot open "_ref.dashboard quit o }
    set w = ""
    for i = 1:1:dash.widgets.Count() {
        set x = dash.widgets.GetAt(i)
        if (x.name = ref.widget) || ((ref.widget ? 1.N) && (ref.widget = (i - 1))) { set w = x quit }
    }
    if '$isobject(w) { set o.error = "no widget "_ref.widget_" on "_ref.dashboard quit o }
    set:o.title="" o.title = $select(w.title '= "": w.title, 1: w.name)
    set o.name = w.name, o.type = ..DSWType(w), o.dataSource = w.dataSource
    set o.dswUrl = ..DSWUrl(ref.dashboard, $select(w.name '= "": w.name, 1: i - 1))
    set ext = $zconvert($piece(w.dataSource, ".", *), "L")
    if ext '= "pivot" { set o.skipped = "only pivot-based widgets print ("_w.type_" "_w.dataSource_")" quit o }
    set pivot = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(w.dataSource, .sc)
    set:$isobject(pivot) o.caption = pivot.description
    // the query DSW runs for this widget (MDX2JSON), else IRIS BI's own
    set mdx = ""
    if ..HasDSW() { set sc = ##class(MDX2JSON.Dashboard).GetMdx(w.dataSource, .mdx) }
    if mdx = "" {
        set mdx = $select($isobject(pivot) && pivot.manualMode && (pivot.userMDX '= ""): pivot.userMDX, $isobject(pivot) && pivot.manualMode && (pivot.mdx '= ""): pivot.mdx, 1: ##class(%DeepSee.Utils).%GetMDXFromPivot(w.dataSource, .sc, 0))
    }
    if mdx = "" { set o.error = "no query for "_w.dataSource_" "_$select($data(sc): $system.Status.GetErrorText(sc), 1: "") quit o }
    set o.mdx = mdx
    set rs = ##class(%DeepSee.ResultSet).%New()
    set sc = rs.%PrepareMDX(mdx)
    set:sc sc = rs.%Execute()
    if 'sc { set o.error = $system.Status.GetErrorText(sc) quit o }
    set nCols = rs.%GetAxisSize(1), nRows = rs.%GetAxisSize(2)
    do o.columns.%Push("")
    for c = 1:1:nCols { kill lbl  do rs.%GetOrdinalLabel(.lbl, 1, c)  do o.columns.%Push($get(lbl(1))) }
    for r = 1:1:$select(nRows > maxRows: maxRows, 1: nRows) {
        kill lbl
        do rs.%GetOrdinalLabel(.lbl, 2, r)
        set row = [($get(lbl(1)))]
        for c = 1:1:nCols { set v = rs.%GetOrdinalValue(c, r)  do row.%Push($select(v = "": "", 1: +v)) }
        do o.rows.%Push(row)
    }
    set o.totalRows = nRows
    quit o
}

/// A saved report: {"name", "title", "subtitle", "pages": [{"title", "widgets": [ref, ...]}]}
ClassMethod Get(name As %String) As %DynamicObject
{
    set r = ##class(RushAhead.Data.PrintReport).NameIdxOpen(name)
    quit:'$isobject(r) ""
    quit {}.%FromJSON(r.Definition)
}

ClassMethod List() As %DynamicArray
{
    set out = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, Title, Saved FROM RushAhead_Data.PrintReport ORDER BY Name")
    while rs.%Next() { do out.%Push({"name": (rs.Name), "title": (rs.Title), "saved": (rs.Saved)}) }
    quit out
}

/// Save (create or replace) a report definition. Returns "" or an error message.
ClassMethod Save(def As %DynamicObject) As %String
{
    set name = $zstrip(def.name, "<>W")
    quit:name="" "a report needs a name"
    quit:$length(name)>80 "name too long"
    quit:'$isobject(def.pages)||(def.pages.%Size()=0) "a report needs at least one page"
    set clean = {"name": (name), "title": ($extract(def.title, 1, 120)), "subtitle": ($extract(def.subtitle, 1, 240)), "pages": []}
    set it = def.pages.%GetIterator()
    while it.%GetNext(, .p) {
        set page = {"title": ($extract(p.title, 1, 120)), "widgets": []}
        if $isobject(p.widgets) {
            set wit = p.widgets.%GetIterator()
            while wit.%GetNext(, .w) {
                continue:(w.dashboard="")||(w.widget="")
                do page.widgets.%Push({"dashboard": (w.dashboard), "widget": (w.widget), "size": ($select(w.size = "half": "half", 1: "full")), "title": ($extract(w.title, 1, 120))})
            }
        }
        do clean.pages.%Push(page)
    }
    set r = ##class(RushAhead.Data.PrintReport).NameIdxOpen(name)
    set:'$isobject(r) r = ##class(RushAhead.Data.PrintReport).%New(), r.Name = name
    set r.Title = clean.title, r.Definition = clean.%ToJSON(), r.Saved = $zdatetime($horolog, 3)
    set sc = r.%Save()
    quit $select(sc: "", 1: $system.Status.GetErrorText(sc))
}

ClassMethod Delete(name As %String) As %Status
{
    quit ##class(RushAhead.Data.PrintReport).NameIdxDelete(name)
}

/// The report with every widget's data, as the PDF prints it.
ClassMethod Data(def As %DynamicObject) As %DynamicObject
{
    set out = {"name": (def.name), "title": ($select(def.title '= "": def.title, 1: def.name)), "subtitle": (def.subtitle), "pages": []}
    set it = def.pages.%GetIterator()
    while it.%GetNext(, .p) {
        set page = {"title": (p.title), "widgets": []}
        set wit = p.widgets.%GetIterator()
        while wit.%GetNext(, .w) { do page.widgets.%Push(..Widget(w, $select(w.size = "half": 8, 1: 12))) }
        do out.pages.%Push(page)
    }
    quit out
}

/// Print a saved report (by name) or a definition (dynamic object) to a PDF file.
ClassMethod Print(report, file As %String) As %Status
{
    set def = $select($isobject(report): report, 1: ..Get(report))
    quit:'$isobject(def) $$$ERROR($$$GeneralError, "no report "_report)
    quit ..Render(..Data(def).%ToJSON(), file)
}

ClassMethod Render(dataJson As %String, file As %String) As %Status [ Language = python ]
{
import sys, json, iris
d = iris.cls("RushAhead.Config").PythonDir()
if d not in sys.path:
    sys.path.insert(0, d)
from rushahead import pdf
data = json.loads(dataJson)
doc = pdf.Doc(data.get("title") or "Report")
for n, page in enumerate(data["pages"]):
    title = page.get("title") or data.get("title") or ""
    sub = data.get("subtitle") if n == 0 else None
    if n == 0 and data.get("title") and page.get("title") and page["title"] != data["title"]:
        title = data["title"] + ": " + page["title"]
    doc.page_title(title, sub)
    doc.grid(page["widgets"])
with open(file, "wb") as f:
    f.write(doc.render("Printed from DeepSee Web widgets, report \"" + (data.get("name") or "") + "\""))
return 1
}

/// The report shipped with Rush Ahead: the Monday briefing dashboard organised on two pages.
ClassMethod SeedDefault() As %String
{
    set d = "Rush Ahead/Monday briefing.dashboard"
    set def = {"name": "Monday pack", "title": "Rush Ahead: Monday pack", "subtitle": "CrunchCo Distribution. DeepSee Web widgets from the Monday briefing dashboard, organised on two pages.",
        "pages": [
            {"title": "Store orders", "widgets": [
                {"dashboard": (d), "widget": "ordersByStore", "size": "full"},
                {"dashboard": (d), "widget": "blockers", "size": "half"},
                {"dashboard": (d), "widget": "byWeek", "size": "half"}]},
            {"title": "Stock", "widgets": [
                {"dashboard": (d), "widget": "partsShort", "size": "full"},
                {"dashboard": (d), "widget": "writeOff", "size": "full"}]}]}
    quit ..Save(def)
}

}
