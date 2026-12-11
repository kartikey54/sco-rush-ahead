/// What the CrunchCo snapshot does not say about a part (own dataset, partProfiles.csv).
Class RushAhead.Data.PartProfile Extends %Persistent
{

Property PartId As %String [ Required ];

/// Shelf life of a freshly received lot, in days (empty = does not expire)
Property ShelfLifeDays As %Integer;

Property HumiditySensitive As %Boolean;

/// Shelf-life days lost for every 6 hours the lot sits in a zone above its RH limit
Property StaleDaysPer6h As %Numeric(SCALE = 2);

/// Zone new receipts of this part are put away in
Property ReceiveZone As %String;

Index PartIdIdx On PartId [ Unique ];

}
