"""Build a simulation snapshot from rows.

The same builder is used inside IRIS (rows come from SC_Data.* via SQL, see
RushAhead.Sim.Engine) and in plain tests (rows come from the contest CSVs, see
from_csv). Row dicts use SCO data-model column names.
"""
import csv
import os
from datetime import datetime

AS_OF = "2026-12-11"
HORIZON_END = "2027-01-31"
WAREHOUSE = "LOC-WARE-001"
OPEN_SO = ("Open", "PartialShip")
OPEN_PO = ("Open", "PartialShip")


def _f(x, default=0.0):
    try:
        return float(x)
    except (TypeError, ValueError):
        return default


def _day(x):
    if x is None:
        return None
    s = str(x).strip()
    return s[:10] if len(s) >= 10 else None


def _parse_ts(s):
    s = str(s).strip().replace("T", " ")
    for fmt, n in (("%Y-%m-%d %H:%M:%S", 19), ("%Y-%m-%d %H:%M", 16), ("%Y-%m-%d", 10)):
        try:
            return datetime.strptime(s[:n], fmt)
        except ValueError:
            continue
    return None


def _days_between(a, b):
    """b - a in days (float), both 'YYYY-MM-DD[ HH:MM[:SS]]'."""
    da, db = _parse_ts(a), _parse_ts(b)
    if da is None or db is None:
        return None
    return (db - da).total_seconds() / 86400.0


