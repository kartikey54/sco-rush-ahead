"""Plain-Python tests of the simulation engine (no IRIS needed).

    python3 scripts/fetch_dataset.py          # contest CSVs into .cache/dataset (once)
    python3 -m unittest discover -s tests/python -v
"""
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "src", "python"))

from rushahead import pdf, plan, sim, snapshot, weather  # noqa: E402

DATASET = os.path.join(ROOT, ".cache", "dataset")
OWN = os.path.join(ROOT, "data", "rush-ahead")


def tiny():
    """A two-part, one-basket warehouse small enough to check by hand."""
    return {
        "asOf": "2026-12-11", "horizonEnd": "2026-12-20",
        "parts": {"A": {"name": "A", "shelfLifeDays": 30, "humiditySensitive": 1, "staleDaysPer6h": 6.0, "receiveZone": "Z2", "unitCost": 1.0},
                  "B": {"name": "B", "shelfLifeDays": None, "humiditySensitive": 0, "staleDaysPer6h": 0, "receiveZone": "Z2", "unitCost": 2.0}},
        "baskets": {"K": {"name": "Kit", "price": 10.0, "bom": [["A", 1], ["B", 2]]}},
        "lots": [{"id": "a-old", "lot": "A1", "part": "A", "qty": 5, "expiry": "2027-01-05", "zone": "Z2"},
                 {"id": "a-new", "lot": "A2", "part": "A", "qty": 5, "expiry": "2027-02-01", "zone": "Z2"},
                 {"id": "a-short", "lot": "A3", "part": "A", "qty": 7, "expiry": "2026-12-25", "zone": "Z2"},
                 {"id": "b", "lot": "B1", "part": "B", "qty": 100, "expiry": None, "zone": "Z2"}],
        "inbound": [{"id": "in1", "kind": "po", "ref": "PO1", "supplier": "S", "part": "A", "qty": 20, "due": "2026-12-15"}],
        "lateness": {"S": [0.0]},
        "orders": [{"id": "o1", "store": "C", "due": "2026-12-12", "value": 60, "lines": [["K", 6]]},
                   {"id": "o2", "store": "C", "due": "2026-12-16", "value": 100, "lines": [["K", 10]]}],
        "forecast": [], "zones": {"Z1": {"name": "Damp", "draftFactor": 1.0, "rhLimit": 60}, "Z2": {"name": "Dry", "draftFactor": 0.1, "rhLimit": 60}},
        "weather": [["2026-12-16 %02d:00" % h, 95.0] for h in range(24)],
        "suppliers": {"S": "Supplier"}, "customers": {"C": "Store"},
    }


class TinyWarehouse(unittest.TestCase):
    def test_min_life_and_fefo(self):
        r = sim.simulate(tiny(), runs=1)
        lots = {l["id"]: l for l in r["lots"]}
        # A3 expires Dec 25: 14 days left on Dec 11 < 21, so it can never ship
        self.assertEqual(lots["a-short"]["wasteUnits"], 7)
        a = next(p for p in r["parts"] if p["part"] == "A")
        self.assertEqual(a["unshippableNow"], 7)
        # o1 needs 6 A on Dec 12 but only 5 usable (A1) + 5 (A2) = 10: ships on time
        o1 = next(o for o in r["orders"] if o["id"] == "o1")
        self.assertEqual(o1["pLate"], 0.0)

    def test_late_delivery_makes_order_late(self):
        s = tiny()
        s["lateness"] = {"S": [3.0]}       # PO arrives Dec 18 instead of Dec 15
        r = sim.simulate(s, runs=1)
        o2 = next(o for o in r["orders"] if o["id"] == "o2")
        self.assertEqual(o2["pLate"], 1.0)
        self.assertGreater(o2["expDaysLate"], 0)
        r2 = sim.simulate(s, {"expedite": ["in1"]}, runs=1)
        self.assertEqual(next(o for o in r2["orders"] if o["id"] == "o2")["pLate"], 0.0)

    def test_humidity_only_hits_damp_zone(self):
        s = tiny()
        base = sim.simulate(s, runs=1)
        s2 = tiny()
        s2["parts"]["A"]["receiveZone"] = "Z1"   # receipts go to the damp zone
        damp = sim.simulate(s2, runs=1)
        self.assertGreaterEqual(damp["summary"]["wasteUnits"], base["summary"]["wasteUnits"])
        moved = sim.simulate(s2, {"moveZones": {"Z1": "Z2"}}, runs=1)
        self.assertEqual(moved["summary"]["wasteUnits"], base["summary"]["wasteUnits"])

    def test_stock_never_negative(self):
        r = sim.simulate(tiny(), {"demandPct": 300}, runs=5)
        for rows in r["fan"].values():
            for _, p10, p50, p90 in rows:
                self.assertGreaterEqual(p10, 0)


