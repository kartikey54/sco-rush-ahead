/// Runs the Rush Ahead simulation inside IRIS with Embedded Python.
/// The engine itself is plain Python in python/rushahead (copied to <mgr>/rushahead/python):
/// sim.py (day-by-day Monte Carlo), plan.py (options, each re-simulated), snapshot.py
/// (SC_Data rows -> model), weather.py (Open-Meteo + recorded winter), pdf.py (printing).
Class RushAhead.Sim.Engine
{

/// Pull the outdoor humidity for the warehouse: the live Open-Meteo forecast (16 days)
/// when reachable, the recorded winter from the own dataset for every other hour.
ClassMethod IngestWeather(live As %Boolean = 1) As %String [ Language = python ]
{
import sys, json, os, csv, iris
cfg = iris.cls("RushAhead.Config")
d = cfg.PythonDir()
if d not in sys.path:
    sys.path.insert(0, d)
from rushahead import weather, irisglue
as_of, end = cfg.AsOf(), cfg.HorizonEnd()
rec_path = os.path.join(cfg.AppDir(), "data", "rush-ahead", "weatherRecorded.csv")
recorded = []
with open(rec_path, newline="") as f:
    for r in csv.DictReader(f):
        recorded.append([r["Time"], float(r["OutdoorRhPct"])])
live_rows, error = [], None
if live:
    lat, lon = 40.26407, -76.79541
    loc = irisglue.rows(iris, "SELECT latitude, longitude FROM SC_Data.Location WHERE uid = ?", cfg.Warehouse())
    if loc and loc[0][0] not in (None, "") and loc[0][1] not in (None, ""):
        lat, lon = float(loc[0][0]), float(loc[0][1])
    try:
        live_rows = weather.fetch_forecast(lat, lon)
    except Exception as e:
        error = str(e)[:200]
merged = weather.merge(live_rows, recorded, as_of, end)
irisglue.clear(iris, "RushAhead_Data.WeatherHour")
st = iris.sql.prepare("INSERT INTO RushAhead_Data.WeatherHour (HourStart, OutdoorRhPct, Source) VALUES (?, ?, ?)")
for t, rh, src in merged:
    st.execute(t + ":00", rh, src)
out = {"hours": len(merged), "live": sum(1 for r in merged if r[2] == "open-meteo"),
       "recorded": sum(1 for r in merged if r[2] == "recorded"), "error": error}
iris.gref("^RushAhead")["weather"] = json.dumps(out)
return json.dumps(out)
}

/// Build the model input from SC_Data + RushAhead_Data and keep it for what-ifs.
ClassMethod Snapshot() As %String [ Language = python ]
{
import sys, iris
cfg = iris.cls("RushAhead.Config")
d = cfg.PythonDir()
if d not in sys.path:
    sys.path.insert(0, d)
from rushahead import irisglue
snap = irisglue.build_snapshot(iris, cfg.AsOf(), cfg.HorizonEnd())
s = irisglue.dumps(snap)
iris.gref("^RushAhead")["snap"] = s
return s
}

/// Baselines kept for what-if comparisons are only valid for the current snapshot.
ClassMethod ClearCache()
{
    kill ^RushAhead("base")
}

/// The baseline: what happens if Sam changes nothing. Stores the run, the per-part and
/// per-order risk rows the cubes read, and the ranked Rush plan.
ClassMethod RunBaseline(runs As %Integer = 200) As %String [ Language = python ]
{
import sys, json, time, iris
cfg = iris.cls("RushAhead.Config")
d = cfg.PythonDir()
if d not in sys.path:
    sys.path.insert(0, d)
from rushahead import sim, plan, irisglue
t0 = time.time()
iris.cls(__name__).ClearCache()
snap = json.loads(iris.cls(__name__).Snapshot())
res = sim.simulate(snap, None, runs=runs)
g = iris.gref("^RushAhead")

run = iris.cls("RushAhead.Data.Run")._New()
run.Kind = "baseline"
run.Runs = runs
run.ScenarioJson = "{}"
run.SummaryJson = irisglue.dumps(res["summary"])
body = irisglue.dumps(res)
for i in range(0, len(body), 30000):
    run.ResultJson.Write(body[i:i + 30000])
sc = run._Save()
run_id = int(run._Id())

def band(p):
    return "High" if p >= 0.5 else ("Watch" if p >= 0.2 else "Low")

irisglue.clear(iris, "RushAhead_Data.PartRisk")
ins = irisglue.Inserter(iris, "RushAhead_Data.PartRisk")
for r in res["parts"]:
    ins(RunId=run_id, PartId=r["part"], PartName=r["name"], PShort=r["pShort"], RiskBand=band(r["pShort"]),
        FirstShortP50=r["firstShortP50"], BasketsShort=r["basketsShort"], UnitsShort=r["unitsShort"], WasteUnits=r["wasteUnits"],
        WasteValue=r["wasteValue"], UnshippableNow=r["unshippableNow"], OnHand=r["onHand"])
names = {p: v["name"] for p, v in snap["parts"].items()}
irisglue.clear(iris, "RushAhead_Data.OrderRisk")
ins = irisglue.Inserter(iris, "RushAhead_Data.OrderRisk")
from datetime import date, timedelta
def week_of(day):
    d0 = date(int(day[:4]), int(day[5:7]), int(day[8:10]))
    return (d0 - timedelta(days=d0.weekday())).isoformat()
for o in res["orders"]:
    b = o["blockedBy"][0] if o["blockedBy"] else ""
    ins(RunId=run_id, OrderId=o["id"], StoreId=o["store"], StoreName=snap["customers"].get(o["store"], o["store"]), DueDate=o["due"],
        DueWeek="Week of " + week_of(max(o["due"], snap["asOf"])), OrderValue=o["value"], PLate=o["pLate"], RiskBand=band(o["pLate"]),
        ExpDaysLate=o["expDaysLate"], BlockedBy=b, BlockedByName=names.get(b, b) if b else "Nothing")

# what-ifs from the page run fewer simulations: keep a baseline at that size to compare with
small = cfg.WhatIfRuns()
base_small = sim.simulate(snap, None, runs=int(small), keep_daily=False)
rp = plan.rush_plan(snap, base_small, runs=int(small))
g["base", int(small)] = irisglue.dumps({"summary": base_small["summary"], "parts": base_small["parts"], "lots": base_small["lots"][:40]})
g["plan"] = irisglue.dumps(rp)
g["baseline"] = run_id
out = {"runId": run_id, "seconds": round(time.time() - t0, 1), "summary": res["summary"], "options": len(rp["options"])}
return json.dumps(out)
}

/// Re-simulate with Sam's levers and compare with the baseline (same seeds).
ClassMethod WhatIf(scenarioJson As %String, runs As %Integer = 60, save As %Boolean = 1) As %String [ Language = python ]
{
import sys, json, time, iris
cfg = iris.cls("RushAhead.Config")
d = cfg.PythonDir()
if d not in sys.path:
    sys.path.insert(0, d)
from rushahead import sim, irisglue
t0 = time.time()
g = iris.gref("^RushAhead")
s = g["snap"]
snap = json.loads(s) if s else json.loads(iris.cls(__name__).Snapshot())
scenario = json.loads(scenarioJson or "{}")
runs = max(10, min(int(runs), 400))
base = g["base", runs]
if base:
    base = json.loads(base)
else:
    full = sim.simulate(snap, None, runs=runs, keep_daily=False)
    base = {"summary": full["summary"], "parts": full["parts"], "lots": full["lots"][:40]}
    g["base", runs] = irisglue.dumps(base)
alt = sim.simulate(snap, scenario, runs=runs)
delta = sim.compare(base, alt)
at_risk = sorted(alt["orders"], key=lambda o: (-o["pLate"], o["due"]))[:40]
out = {"scenario": scenario, "runs": runs, "summary": alt["summary"], "baseline": base["summary"], "delta": delta,
       "parts": alt["parts"], "baselineParts": base["parts"], "orders": at_risk, "lots": alt["lots"][:20], "fan": alt["fan"],
       "seconds": round(time.time() - t0, 2)}
if save:
    run = iris.cls("RushAhead.Data.Run")._New()
    run.Kind = "whatif"
    run.Runs = runs
    run.ScenarioJson = irisglue.dumps(scenario)[:4000]
    run.SummaryJson = irisglue.dumps(alt["summary"])[:4000]
    run._Save()
    out["runId"] = int(run._Id())
return irisglue.dumps(out)
}

/// Options for one SCO issue raised by Rush Ahead, each re-simulated (used by RushAhead.Process.WhatIfAdvisor).
ClassMethod Advise(issueUid As %String) As %String [ Language = python ]
{
import sys, json, time, iris
cfg = iris.cls("RushAhead.Config")
d = cfg.PythonDir()
if d not in sys.path:
    sys.path.insert(0, d)
from rushahead import sim, plan, irisglue
t0 = time.time()
rows = irisglue.rows(iris, "SELECT issueCategory, impactedObjectType, impactedObjectId, triggerObjectId, description FROM SC_Data.Issue WHERE uid = ?", issueUid)
if not rows:
    return json.dumps({"error": "no issue " + issueUid})
cat, otype, oid, trig, desc = rows[0]
g = iris.gref("^RushAhead")
s = g["snap"]
snap = json.loads(s) if s else json.loads(iris.cls(__name__).Snapshot())
runs = 60
cached = g["base", runs]
base = json.loads(cached) if cached else sim.simulate(snap, None, runs=runs, keep_daily=False)
if cat == "Predicted stockout":
    opts = plan.options_for_part(snap, base, oid, runs, 20261211, limit=3)
    prow = next((r for r in base["parts"] if r["part"] == oid), {})
    cause = (prow.get("name", oid) + ": " + str(int(prow.get("onHand", 0))) + " on hand, " + str(int(prow.get("unitsShort", 0)))
             + " units short over the horizon; first short day " + str(prow.get("firstShortP50")) + " (median of " + str(runs) + " runs).")
elif cat == "Predicted write-off":
    lot = next((l for l in base["lots"] if l["id"] == oid), {})
    opts = plan.options_for_waste(snap, base, runs, 20261211)
    # humidity options only when this lot is humidity-sensitive and sits in a damp zone
    if snap["parts"].get(lot.get("part"), {}).get("humiditySensitive"):
        opts += [o for o in plan.options_for_humidity(snap, base, runs, 20261211)
                 if lot.get("zone") in (o["scenario"].get("moveZones") or {}) or lot.get("zone") in (o["scenario"].get("dehumidify") or [])]
    cause = ("Lot " + str(lot.get("lot", oid)) + " (" + str(lot.get("part")) + ", expires " + str(lot.get("expiry")) + ") is projected to lose "
             + str(int(lot.get("wasteUnits", 0))) + " units ($" + str(int(lot.get("wasteValue", 0))) + ") before it can be packed.")
else:
    opts = [o for o in plan.options_for_humidity(snap, base, runs, 20261211) if (trig or "") in json.dumps(o["scenario"])]
    cause = desc or ""
opts.sort(key=lambda o: -o["net"])
for o in opts:
    o.pop("summary", None)
out = {"issue": issueUid, "category": cat, "cause": cause, "baseline": base["summary"], "options": opts,
       "runs": runs, "seconds": round(time.time() - t0, 1)}
return irisglue.dumps(out)
}

/// Everything the page needs on load, as JSON.
ClassMethod Overview() As %String [ Language = python ]
{
import sys, json, iris
cfg = iris.cls("RushAhead.Config")
d = cfg.PythonDir()
if d not in sys.path:
    sys.path.insert(0, d)
from rushahead import irisglue, plan as planmod, sim as simmod
g = iris.gref("^RushAhead")
snap = json.loads(g["snap"] or iris.cls(__name__).Snapshot())
run_id = g["baseline"]
result = {}
if run_id:
    run = iris.cls("RushAhead.Data.Run")._OpenId(run_id)
    if run is not None:
        st = run.ResultJson
        st.Rewind()
        chunks = []
        while not st.AtEnd:
            chunks.append(st.Read(32000))
        result = json.loads("".join(chunks))
rp = json.loads(g["plan"] or "{}")
at_risk_parts = [p["part"] for p in result.get("parts", []) if p["pShort"] >= 0.2]
inbound = {}
for p in at_risk_parts:
    rows = sorted([i for i in snap["inbound"] if i["part"] == p], key=lambda i: (i["kind"] != "shipment", i["due"]))[:12]
    inbound[p] = [{"id": i["id"], "kind": i["kind"], "ref": i["ref"], "supplier": i["supplier"],
                   "supplierName": snap["suppliers"].get(i["supplier"], i["supplier"]), "qty": i["qty"], "due": i["due"]} for i in rows]
orders = sorted(result.get("orders", []), key=lambda o: (-o["pLate"], o["due"]))[:40]
for o in orders:
    o["storeName"] = snap["customers"].get(o["store"], o["store"])
out = {
    "asOf": snap["asOf"], "horizonEnd": snap["horizonEnd"], "runId": run_id,
    "summary": result.get("summary"), "parts": result.get("parts", []), "orders": orders,
    "lots": result.get("lots", [])[:15], "fan": result.get("fan", {}),
    "plan": rp.get("options", []), "suppliers": rp.get("suppliers") or list(planmod.supplier_stats(snap).values()),
    "zones": snap["zones"], "inbound": inbound,
    "partNames": {p: v["name"] for p, v in snap["parts"].items()},
    "weather": json.loads(g["weather"] or "{}"), "refreshed": g["refreshed"],
    "damp": {z: {simmod.o2d(k): v for k, v in sorted(days.items())} for z, days in simmod.Model(snap).stale.items()},
}
return irisglue.dumps(out)
}

/// Everything at once: weather, baseline, cubes, SCO issues. Called by the installer,
/// by the production service every 6 hours and by POST /api/refresh. One at a time:
/// a second caller waits up to 2 minutes for the running refresh, then returns.
/// minAgeSeconds > 0 skips the refresh when the last one is newer than that.
ClassMethod Refresh(live As %Boolean = 1, minAgeSeconds As %Integer = 0) As %DynamicObject
{
    lock +^RushAhead("refresh"):120
    else  quit {"skipped": "another refresh is running"}
    set out = {}
    try {
        set last = $get(^RushAhead("refreshed"))
        if (minAgeSeconds > 0) && (last '= "") && ($system.SQL.Functions.DATEDIFF("s", last, $zdatetime($horolog, 3)) < minAgeSeconds) {
            set out.skipped = "refreshed at "_last
        } else {
            set out.weather = {}.%FromJSON(..IngestWeather(live))
            set out.baseline = {}.%FromJSON(..RunBaseline())
            for cube = "RAOrderRisk", "RAPartRisk" {
                set sc = ##class(%DeepSee.Utils).%BuildCube(cube, 0, 0)
                do out.%Set("cube_"_cube, $select(sc: "ok", 1: $system.Status.GetErrorText(sc)))
            }
            set out.issues = ##class(RushAhead.Issues).Raise()
            set ^RushAhead("refreshed") = $zdatetime($horolog, 3)
        }
    } catch ex {
        lock -^RushAhead("refresh")
        throw ex
    }
    lock -^RushAhead("refresh")
    quit out
}

}
