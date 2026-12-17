/// Prints an IRIS BI dashboard to PDF: every pivot widget on the dashboard becomes a
/// printed table with a bar for its first measure, in dashboard order, on as many pages
/// as needed. Works for any dashboard in any namespace with cube-based pivot widgets:
///   do ##class(RushAhead.BI.PDFReport).PrintDashboard("Rush Ahead/Monday briefing.dashboard", "/tmp/monday.pdf")
/// A server-side print of the dashboard. (The implementation of Ideas Portal DPI-I-282 is the
/// DeepSee Web addon in src/dsw-addon, not this class.)
/// No third-party library: the PDF is written by python/rushahead/pdf.py.
Class RushAhead.BI.PDFReport
{

/// The widgets of a dashboard with their pivot results, as JSON.
ClassMethod DashboardData(dashboard As %String, maxRows As %Integer = 15) As %DynamicObject
{
    set out = {"dashboard": (dashboard), "title": "", "widgets": []}
    set dash = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(dashboard, .sc)
    if '$isobject(dash) { set out.error = "cannot open "_dashboard_": "_$system.Status.GetErrorText($get(sc)) quit out }
    set out.title = $select(dash.title '= "": dash.title, 1: dash.name)
    // dashboard order = top-to-bottom, left-to-right
    kill order
    for i = 1:1:dash.widgets.Count() {
        set w = dash.widgets.GetAt(i)
        // portlets (the DeepSee Web report addon) have no query to print
        continue:w.type="portlet"
        set order(+w.homeRowL, +w.homeColL, i) = w
    }
    set r = "" for { set r = $order(order(r)) quit:r=""  set c = "" for { set c = $order(order(r, c)) quit:c=""  set i = "" for { set i = $order(order(r, c, i), 1, w) quit:i=""
        do out.widgets.%Push(..WidgetData(w, maxRows))
    } } }
    quit out
}

ClassMethod WidgetData(w As %DeepSee.Dashboard.Widget, maxRows As %Integer) As %DynamicObject
{
    set o = {"name": (w.name), "title": (w.title), "dataSource": (w.dataSource), "columns": [], "rows": []}
    if $zconvert($piece(w.dataSource, ".", *), "L") '= "pivot" { set o.skipped = "not a pivot" quit o }
    set pivot = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(w.dataSource, .sc)
    set:$isobject(pivot) o.caption = pivot.description
    // a pivot in manual (MDX) mode keeps its query in .mdx; otherwise IRIS BI builds it
    set mdx = $select($isobject(pivot) && pivot.manualMode && (pivot.userMDX '= ""): pivot.userMDX, $isobject(pivot) && pivot.manualMode && (pivot.mdx '= ""): pivot.mdx, 1: ##class(%DeepSee.Utils).%GetMDXFromPivot(w.dataSource, .sc, 0))
    set:'$data(sc) sc = $$$OK
    if 'sc || (mdx = "") { set o.error = $system.Status.GetErrorText(sc) quit o }
    set o.mdx = mdx
    set rs = ##class(%DeepSee.ResultSet).%New()
    set sc = rs.%PrepareMDX(mdx)
    set:sc sc = rs.%Execute()
    if 'sc { set o.error = $system.Status.GetErrorText(sc) quit o }
    set nCols = rs.%GetAxisSize(1), nRows = rs.%GetAxisSize(2)
    do o.columns.%Push("")
    for c = 1:1:nCols {
        kill lbl
        do rs.%GetOrdinalLabel(.lbl, 1, c)
        do o.columns.%Push($get(lbl(1)))
    }
    for r = 1:1:$select(nRows > maxRows: maxRows, 1: nRows) {
        kill lbl
        do rs.%GetOrdinalLabel(.lbl, 2, r)
        set row = [($get(lbl(1)))]
        for c = 1:1:nCols {
            set v = rs.%GetOrdinalValue(c, r)
            do row.%Push($select(v = "": "", 1: +v))
        }
        do o.rows.%Push(row)
    }
    set o.totalRows = nRows
    quit o
}

/// Print a dashboard to a PDF file. extraJson (optional) adds a headline row of tiles and
/// a list of actions above the widgets: {"subtitle":..., "tiles":[[label,value,note]], "actions":[[title, detail]]}
ClassMethod PrintDashboard(dashboard As %String, file As %String, extraJson As %String = "") As %Status
{
    set data = ..DashboardData(dashboard)
    quit:data.error'="" $$$ERROR($$$GeneralError, data.error)
    quit ..Render(data.%ToJSON(), extraJson, file)
}

ClassMethod Render(dataJson As %String, extraJson As %String, file As %String) As %Status [ Language = python ]
{
import sys, json, iris
d = iris.cls("RushAhead.Config").PythonDir()
if d not in sys.path:
    sys.path.insert(0, d)
from rushahead import pdf
data = json.loads(dataJson)
extra = json.loads(extraJson) if extraJson else {}
doc = pdf.Doc(data.get("title") or "IRIS BI dashboard")
doc.heading(data.get("title") or data["dashboard"], extra.get("subtitle") or ("IRIS BI dashboard " + data["dashboard"]))
if extra.get("tiles"):
    tiles = extra["tiles"]
    for i in range(0, len(tiles), 4):
        doc.tiles([tuple(t) for t in tiles[i:i + 4]])
if extra.get("actions"):
    doc.text(pdf.MARGIN, doc.y, extra.get("actionsTitle") or "Do this first", 12, True)
    doc.y -= 16
    for n, (title, detail) in enumerate(extra["actions"], 1):
        doc.need(30)
        doc.text(pdf.MARGIN, doc.y, str(n) + ".", 10, True, pdf.ACCENT)
        doc.text(pdf.MARGIN + 16, doc.y, pdf.fit(title, 10, pdf.PAGE_W - 2 * pdf.MARGIN - 16, True), 10, True)
        doc.y -= 12
        if detail:
            doc.text(pdf.MARGIN + 16, doc.y, pdf.fit(detail, 8.5, pdf.PAGE_W - 2 * pdf.MARGIN - 16), 8.5, False, pdf.MUTED)
            doc.y -= 14
    doc.y -= 8
for w in data["widgets"]:
    if w.get("error") or w.get("skipped"):
        doc.paragraph(w.get("title", "") + ": " + (w.get("error") or w.get("skipped")), 8, pdf.MUTED)
        continue
    cols = w["columns"]
    money = tuple(i for i, c in enumerate(cols) if "$" in c or "value" in c.lower())
    rows = w["rows"]
    if not rows:
        doc.paragraph(w["title"] + ": nothing to show.", 9, pdf.MUTED)
        continue
    caption = w.get("caption") or ""
    if w.get("totalRows", 0) > len(rows):
        caption += " (first " + str(len(rows)) + " of " + str(w["totalRows"]) + ")"
    doc.widget(w["title"] or w["name"], cols, rows, caption.strip(), 1, 15, money)
footer = extra.get("footer") or ("Printed from IRIS BI dashboard " + data["dashboard"])
with open(file, "wb") as f:
    f.write(doc.render(footer))
return 1
}

}
