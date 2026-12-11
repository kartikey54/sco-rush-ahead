/// Where each lot of SC_Data.ProductInventory is stored (own dataset, lotZones.csv).
Class RushAhead.Data.LotZone Extends %Persistent
{

Property InventoryId As %String(MAXLEN = 64) [ Required ];

Property ZoneId As %String;

Index InventoryIdx On InventoryId [ Unique ];

}
