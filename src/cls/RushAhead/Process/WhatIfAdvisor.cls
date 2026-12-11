/// SCO issue-analysis process for Rush Ahead issues (Issue.processName = "RushAhead.WhatIfAdvisor").
/// SCO's router sends an IssueAnalysisRequest; this process re-simulates the warehouse once
/// per resolution option and writes each option back into SCO as an action scenario
/// (cost impact, time impact, feasibility, recommended), plus root cause, impact and the
/// recommendation, so the options show up wherever SCO shows the issue's analysis.
///
/// costImpact  = what the option costs minus the value it protects, USD (negative = Sam comes out ahead)
/// timeImpact  = change in store-order days late over the horizon (negative = fewer days late)
/// feasibility = 1 (hard: needs others to agree) .. 5 (Sam can do it today)
Class RushAhead.Process.WhatIfAdvisor Extends Ens.BusinessProcess
{

Method OnRequest(pRequest As SC.Core.BP.Message.IssueAnalysisRequest, Output pResponse As Ens.Response) As %Status
{
    set pResponse = ##class(Ens.Response).%New()
    set analysis = ##class(SC.Core.Data.Internal.IssueAnalysis).%OpenId(pRequest.issueAnalysisId)
    quit:'$isobject(analysis) $$$ERROR($$$GeneralError, "Issue analysis "_pRequest.issueAnalysisId_" not found")
    quit ..Analyze(analysis, pRequest.issueId, pRequest.targetProcess)
}

/// Also callable directly (tests, REST): fills the analysis for issue uid.
ClassMethod Analyze(analysis As SC.Core.Data.Internal.IssueAnalysis, issueUid As %String, processName As %String = "") As %Status
{
    set sc = $$$OK
    try {
        set:processName'="" analysis.processName = processName
        if analysis.runSequence = "" {
            set issueId = analysis.issueId, seq = 0
            &sql(SELECT MAX(runSequence) INTO :seq FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = :issueId)
            set analysis.runSequence = $select(SQLCODE = 0: +seq + 1, 1: 1)
        }
        set analysis.status = analysis.#STATUSRUNNINGCUSTOMBP
        set analysis.statusMessage = "Rush Ahead: simulating options"
        set sc = analysis.%Save()
        quit:'sc

        set t0 = $zhorolog
        set adv = {}.%FromJSON(##class(RushAhead.Sim.Engine).Advise(issueUid))
        if adv.error '= "" { set sc = $$$ERROR($$$GeneralError, adv.error) quit }
        set sc = ..Apply(analysis, adv)
        quit:'sc
        set analysis.statusMessage = $extract("Rush Ahead: "_(adv.options.%Size() + 1)_" options, each simulated "_adv.runs_" times, in "_$fnumber($zhorolog - t0, "", 1)_" s", 1, 1024)
        set analysis.status = analysis.#STATUSCOMPLETED
        set sc = analysis.%Save()
    } catch ex {
        set sc = ex.AsStatus()
    }
    if 'sc {
        set analysis.status = analysis.#STATUSFAILED
        set analysis.statusMessage = $extract("Rush Ahead: "_$system.Status.GetErrorText(sc), 1, 1024)
        do analysis.%Save()
    }
    quit sc
}

/// Write the options into the analysis as SCO action scenarios. Option 0 is "do nothing".
ClassMethod Apply(analysis As SC.Core.Data.Internal.IssueAnalysis, adv As %DynamicObject) As %Status
{
    do analysis.scenarios.Clear()
    set best = "", bestNet = 0
    set it = adv.options.%GetIterator()
    while it.%GetNext(.i, .o) {
        if (o.net > bestNet) { set best = i, bestNet = o.net }
    }
    set s = ##class(SC.Core.Data.Internal.ActionScenario).%New()
    set s.optionNumber = "0", s.optionName = "Do nothing", s.costImpact = 0, s.timeImpact = 0, s.feasibility = 5
    set s.description = $extract("Baseline: "_adv.baseline.lateOrdersExpected_" late store orders expected, $"_$fnumber(adv.baseline.valueAtRisk, ",", 0)_" of orders at risk, $"_$fnumber(adv.baseline.forecastLostRevenue, ",", 0)_" forecast revenue lost.", 1, 512)
    set s.recommended = (best = "")
    do analysis.scenarios.Insert(s)
    set it = adv.options.%GetIterator()
    while it.%GetNext(.i, .o) {
        set s = ##class(SC.Core.Data.Internal.ActionScenario).%New()
        set s.optionNumber = i + 1
        set s.optionName = $extract($select(o.short '= "": o.short, 1: o.title), 1, 64)
        set s.costImpact = $fnumber(o.cost - o.protected, "", 2)
        set s.timeImpact = $fnumber(- o.lateOrderDaysSaved, "", 1)
        set s.feasibility = o.feasibility
        set s.recommended = (i = best)
        set s.description = $extract(o.title_". "_o.detail_" Protects $"_$fnumber(o.protected, ",", 0)_" for $"_$fnumber(o.cost, ",", 0)_"; "_o.lateOrdersAvoided_" fewer late orders.", 1, 512)
        set s.supportingData = $extract(o.scenario.%ToJSON(), 1, 512)
        do analysis.scenarios.Insert(s)
    }
    set analysis.rootCauseAnalysis = $extract(adv.cause, 1, 512)
    set analysis.impactAnalysis = $extract("If nothing changes ("_adv.runs_" simulated runs to "_adv.baseline.horizonEnd_"): "_adv.baseline.lateOrdersExpected_" late store orders, on-time "_adv.baseline.onTimePct_"%, $"_$fnumber(adv.baseline.wasteValue, ",", 0)_" written off, "_adv.baseline.forecastLostBaskets_" forecast baskets lost.", 1, 512)
    if best '= "" {
        set o = adv.options.%Get(best)
        set analysis.recommendation = $extract("Option "_(best + 1)_": "_o.title, 1, 128)
        set analysis.supportingData = $extract({"option": (best + 1), "net": (o.net), "scenario": (o.scenario)}.%ToJSON(), 1, 512)
    } else {
        set analysis.recommendation = "Option 0: do nothing; no option protects more than it costs"
    }
    quit analysis.%Save()
}

}
