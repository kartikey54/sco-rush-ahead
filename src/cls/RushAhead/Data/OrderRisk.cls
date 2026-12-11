/// Projected risk per open store order from the current baseline run (source of cube RAOrderRisk).
Class RushAhead.Data.OrderRisk Extends %Persistent
{

Property RunId As %Integer;

Property OrderId As %String(MAXLEN = 64);

Property StoreId As %String;

Property StoreName As %String(MAXLEN = 100);

/// Committed ship date, YYYY-MM-DD
Property DueDate As %String(MAXLEN = 10);

/// "Week of YYYY-MM-DD" (Monday); overdue orders count in this week
Property DueWeek As %String(MAXLEN = 20);

Property OrderValue As %Numeric(SCALE = 2);

/// Probability (0-1) the order does not ship by its committed ship date (or today, if already overdue)
Property PLate As %Numeric(SCALE = 3);

Property RiskBand As %String;

Property ExpDaysLate As %Numeric(SCALE = 2);

/// Part that most often stops the order from shipping
Property BlockedBy As %String;

Property BlockedByName As %String(MAXLEN = 100);

Index RunIdx On RunId;

}
