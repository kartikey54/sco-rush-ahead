/// The install loaded the data and produced a baseline, cubes, KPIs and BI items.
Class RushAhead.Test.Setup Extends %UnitTest.TestCase
{

Method TestContestDataLoaded()
{
    &sql(SELECT COUNT(*) INTO :n FROM SC_Data.SalesOrder)
    do $$$AssertTrue(n >= 3620, "SC_Data.SalesOrder has the 3,620 contest orders ("_n_")")
    &sql(SELECT COUNT(*) INTO :n FROM SC_Data.ProductInventory)
    do $$$AssertTrue(n >= 120, "120 inventory lots ("_n_")")
}

Method TestOwnDatasetLoaded()
{
    &sql(SELECT COUNT(*) INTO :n FROM RushAhead_Data.Zone)
    do $$$AssertEquals(n, 4, "4 storage zones")
    &sql(SELECT COUNT(*) INTO :n FROM RushAhead_Data.PartProfile)
    do $$$AssertEquals(n, 16, "16 part profiles")
    &sql(SELECT COUNT(*) INTO :n FROM RushAhead_Data.LotZone)
    do $$$AssertEquals(n, 120, "every lot has a zone")
    &sql(SELECT COUNT(*) INTO :n FROM RushAhead_Data.WeatherHour)
    do $$$AssertTrue(n >= 52 * 24, "an hourly humidity value for every hour to Jan 31 ("_n_")")
}

Method TestBaselineStored()
{
    // wait for a refresh that may be running (the production service), read a stable state
    lock +^RushAhead("refresh"):180
    set runId = $get(^RushAhead("baseline"))
    do $$$AssertTrue(runId '= "", "baseline run recorded")
    set run = ##class(RushAhead.Data.Run).%OpenId(runId)
    do $$$AssertTrue($isobject(run), "run row exists")
    set s = {}.%FromJSON(run.SummaryJson)
    do $$$AssertEquals(s.openOrders, 504, "504 open store orders simulated")
    do $$$AssertTrue((s.onTimePct > 0) && (s.onTimePct <= 100), "on-time % in range ("_s.onTimePct_")")
    &sql(SELECT COUNT(*) INTO :n FROM RushAhead_Data.OrderRisk WHERE RunId = :runId)
    do $$$AssertEquals(n, 504, "one risk row per open order")
    &sql(SELECT COUNT(*) INTO :n FROM RushAhead_Data.PartRisk WHERE RunId = :runId)
    do $$$AssertEquals(n, 16, "one risk row per part")
    lock -^RushAhead("refresh")
}

Method TestCubesAndKPIs()
{
    for cube = "RAOrderRisk", "RAPartRisk" {
        do $$$AssertTrue(##class(%DeepSee.Utils).%CubeExists(cube), cube_" exists")
        set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM ["_cube_"]")
        do $$$AssertTrue($isobject(rs) && (rs.%GetOrdinalValue(1, 1) > 0), cube_" has facts")
    }
    for kpi = "RAOrdersAtRiskPct", "RAValueAtRisk", "RAProjectedWriteOff", "RAPartsAtRisk" {
        do $$$AssertTrue(##class(RushAhead.Setup.KPIs).Exists(kpi), kpi_" registered with SCO")
    }
    // the KPI's numerator agrees with the risk table it is built from
    set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM [RAOrderRisk] WHERE [risk].[H1].[band].&[High]")
    &sql(SELECT COUNT(*) INTO :n FROM RushAhead_Data.OrderRisk WHERE RiskBand = 'High')
    do $$$AssertEquals(rs.%GetOrdinalValue(1, 1), n, "cube count of high-risk orders = table count ("_n_")")
}

}
