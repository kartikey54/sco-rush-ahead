/// Loads the CrunchCo contest snapshot into the SCO data model (SC_Data.*) and the
/// Rush Ahead dataset into RushAhead_Data.*.
/// The contest CSVs are not kept in this repository: they are downloaded from the
/// sc-developer-contest-setup repository (pinned commit), as the organizers asked.
/// Idempotent: rows whose uid is already in SC_Data are skipped, so it is safe on an
/// instance where the contest data was already loaded another way.
Class RushAhead.Setup.Loader
{

Parameter FILES = "locations.csv,carriers.csv,suppliers.csv,customers.csv,products.csv,BOM.csv,demandPlan.csv,inventoryThresholds.csv,productInventory.csv,purchaseOrders.csv,purchaseOrderLines.csv,salesOrders.csv,salesOrderLines.csv,supplyShipments.csv,supplyShipmentLines.csv,salesShipments.csv,salesShipmentLines.csv";

ClassMethod Files() As %String
{
    quit ..#FILES
}

/// Download the contest CSVs into dir (skips files already there). Returns a JSON summary.
ClassMethod Download(dir As %String, baseUrl As %String = "") As %String [ Language = python ]
{
import json, os, urllib.request, iris
baseUrl = baseUrl or iris.cls("RushAhead.Config").DatasetUrl()
os.makedirs(dir, exist_ok=True)
files = iris.cls(__name__).Files().split(",")
got, have, failed = 0, 0, []
for f in files:
    path = os.path.join(dir, f)
    if os.path.exists(path) and os.path.getsize(path) > 0:
        have += 1
        continue
    try:
        req = urllib.request.Request(baseUrl + f, headers={"User-Agent": "rush-ahead/1.0"})
        with urllib.request.urlopen(req, timeout=60) as r, open(path + ".part", "wb") as out:
            out.write(r.read())
        os.replace(path + ".part", path)
        got += 1
    except Exception as e:
        failed.append(f + ": " + str(e)[:120])
return json.dumps({"downloaded": got, "alreadyThere": have, "failed": failed})
}

/// Contest CSV -> SC_Data table, header -> column. Parents before children (SC_Data has foreign keys).
ClassMethod Plan() As %String [ Language = python ]
{
import json
return json.dumps([
  ["locations.csv", "Location", {"ID":"uid","Name":"name","Type":"type","Status":"status","Street":"street","City":"city","State":"stateProvince","Country":"country","Zip":"postalCode","Coordinates":"coordinates"}],
  ["carriers.csv", "Carrier", {"ID":"uid","Name":"name","Type":"type","Status":"status"}],
  ["suppliers.csv", "Supplier", {"ID":"uid","Name":"name","Type":"type","Status":"status","PrimaryLocation":"primaryLocationId"}],
  ["customers.csv", "Customer", {"ID":"uid","Name":"name","Type":"type","Status":"status","PrimaryLocation":"primaryLocationId"}],
  ["products.csv", "Product", {"ID":"uid","Name":"name","Type":"type","Brand":"productBrand","Category":"productCategory","Family":"productFamily"}],
  ["BOM.csv", "BOM", {"bomid":"uid","ProductId":"productId","ItemId":"itemId","Parent Item Id":"parentItemId","Quantity":"quantity","Unit of Measure":"unitOfMeasure","Is Alternate":"isAlternate","SubstituteFor":"substituteFor"}],
  ["demandPlan.csv", "DemandPlan", {"ID":"uid","Product":"productId","Location":"locationId","StartDate":"startDate","PeriodLength":"timeFrameDays","Quantity":"quantity","QuantityUOM":"quantityUom"}],
  ["inventoryThresholds.csv", "InventoryThreshold", {"id":"uid","LocationId":"siteLocationId","ProductId":"productId","UpperThreshold":"quantityUpperThreshold","LowerThreshold":"quantityLowerThreshold"}],
  ["productInventory.csv", "ProductInventory", {"id":"uid","LocationId":"siteLocationId","ProductId":"productId","Quantity":"quantity","UoM":"quantityUom","ExpirationDate":"expirationDate"}],
  ["purchaseOrders.csv", "PurchaseOrder", {"ID":"uid","SupplierId":"supplierId","Status":"orderStatus","PlacedDate":"orderPlacedDate","ShipTo":"shipToLocationId","OrderValue":"orderValue","ValueCurrency":"orderCurrency","RequestShipDate":"requestedShipDate","RequestedDeliveryDate":"requestedDeliveryDate"}],
  ["purchaseOrderLines.csv", "PurchaseOrderLine", {"ID":"uid","OrderId":"purchaseOrderId","lineNumber":"lineNumber","ProductId":"productId","Quantity":"quantity","UoM":"unitOfMeasure","Status":"status","Value":"value","Currency":"valueCurrency"}],
  ["salesOrders.csv", "SalesOrder", {"ID":"uid","CustomerId":"customerId","Status":"orderStatus","PlacedDate":"orderPlacedDate","ShipTo":"shipToLocationId","OrderValue":"orderValue","ValueCurrency":"orderCurrency","RequestShipDate":"requestedShipDate","RequestedDeliveryDate":"requestedDeliveryDate","CommittedShipDate":"committedShipDate","CommittedDeliveryDate":"committedDeliveryDate"}],
  ["salesOrderLines.csv", "SalesOrderLine", {"ID":"uid","OrderId":"salesOrderId","lineNumber":"lineNumber","ProductId":"productId","Quantity":"quantity","UoM":"unitOfMeasure","Status":"status","Value":"value","Currency":"valueCurrency"}],
  ["supplyShipments.csv", "SupplyShipment", {"ID":"uid","SupplierId":"supplierId","Status":"status","CarrierID":"carrierId","OriginId":"originLocationId","DestinationId":"destinationLocationId","ShipDate":"actualShipDate","ETA":"estimatedTimeOfArrival","DeliveryDate":"actualTimeOfArrival","RequestedDeliveryDate":"requestedTimeOfArrival","CommittedDeliveryDate":"committedTimeOfArrival","TransportMode":"transportMode","LatestCoordinate":"latestCoordinate"}],
  ["supplyShipmentLines.csv", "SupplyShipmentLine", {"ID":"uid","ShipmentId":"supplyShipmentId","lineNumber":"lineNumber","OrderLineId":"purchaseOrderLineId","OrderId":"purchaseOrderId","OrderLineNumber":"purchaseOrderLineNumber","ProductId":"productId","Quantity":"quantityShipped","UoM":"unitOfMeasure"}],
  ["salesShipments.csv", "SalesShipment", {"ID":"uid","CustomerId":"customerId","Status":"status","CarrierID":"carrierId","OriginId":"originLocationId","DestinationId":"destinationLocationId","ShipDate":"actualShipDate","ETA":"estimatedTimeOfArrival","DeliveryDate":"actualTimeOfArrival","RequestedDeliveryDate":"requestedTimeOfArrival","CommittedDeliveryDate":"committedTimeOfArrival","TransportMode":"transportMode","LatestCoordinate":"latestCoordinate"}],
  ["salesShipmentLines.csv", "SalesShipmentLine", {"ID":"uid","ShipmentId":"salesShipmentId","lineNumber":"lineNumber","OrderLineId":"salesOrderLineId","OrderId":"salesOrderId","OrderLineNumber":"salesOrderLineNumber","ProductId":"productId","Quantity":"quantityShipped","UoM":"unitOfMeasure"}],
])
}

/// Load the contest CSVs in dir into SC_Data. Returns JSON with added/skipped/rejected per table.
ClassMethod LoadContest(dir As %String) As %String [ Language = python ]
{
import csv, json, os, iris

plan = json.loads(iris.cls(__name__).Plan())
report = {}

def norm(col, val):
    if val is None:
        return None
    val = val.strip()
    if val == "":
        return None
    if col == "isAlternate":
        return 1 if val.upper() in ("YES", "Y", "TRUE", "1") else 0
    if col == "latestCoordinate":
        # SCO rejects the raw 15-decimal value: keep 6 decimals
        try:
            lat, lon = [float(x) for x in val.split(",")]
            return f"{lat:.6f},{lon:.6f}"
        except ValueError:
            return None
    if col.endswith("Date") or col.endswith("Arrival") or col == "startDate":
        return val if len(val) > 10 else val + " 00:00:00"
    return val

for fname, table, mapping in plan:
    path = os.path.join(dir, fname)
    if not os.path.exists(path):
        report[table] = "missing " + fname
        continue
    cols = list(mapping.values())
    extra_cols = []
    if table == "ProductInventory":
        extra_cols = ["lotNumber", "status"]
    if table == "Location":
        extra_cols = ["latitude", "longitude"]
    allcols = cols + extra_cols
    existing = set(r[0] for r in iris.sql.exec(f"SELECT uid FROM SC_Data.{table}"))
    # Python None reaches IRIS SQL as "" (not NULL), which timestamp columns reject,
    # so each row is inserted with its non-empty columns only (one statement per shape).
    stmts = {}
    added = skipped = rejected = 0
    first_error = None
    with open(path, newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            vals = [norm(c, r.get(h)) for h, c in mapping.items()]
            uid = vals[0]
            if not uid or uid in existing:
                skipped += 1
                continue
            if table == "ProductInventory":
                vals += ["LOT-" + uid[:8].upper(), "Available"]
            if table == "Location":
                c = (r.get("Coordinates") or "").split(",")
                vals += [c[0].strip(), c[1].strip()] if len(c) == 2 else [None, None]
            pairs = [(c, v) for c, v in zip(allcols, vals) if v is not None]
            shape = tuple(c for c, _ in pairs)
            if shape not in stmts:
                stmts[shape] = iris.sql.prepare(f"INSERT INTO SC_Data.{table} ({', '.join(shape)}) VALUES ({', '.join('?' for _ in shape)})")
            try:
                stmts[shape].execute(*[v for _, v in pairs])
            except Exception as e:
                rejected += 1
                if first_error is None:
                    first_error = f"{uid}: {str(e)[:200]}"
                continue
            existing.add(uid)
            added += 1
    report[table] = {"added": added, "skipped": skipped, "rejected": rejected}
    if first_error:
        report[table]["firstError"] = first_error
return json.dumps(report)
}

/// Load data/rush-ahead (own dataset) into RushAhead_Data.*, replacing what was there.
ClassMethod LoadOwn(dir As %String) As %String [ Language = python ]
{
import csv, json, os, iris
def read(name):
    with open(os.path.join(dir, name), newline="", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))
out = {}
def reload(cls, table, cols, data):
    try:
        iris.sql.exec(f"DELETE FROM {table}")
    except Exception as e:
        if str(e).strip():
            raise
    # None would reach IRIS as an object reference: insert only the non-empty columns
    stmts = {}
    n = 0
    for r in data:
        pairs = [(c, v) for c, v in zip(cols, r) if v not in (None, "")]
        shape = tuple(c for c, _ in pairs)
        if shape not in stmts:
            stmts[shape] = iris.sql.prepare(f"INSERT INTO {table} ({', '.join(shape)}) VALUES ({', '.join('?' for _ in shape)})")
        stmts[shape].execute(*[v for _, v in pairs])
        n += 1
    return n
out["zones"] = reload("RushAhead.Data.Zone", "RushAhead_Data.Zone", ["ZoneId", "Name", "DraftFactor", "RhLimitPct"],
                      [[r["ZoneId"], r["Name"], r["DraftFactor"], r["RhLimitPct"]] for r in read("zones.csv")])
out["partProfiles"] = reload("RushAhead.Data.PartProfile", "RushAhead_Data.PartProfile", ["PartId", "ShelfLifeDays", "HumiditySensitive", "StaleDaysPer6h", "ReceiveZone"],
                             [[r["PartId"], r["ShelfLifeDays"], r["HumiditySensitive"], r["StaleDaysPer6DampHours"], r["ReceiveZone"]] for r in read("partProfiles.csv")])
out["lotZones"] = reload("RushAhead.Data.LotZone", "RushAhead_Data.LotZone", ["InventoryId", "ZoneId"],
                         [[r["InventoryId"], r["ZoneId"]] for r in read("lotZones.csv")])
out["supplierTerms"] = reload("RushAhead.Data.SupplierTerms", "RushAhead_Data.SupplierTerms", ["SupplierId", "ExpediteFeeUSD", "EmergencyLeadDays", "EmergencyPremiumPct"],
                              [[r["SupplierId"], r["ExpediteFeeUSD"], r["EmergencyLeadDays"], r["EmergencyPremiumPct"]] for r in read("supplierTerms.csv")])
return json.dumps(out)
}

}