def build(t, extra, weather, as_of=AS_OF, horizon_end=HORIZON_END):
    """t: {table: [row dicts with SCO column names]}; extra: own dataset dicts; weather: [[ts, rh], ...]"""
    profiles = extra["profiles"]
    products = t["Product"]
    parts, baskets = {}, {}

    cost_sum, cost_n = {}, {}
    for l in t["PurchaseOrderLine"]:
        q = _f(l.get("quantity"))
        if q > 0:
            cost_sum[l["productId"]] = cost_sum.get(l["productId"], 0) + _f(l.get("value")) / q
            cost_n[l["productId"]] = cost_n.get(l["productId"], 0) + 1
    price_sum, price_n = {}, {}
    for l in t["SalesOrderLine"]:
        q = _f(l.get("quantity"))
        if q > 0:
            price_sum[l["productId"]] = price_sum.get(l["productId"], 0) + _f(l.get("value")) / q
            price_n[l["productId"]] = price_n.get(l["productId"], 0) + 1

    for p in products:
        uid = p["uid"]
        if (p.get("type") or "").lower() == "part":
            pr = profiles.get(uid, {})
            parts[uid] = {
                "name": p.get("name") or uid,
                "category": p.get("productCategory"),
                "shelfLifeDays": int(pr["shelfLifeDays"]) if pr.get("shelfLifeDays") not in (None, "") else None,
                "humiditySensitive": int(pr.get("humiditySensitive") or 0),
                "staleDaysPer6h": _f(pr.get("staleDaysPer6h")),
                "receiveZone": pr.get("receiveZone") or "Z-B",
                "unitCost": round(cost_sum.get(uid, 0) / cost_n[uid], 4) if cost_n.get(uid) else 0.0,
            }
        else:
            baskets[uid] = {"name": p.get("name") or uid,
                            "price": round(price_sum.get(uid, 0) / price_n[uid], 2) if price_n.get(uid) else 0.0,
                            "bom": []}
    for b in t["BOM"]:
        alt = str(b.get("isAlternate") or "0").upper() in ("1", "YES", "TRUE", "Y")
        if b["productId"] in baskets and not alt and b["itemId"] in parts:
            baskets[b["productId"]]["bom"].append([b["itemId"], _f(b.get("quantity"), 1.0)])
    baskets = {k: v for k, v in baskets.items() if v["bom"]}

    lot_zone = extra.get("lotZones", {})
    lots = []
    for r in t["ProductInventory"]:
        if r.get("siteLocationId") not in (None, "", WAREHOUSE):
            continue
        if r["productId"] not in parts:
            continue
        qty = _f(r.get("quantity")) - _f(r.get("quantityReserved"))
        if qty <= 0:
            continue
        lots.append({"id": r["uid"], "lot": r.get("lotNumber") or r["uid"][:8].upper(),
                     "part": r["productId"], "qty": qty, "expiry": _day(r.get("expirationDate")),
                     "zone": lot_zone.get(r["uid"]) or parts[r["productId"]]["receiveZone"]})

    # inbound: shipments in transit + purchase-order quantity not shipped yet
    ship_by_id = {s["uid"]: s for s in t["SupplyShipment"]}
    shipped_per_pol = {}
    inbound = []
    for l in t["SupplyShipmentLine"]:
        s = ship_by_id.get(l["supplyShipmentId"])
        if s is None:
            continue
        q = _f(l.get("quantityShipped"))
        if l.get("purchaseOrderLineId"):
            shipped_per_pol[l["purchaseOrderLineId"]] = shipped_per_pol.get(l["purchaseOrderLineId"], 0) + q
        delivered = (s.get("status") or "").lower() == "delivered" or s.get("actualTimeOfArrival")
        if delivered or s.get("destinationLocationId") not in (None, "", WAREHOUSE):
            continue
        if l["productId"] not in parts or q <= 0:
            continue
        due = _day(s.get("committedTimeOfArrival")) or _day(s.get("estimatedTimeOfArrival")) or _day(s.get("requestedTimeOfArrival"))
        if not due:
            continue
        inbound.append({"id": l["uid"], "kind": "shipment", "ref": s["uid"], "supplier": s.get("supplierId"),
                        "part": l["productId"], "qty": q, "due": due, "eta": _day(s.get("estimatedTimeOfArrival"))})
    po_by_id = {p["uid"]: p for p in t["PurchaseOrder"]}
    for l in t["PurchaseOrderLine"]:
        po = po_by_id.get(l["purchaseOrderId"])
        if po is None or po.get("orderStatus") not in OPEN_PO or l["productId"] not in parts:
            continue
        if po.get("shipToLocationId") not in (None, "", WAREHOUSE):
            continue
        rest = _f(l.get("quantity")) - shipped_per_pol.get(l["uid"], 0)
        due = _day(po.get("requestedDeliveryDate"))
        if rest <= 0 or not due:
            continue
        inbound.append({"id": l["uid"], "kind": "po", "ref": po["uid"], "supplier": po.get("supplierId"),
                        "part": l["productId"], "qty": rest, "due": due, "eta": None})

    part_suppliers = {}
    for l in t["PurchaseOrderLine"]:
        po = po_by_id.get(l["purchaseOrderId"])
        if po is not None and l["productId"] in parts:
            d = part_suppliers.setdefault(l["productId"], {})
            d[po.get("supplierId")] = d.get(po.get("supplierId"), 0) + 1

    lateness = {}
    for s in t["SupplyShipment"]:
        if s.get("actualTimeOfArrival") and s.get("committedTimeOfArrival"):
            d = _days_between(s["committedTimeOfArrival"], s["actualTimeOfArrival"])
            if d is not None:
                lateness.setdefault(s.get("supplierId"), []).append(round(d, 3))

    shipped_per_sol = {}
    for l in t["SalesShipmentLine"]:
        if l.get("salesOrderLineId"):
            shipped_per_sol[l["salesOrderLineId"]] = shipped_per_sol.get(l["salesOrderLineId"], 0) + _f(l.get("quantityShipped"))
    lines_by_order = {}
    for l in t["SalesOrderLine"]:
        lines_by_order.setdefault(l["salesOrderId"], []).append(l)
    orders = []
    for o in t["SalesOrder"]:
        if o.get("orderStatus") not in OPEN_SO:
            continue
        due = _day(o.get("committedShipDate")) or _day(o.get("requestedShipDate"))
        if not due:
            continue
        lines, value = [], 0.0
        for l in sorted(lines_by_order.get(o["uid"], []), key=lambda x: str(x.get("lineNumber"))):
            rest = _f(l.get("quantity")) - shipped_per_sol.get(l["uid"], 0)
            if rest > 0 and l["productId"] in baskets:
                lines.append([l["productId"], int(round(rest))])
                q = _f(l.get("quantity"))
                value += rest * (_f(l.get("value")) / q if q else baskets[l["productId"]]["price"])
        if lines:
            orders.append({"id": o["uid"], "store": o.get("customerId"), "due": due,
                           "value": round(value, 2), "lines": lines})

    forecast = []
    for r in t["DemandPlan"]:
        if r.get("productId") in baskets and r.get("locationId") in (None, "", WAREHOUSE):
            forecast.append({"basket": r["productId"], "start": _day(r.get("startDate")),
                             "days": int(_f(r.get("timeFrameDays"), 7) or 7), "qty": _f(r.get("quantity"))})

    return {
        "asOf": as_of, "horizonEnd": horizon_end,
        "parts": parts, "baskets": baskets, "lots": lots, "inbound": inbound,
        "lateness": lateness, "orders": orders, "forecast": forecast,
        "zones": extra["zones"], "weather": weather,
        "suppliers": {s["uid"]: s.get("name") or s["uid"] for s in t["Supplier"]},
        "supplierTerms": extra.get("supplierTerms", {}),
        "partSuppliers": part_suppliers,
        "customers": {c["uid"]: c.get("name") or c["uid"] for c in t.get("Customer", [])},
    }


