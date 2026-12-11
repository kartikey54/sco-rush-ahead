"""Glue between IRIS (Embedded Python) and the pure-Python engine.

Every function takes the `iris` module as its first argument, so this file
imports nothing from IRIS itself and stays importable in plain Python.
"""
import json

from . import snapshot as snapmod

# SC_Data table -> columns the snapshot needs (SCO data model names)
SC_COLUMNS = {
    "Product": ["uid", "name", "type", "productCategory"],
    "BOM": ["productId", "itemId", "quantity", "isAlternate"],
    "ProductInventory": ["uid", "siteLocationId", "productId", "quantity", "quantityReserved", "expirationDate", "lotNumber"],
    "PurchaseOrder": ["uid", "supplierId", "orderStatus", "shipToLocationId", "requestedDeliveryDate"],
    "PurchaseOrderLine": ["uid", "purchaseOrderId", "productId", "quantity", "value"],
    "SupplyShipment": ["uid", "supplierId", "status", "destinationLocationId", "estimatedTimeOfArrival", "actualTimeOfArrival", "requestedTimeOfArrival", "committedTimeOfArrival"],
    "SupplyShipmentLine": ["uid", "supplyShipmentId", "purchaseOrderLineId", "productId", "quantityShipped"],
    "SalesOrder": ["uid", "customerId", "orderStatus", "requestedShipDate", "committedShipDate"],
    "SalesOrderLine": ["uid", "salesOrderId", "lineNumber", "productId", "quantity", "value"],
    "SalesShipmentLine": ["uid", "salesOrderLineId", "quantityShipped"],
    "DemandPlan": ["productId", "locationId", "startDate", "timeFrameDays", "quantity"],
    "Supplier": ["uid", "name"],
    "Customer": ["uid", "name"],
}


def rows(iris, sql, *args):
    stmt = iris.sql.prepare(sql)
    rs = stmt.execute(*args)
    return [list(r) for r in rs]


def _s(v):
    if v is None:
        return None
    s = str(v)
    return s if s != "" else None


def read_sc(iris):
    t = {}
    for table, cols in SC_COLUMNS.items():
        sql = "SELECT " + ", ".join(cols) + " FROM SC_Data." + table
        t[table] = [{c: _s(v) for c, v in zip(cols, r)} for r in rows(iris, sql)]
    return t


def read_extra(iris):
    extra = {"profiles": {}, "zones": {}, "lotZones": {}, "supplierTerms": {}}
    for p, life, sens, stale, zone in rows(iris, "SELECT PartId, ShelfLifeDays, HumiditySensitive, StaleDaysPer6h, ReceiveZone FROM RushAhead_Data.PartProfile"):
        extra["profiles"][p] = {"shelfLifeDays": life, "humiditySensitive": sens, "staleDaysPer6h": stale, "receiveZone": zone}
    for z, name, draft, limit in rows(iris, "SELECT ZoneId, Name, DraftFactor, RhLimitPct FROM RushAhead_Data.Zone"):
        extra["zones"][z] = {"name": name, "draftFactor": float(draft), "rhLimit": float(limit)}
    for inv, z in rows(iris, "SELECT InventoryId, ZoneId FROM RushAhead_Data.LotZone"):
        extra["lotZones"][inv] = z
    for s, fee, lead, prem in rows(iris, "SELECT SupplierId, ExpediteFeeUSD, EmergencyLeadDays, EmergencyPremiumPct FROM RushAhead_Data.SupplierTerms"):
        extra["supplierTerms"][s] = {"expediteFee": float(fee), "emergencyLeadDays": int(lead), "emergencyPremiumPct": float(prem)}
    return extra


def read_weather(iris, as_of, horizon_end):
    out = []
    for ts, rh in rows(iris, "SELECT HourStart, OutdoorRhPct FROM RushAhead_Data.WeatherHour WHERE HourStart >= ? ORDER BY HourStart",
                       as_of + " 00:00:00"):
        s = str(ts)[:16]
        if s[:10] <= horizon_end:
            out.append([s, float(rh)])
    return out


def build_snapshot(iris, as_of, horizon_end):
    snap = snapmod.build(read_sc(iris), read_extra(iris), read_weather(iris, as_of, horizon_end), as_of, horizon_end)
    return snap


def clear(iris, table):
    """DELETE every row; an empty table is not an error (SQLCODE 100 arrives as an exception)."""
    try:
        iris.sql.exec("DELETE FROM " + table)
    except Exception as e:
        if str(e).strip():
            raise


class Inserter:
    """INSERT rows given as dicts. Empty values are left out of the statement (Python None
    and "" do not reach IRIS SQL as NULL), one prepared statement per column shape."""

    def __init__(self, iris, table):
        self.iris, self.table, self.stmts = iris, table, {}

    def __call__(self, **row):
        pairs = [(k, v) for k, v in row.items() if v is not None and v != ""]
        shape = tuple(k for k, _ in pairs)
        st = self.stmts.get(shape)
        if st is None:
            st = self.iris.sql.prepare("INSERT INTO " + self.table + " (" + ", ".join(shape) + ") VALUES (" + ", ".join("?" for _ in shape) + ")")
            self.stmts[shape] = st
        st.execute(*[v for _, v in pairs])


def dumps(o):
    return json.dumps(o, separators=(",", ":"))
