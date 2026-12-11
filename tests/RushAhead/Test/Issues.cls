/// Predicted problems become SCO issues, and the advisor writes priced options back to SCO.
Class RushAhead.Test.Issues Extends %UnitTest.TestCase
{

Method TestShortageIssueRaised()
{
    set uid = "RA-SHORT-PART008"
    &sql(SELECT status, processName, impactedObjectType, impactedObjectId INTO :status, :proc, :otype, :oid FROM SC_Data.Issue WHERE uid = :uid)
    do $$$AssertEquals(SQLCODE, 0, "issue "_uid_" exists")
    do $$$AssertEquals(proc, "RushAhead.WhatIfAdvisor", "SCO routes it to the advisor")
    do $$$AssertEquals(otype_" "_oid, "Product PART008", "impacted object is the part")
}

Method TestRaiseIsIdempotent()
{
    &sql(SELECT COUNT(*) INTO :before FROM SC_Data.Issue WHERE source = 'RushAhead')
    do ##class(RushAhead.Issues).Raise()
    &sql(SELECT COUNT(*) INTO :after FROM SC_Data.Issue WHERE source = 'RushAhead')
    do $$$AssertEquals(after, before, "raising twice does not duplicate issues ("_after_")")
}

Method TestAdvisorWritesActionScenarios()
{
    set uid = "RA-SHORT-PART008"
    &sql(SELECT ID INTO :issueId FROM SC_Data.Issue WHERE uid = :uid)
    set an = ##class(SC.Core.Data.Internal.IssueAnalysis).%New()
    set an.issueId = issueId
    set sc = ##class(RushAhead.Process.WhatIfAdvisor).Analyze(an, uid, "RushAhead.WhatIfAdvisor")
    do $$$AssertStatusOK(sc, "advisor ran")
    do $$$AssertEquals(an.status, "completed", "analysis completed")
    do $$$AssertTrue(an.scenarios.Count() >= 3, "do nothing + at least two options ("_an.scenarios.Count()_")")
    set rec = 0
    for i = 1:1:an.scenarios.Count() { set rec = rec + an.scenarios.GetAt(i).recommended }
    do $$$AssertEquals(rec, 1, "exactly one option recommended")
    do $$$AssertTrue(an.recommendation [ "Option", "recommendation text set: "_an.recommendation)
    do $$$AssertTrue(an.rootCauseAnalysis [ "Dark Chocolate Santas", "root cause names the part")
}

Method TestDampIssue()
{
    &sql(SELECT COUNT(*) INTO :n FROM SC_Data.Issue WHERE uid %STARTSWITH 'RA-DAMP-')
    do $$$AssertTrue(n >= 1, "at least one damp-spell issue from the humidity forecast ("_n_")")
}

}
