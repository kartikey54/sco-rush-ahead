/// Storage zone of the warehouse (own dataset, data/rush-ahead/zones.csv).
Class RushAhead.Data.Zone Extends %Persistent
{

Property ZoneId As %String [ Required ];

Property Name As %String(MAXLEN = 100);

/// 0 = sealed room, 1 = open door: share of the outdoor humidity above 38% that reaches the zone
Property DraftFactor As %Numeric(SCALE = 2);

Property RhLimitPct As %Numeric(SCALE = 1);

Index ZoneIdIdx On ZoneId [ Unique ];

}
