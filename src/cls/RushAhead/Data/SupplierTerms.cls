/// What an expedite or an emergency order costs with each supplier (own dataset, supplierTerms.csv).
Class RushAhead.Data.SupplierTerms Extends %Persistent
{

Property SupplierId As %String [ Required ];

Property ExpediteFeeUSD As %Numeric(SCALE = 2);

Property EmergencyLeadDays As %Integer;

Property EmergencyPremiumPct As %Numeric(SCALE = 1);

Index SupplierIdx On SupplierId [ Unique ];

}
