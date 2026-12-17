/// The IRIS BI dashboard prints to PDF on the server.
Class RushAhead.Test.Report Extends %UnitTest.TestCase
{

Method TestDashboardData()
{
    set d = ##class(RushAhead.BI.PDFReport).DashboardData("Rush Ahead/Monday briefing.dashboard")
    do $$$AssertEquals(d.error, "", "dashboard opens")
    do $$$AssertEquals(d.widgets.%Size(), 5, "five widgets with a query (the DSW report addon is skipped)")
    set it = d.widgets.%GetIterator()
    while it.%GetNext(, .w) {
        do $$$AssertTrue((w.error = "") && (w.rows.%Size() > 0), w.title_": "_w.rows.%Size()_" rows "_w.error)
    }
}

Method TestPrintPdf()
{
    set file = ##class(%File).TempFilename("pdf")
    set sc = ##class(RushAhead.BI.PDFReport).PrintDashboard("Rush Ahead/Monday briefing.dashboard", file, ##class(RushAhead.API.REST).ReportExtra())
    do $$$AssertStatusOK(sc, "printed")
    set f = ##class(%Stream.FileBinary).%New()
    do f.LinkToFile(file)
    do $$$AssertEquals(f.Read(5), "%PDF-", "file is a PDF")
    do $$$AssertTrue(f.Size > 3000, "PDF has content ("_f.Size_" bytes)")
    kill f
    do ##class(%File).Delete(file)
}

}
