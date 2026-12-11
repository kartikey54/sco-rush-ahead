/// Projected risk per part from the current baseline run (source of cube RAPartRisk).
Class RushAhead.Data.PartRisk Extends %Persistent
{

Property RunId As %Integer;

Property PartId As %String;

Property PartName As %String(MAXLEN = 100);

/// Probability (0-1) the part runs short before the end of the horizon
Property PShort As %Numeric(SCALE = 3);

Property RiskBand As %String;

/// Median first day the part runs short, YYYY-MM-DD (empty = never)
Property FirstShortP50 As %String(MAXLEN = 10);

Property BasketsShort As %Numeric(SCALE = 1);

Property UnitsShort As %Numeric(SCALE = 1);

Property WasteUnits As %Numeric(SCALE = 1);

Property WasteValue As %Numeric(SCALE = 2);

Property UnshippableNow As %Numeric(SCALE = 1);

Property OnHand As %Numeric(SCALE = 1);

Index RunIdx On RunId;

}