# ---------------------------------------------------------------- own dataset
def read_extra(folder):
    def rows(name):
        p = os.path.join(folder, name)
        if not os.path.exists(p):
            return []
        with open(p, newline="", encoding="utf-8-sig") as f:
            return list(csv.DictReader(f))
    return {
        "profiles": {r["PartId"]: {"shelfLifeDays": r["ShelfLifeDays"], "humiditySensitive": r["HumiditySensitive"],
                                   "staleDaysPer6h": r["StaleDaysPer6DampHours"], "receiveZone": r["ReceiveZone"]}
                     for r in rows("partProfiles.csv")},
        "zones": {r["ZoneId"]: {"name": r["Name"], "draftFactor": float(r["DraftFactor"]), "rhLimit": float(r["RhLimitPct"])}
                  for r in rows("zones.csv")},
        "lotZones": {r["InventoryId"]: r["ZoneId"] for r in rows("lotZones.csv")},
        "supplierTerms": {r["SupplierId"]: {"expediteFee": float(r["ExpediteFeeUSD"]), "emergencyLeadDays": int(r["EmergencyLeadDays"]),
                                            "emergencyPremiumPct": float(r["EmergencyPremiumPct"])}
                          for r in rows("supplierTerms.csv")},
        "weatherRecorded": [[r["Time"], float(r["OutdoorRhPct"])] for r in rows("weatherRecorded.csv")],
    }


# contest CSV header -> SCO column (only the columns the simulation reads)
CSV_MAP = {
    "Product": ("products.csv", {"ID": "uid", "Name": "name", "Type": "type", "Category": "productCategory"}),
    "BOM": ("BOM.csv", {"ProductId": "productId", "ItemId": "itemId", "Quantity": "quantity", "Is Alternate": "isAlternate"}),
    "ProductInventory": ("productInventory.csv", {"id": "uid", "LocationId": "siteLocationId", "ProductId": "productId", "Quantity": "quantity", "ExpirationDate": "expirationDate"}),
    "PurchaseOrder": ("purchaseOrders.csv", {"ID": "uid", "SupplierId": "supplierId", "Status": "orderStatus", "ShipTo": "shipToLocationId", "RequestedDeliveryDate": "requestedDeliveryDate"}),
    "PurchaseOrderLine": ("purchaseOrderLines.csv", {"ID": "uid", "OrderId": "purchaseOrderId", "ProductId": "productId", "Quantity": "quantity", "Value": "value"}),
    "SupplyShipment": ("supplyShipments.csv", {"ID": "uid", "SupplierId": "supplierId", "Status": "status", "DestinationId": "destinationLocationId", "ETA": "estimatedTimeOfArrival", "DeliveryDate": "actualTimeOfArrival", "RequestedDeliveryDate": "requestedTimeOfArrival", "CommittedDeliveryDate": "committedTimeOfArrival"}),
    "SupplyShipmentLine": ("supplyShipmentLines.csv", {"ID": "uid", "ShipmentId": "supplyShipmentId", "OrderLineId": "purchaseOrderLineId", "ProductId": "productId", "Quantity": "quantityShipped"}),
    "SalesOrder": ("salesOrders.csv", {"ID": "uid", "CustomerId": "customerId", "Status": "orderStatus", "RequestShipDate": "requestedShipDate", "CommittedShipDate": "committedShipDate"}),
    "SalesOrderLine": ("salesOrderLines.csv", {"ID": "uid", "OrderId": "salesOrderId", "lineNumber": "lineNumber", "ProductId": "productId", "Quantity": "quantity", "Value": "value"}),
    "SalesShipmentLine": ("salesShipmentLines.csv", {"ID": "uid", "OrderLineId": "salesOrderLineId", "Quantity": "quantityShipped"}),
    "DemandPlan": ("demandPlan.csv", {"Product": "productId", "Location": "locationId", "StartDate": "startDate", "PeriodLength": "timeFrameDays", "Quantity": "quantity"}),
    "Supplier": ("suppliers.csv", {"ID": "uid", "Name": "name"}),
    "Customer": ("customers.csv", {"ID": "uid", "Name": "name"}),
}


def read_contest_csv(folder):
    t = {}
    for table, (fname, mapping) in CSV_MAP.items():
        with open(os.path.join(folder, fname), newline="", encoding="utf-8-sig") as f:
            t[table] = [{col: (r.get(h) or "").strip() or None for h, col in mapping.items()} for r in csv.DictReader(f)]
    return t


def from_csv(contest_dir, extra_dir, weather=None):
    extra = read_extra(extra_dir)
    return build(read_contest_csv(contest_dir), extra, weather if weather is not None else extra["weatherRecorded"])