@unittest.skipUnless(os.path.exists(os.path.join(DATASET, "salesOrders.csv")), "run scripts/fetch_dataset.py first")
class ContestData(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.snap = snapshot.from_csv(DATASET, OWN)
        cls.base = sim.simulate(cls.snap, runs=40)

    def test_snapshot_counts(self):
        self.assertEqual(len(self.snap["orders"]), 504)
        self.assertEqual(len(self.snap["parts"]), 16)
        self.assertEqual(len(self.snap["baskets"]), 8)
        self.assertEqual(len(self.snap["lots"]), 119)   # 120 lots, one is empty

    def test_repeatable(self):
        again = sim.simulate(self.snap, runs=40)
        self.assertEqual(self.base["summary"], again["summary"])

    def test_santas_short_and_emergency_order_helps(self):
        p = next(r for r in self.base["parts"] if r["part"] == "PART008")
        self.assertGreaterEqual(p["pShort"], 0.5)
        opts = plan.options_for_part(self.snap, self.base, "PART008", 40, 20261211)
        eo = [o for o in opts if o["kind"] == "emergency-order"]
        self.assertTrue(eo and eo[0]["protected"] > 0)

    def test_expediting_an_unneeded_part_changes_nothing(self):
        line = next(i for i in self.snap["inbound"] if i["part"] == "PART007" and i["due"] >= self.snap["asOf"])
        alt = sim.simulate(self.snap, {"expedite": [line["id"]]}, runs=40, keep_daily=False)
        d = sim.compare(self.base, alt)
        self.assertEqual(d["lateOrdersExpected"], 0)
        self.assertEqual(d["valueAtRisk"], 0)

    def test_slower_suppliers_more_late_orders(self):
        slow = sim.simulate(self.snap, {"supplierDelay": {s: 7 for s in self.snap["suppliers"]}}, runs=40, keep_daily=False)
        self.assertGreater(slow["summary"]["lateOrdersExpected"], self.base["summary"]["lateOrdersExpected"])


class Pieces(unittest.TestCase):
    def test_weather_merge_prefers_live(self):
        rec = [["2026-12-11 00:00", 50.0], ["2026-12-11 01:00", 51.0]]
        live = [["2026-12-11 01:00", 99.0, 1.0]]
        m = weather.merge(live, rec, "2026-12-11", "2026-12-11")
        self.assertEqual(m, [["2026-12-11 00:00", 50.0, "recorded"], ["2026-12-11 01:00", 99.0, "open-meteo"]])

    def test_pdf_is_valid(self):
        d = pdf.Doc("t")
        d.heading("Hello (world)", "sub")
        d.widget("W", ["", "A", "B"], [["x", 1, 2], ["y", 3.5, 4]])
        b = d.render("footer")
        self.assertTrue(b.startswith(b"%PDF-1.4"))
        self.assertTrue(b.rstrip().endswith(b"%%EOF"))
        self.assertIn(b"Hello \\(world\\)", b)


if __name__ == "__main__":
    unittest.main()


class DSWReportPdf(unittest.TestCase):
    """PDF reports of DeepSee Web widgets: each DSW widget type is drawn, one PDF page per report page."""

    def test_kinds(self):
        self.assertEqual(pdf.chart_kind("barChart"), "bar")
        self.assertEqual(pdf.chart_kind("columnChart"), "column")
        self.assertEqual(pdf.chart_kind("lineChart"), "line")
        self.assertEqual(pdf.chart_kind("pieChart"), "pie")
        self.assertEqual(pdf.chart_kind("pivot"), "table")
        self.assertEqual(pdf.chart_kind(None), "table")

    def test_pages(self):
        cols = ["", "Count", "Value"]
        rows = [["R%d" % i, 10 - i, 100 * i] for i in range(8)]
        doc = pdf.Doc("t")
        for title, types in (("One", ["pivot", "barChart", "columnChart"]), ("Two", ["lineChart", "pieChart"])):
            doc.page_title(title)
            doc.grid([{"title": t, "type": t, "size": "half" if k else "full", "columns": cols, "rows": rows} for k, t in enumerate(types)])
        out = doc.render("f")
        self.assertTrue(out.startswith(b"%PDF-"))
        self.assertEqual(out.count(b"/Type /Page "), 2)
