/// One simulation run: the baseline (nightly and on refresh) or a what-if Sam tried.
Class RushAhead.Data.Run Extends %Persistent
{

Property Kind As %String(VALUELIST = ",baseline,whatif");

Property CreatedAt As %TimeStamp [ InitialExpression = {$zdatetime($horolog, 3)} ];

Property Runs As %Integer;

Property ScenarioJson As %String(MAXLEN = 4000);

Property SummaryJson As %String(MAXLEN = 4000);

/// Full result (orders, parts, stock fan chart, lots) as JSON
Property ResultJson As %Stream.GlobalCharacter;

Index KindIdx On Kind;

}
