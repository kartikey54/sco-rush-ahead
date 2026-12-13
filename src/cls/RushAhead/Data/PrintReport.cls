/// A PDF report organised from DeepSee Web widgets (RushAhead.BI.DSWReport).
Class RushAhead.Data.PrintReport Extends %Persistent
{

Property Name As %String(MAXLEN = 80) [ Required ];

Property Title As %String(MAXLEN = 120);

/// JSON: {"name", "title", "subtitle", "pages": [{"title", "widgets": [{"dashboard", "widget", "size", "title"}]}]}
Property Definition As %String(MAXLEN = "");

Property Saved As %String;

Index NameIdx On Name [ Unique ];

}
