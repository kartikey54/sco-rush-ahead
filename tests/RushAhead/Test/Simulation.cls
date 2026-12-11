/// The simulation behaves like a warehouse: levers move the numbers the right way.
Class RushAhead.Test.Simulation Extends %UnitTest.TestCase
{

Method Run(scenario As %DynamicObject, runs As %Integer = 30) As %DynamicObject
{
    quit {}.%FromJSON(##class(RushAhead.Sim.Engine).WhatIf(scenario.%ToJSON(), runs, 0))
}

Method TestSameLeversSameAnswer()
{
    set a = ..Run({})
    set b = ..Run({})
    do $$$AssertEquals(a.summary.%ToJSON(), b.summary.%ToJSON(), "seeded runs are repeatable")
    do $$$AssertEquals(a.delta.lateOrdersExpected, 0, "no levers = no change against the baseline")
}

Method TestMoreDemandMeansMoreLostBaskets()
{
    set r = ..Run({"demandPct": 150})
    do $$$AssertTrue(r.delta.forecastLostBaskets > 0, "150% of plan loses more forecast baskets (+"_r.delta.forecastLostBaskets_")")
}

Method TestSlowerSuppliersHurt()
{
    set r = ..Run({"supplierDelay": {"SUP-0001": 7, "SUP-0002": 7, "SUP-0003": 7, "SUP-0004": 7, "SUP-0005": 7, "SUP-0006": 7}})
    do $$$AssertTrue(r.delta.lateOrdersExpected >= 0, "a week of extra slip never makes fewer orders late ("_r.delta.lateOrdersExpected_")")
    do $$$AssertTrue(r.delta.valueAtRisk > 0, "and puts more order value at risk (+"_r.delta.valueAtRisk_")")
}

Method TestShorterMinimumLifeWastesLess()
{
    set r = ..Run({"minLifeDays": 14})
    do $$$AssertTrue(r.delta.wasteValue < 0, "accepting 14 days instead of 21 writes off less ("_r.delta.wasteValue_")")
}

Method TestStormWastesMoreAndDryingHelps()
{
    set storm = ..Run({"weather": "storm"})
    do $$$AssertTrue(storm.delta.wasteValue > 0, "a wetter month writes off more soft goods (+"_storm.delta.wasteValue_")")
    set dry = ..Run({"weather": "storm", "dehumidify": ["Z-A", "Z-DOCK"]})
    do $$$AssertTrue(dry.summary.wasteValue < storm.summary.wasteValue, "dehumidifiers recover part of it")
}

Method TestEmergencyOrderFillsTheGap()
{
    set base = ..Run({})
    set it = base.parts.%GetIterator(), part = ""
    while it.%GetNext(, .p) { if p.part = "PART008" { set part = p } }
    do $$$AssertTrue($isobject(part) && (part.pShort >= 0.5), "Dark Chocolate Santas run short in the baseline")
    set r = ..Run({"extraSupply": [{"part": "PART008", "qty": 15000, "arrive": "2026-12-15"}]})
    set it = r.parts.%GetIterator(), after = ""
    while it.%GetNext(, .p) { if p.part = "PART008" { set after = p } }
    do $$$AssertTrue(after.basketsShort < part.basketsShort, "15,000 more Santas on Dec 15 cut the baskets short ("_part.basketsShort_" -> "_after.basketsShort_")")
}

Method TestFefoAndMinimumLife()
{
    // no lot that is too short-dated today may be used: units unshippable today are written off on day 1
    set r = ..Run({}, 10)
    set it = r.parts.%GetIterator()
    while it.%GetNext(, .p) {
        if p.part = "PART003" { do $$$AssertTrue(p.unshippableNow > 0, "short-dated cookies are written off on day 1 ("_p.unshippableNow_")") }
    }
}

}
