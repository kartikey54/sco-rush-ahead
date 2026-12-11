// Rush Ahead page. Plain JavaScript, no build step. Data: /rushahead/api/*
"use strict";

const API = "api";
const $ = (s) => document.querySelector(s);
const esc = (s) => String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const num = (v, d = 0) => (v == null || isNaN(v) ? "\u2013" : Number(v).toLocaleString("en-US", { maximumFractionDigits: d, minimumFractionDigits: d }));
const usd = (v) => (v == null ? "\u2013" : "$" + num(Math.round(v)));
const pct = (v, d = 0) => (v == null ? "\u2013" : num(v * 100, d) + "%");
const day = (s) => (s ? new Date(s + "T12:00:00").toLocaleDateString("en-US", { month: "short", day: "numeric" }) : "\u2013");

let OV = null;          // overview from the API
let LAST = null;        // last what-if result

async function api(path, opts) {
  const r = await fetch(API + path, Object.assign({ headers: { "Content-Type": "application/json", "X-Rush-Ahead": "1" } }, opts || {}));
  const t = await r.text();
  let j;
  try { j = JSON.parse(t); } catch (e) { throw new Error(r.status + " " + t.slice(0, 200)); }
  if (!r.ok || j.error) throw new Error(j.error || r.status);
  return j;
}

function toast(msg, ms = 2600) {
  const t = $("#toast");
  t.textContent = msg;
  t.classList.add("on");
  clearTimeout(toast.h);
  toast.h = setTimeout(() => t.classList.remove("on"), ms);
}

// ------------------------------------------------------------------ tiles
function tiles(s, base) {
  const d = (k, good, fmt) => {
    if (!base) return "";
    const x = s[k] - base[k];
    if (Math.abs(x) < 0.05) return `<span class="delta muted">no change</span>`;
    const better = good === "up" ? x > 0 : x < 0;
    return `<span class="delta ${better ? "good" : "worse"}">${x > 0 ? "+" : "\u2212"}${fmt(Math.abs(x))}</span>`;
  };
  const items = [
    ["Store orders on time", num(s.onTimePct, 1) + "%", `${num(s.lateOrdersExpected, 1)} of ${s.openOrders} open orders late`, d("onTimePct", "up", (v) => num(v, 1) + " pts"), s.onTimePct < 85],
    ["Order value at risk", usd(s.valueAtRisk), `${s.ordersAtRisk} orders late in most futures`, d("valueAtRisk", "down", usd), s.valueAtRiskPct > 15],
    ["Forecast baskets lost", num(s.forecastLostBaskets), usd(s.forecastLostRevenue) + " of revenue", d("forecastLostBaskets", "down", (v) => num(v)), s.forecastLostBaskets > 500],
    ["Write-off to Jan 31", usd(s.wasteValue), usd(s.unshippableNowValue) + " already too short-dated", d("wasteValue", "down", usd), false],
    ["Parts likely short", s.partsAtRisk, "run short in most futures", d("partsAtRisk", "down", (v) => num(v)), s.partsAtRisk > 0],
  ];
  $("#tiles").innerHTML = items.map(([l, v, n, dd, bad]) =>
    `<div class="tile ${bad ? "bad" : ""}"><div class="label">${esc(l)}</div><div class="value">${v}${dd}</div><div class="note">${esc(n)}</div></div>`).join("");
}

// ------------------------------------------------------------------- plan
function plan(opts) {
  const ol = $("#plan");
  if (!opts || !opts.length) { ol.innerHTML = `<li><span></span><span class="muted">No plan yet. Press Refresh forecast.</span></li>`; return; }
  ol.innerHTML = opts.map((o, i) => `
    <li class="${o.net > 0 ? "" : "neg"}">
      <span class="n">${i + 1}</span>
      <div>
        <div class="t">${esc(o.title)}</div>
        <div class="d">${esc(o.detail)}</div>
        <div class="nums">
          <span>Protects <b class="good">${usd(o.protected)}</b></span>
          <span>Costs <b>${usd(o.cost)}</b></span>
          <span>Late store orders <b class="${o.lateOrdersAvoided >= 0 ? "good" : "worse"}">${o.lateOrdersAvoided >= 0 ? "\u2212" : "+"}${num(Math.abs(o.lateOrdersAvoided), 1)}</b></span>
          <span>Write-off <b class="${o.wasteAvoided >= 0 ? "good" : "worse"}">${o.wasteAvoided >= 0 ? "\u2212" : "+"}${usd(Math.abs(o.wasteAvoided))}</b></span>
        </div>
      </div>
      <button class="btn small ghost" type="button" data-try="${i}">Try it</button>
    </li>`).join("");
  ol.querySelectorAll("[data-try]").forEach((b) => b.addEventListener("click", () => {
    const o = opts[Number(b.dataset.try)];
    setLevers(o.scenario);
    run(o.scenario, "Trying: " + o.title);
    $(".whatif").scrollIntoView({ behavior: "smooth", block: "start" });
  }));
}

// ----------------------------------------------------------------- levers
function buildLevers() {
  $("#supplier-levers").innerHTML = OV.suppliers.map((s) => `
    <label class="row">${esc(s.name)} <output id="sd-${s.supplier}-out">+0 d</output>
      <small>${num(s.onTimePct, 1)}% on time, 80th percentile ${num(s.p80DaysLate, 1)} d late</small>
      <input type="range" min="0" max="10" step="1" value="0" data-supplier="${esc(s.supplier)}"></label>`).join("");
  $("#supplier-levers").querySelectorAll("input").forEach((i) => i.addEventListener("input", () => {
    $(`#sd-${i.dataset.supplier}-out`).textContent = "+" + i.value + " d";
  }));
  const zones = Object.entries(OV.zones);
  const safe = zones.filter(([z]) => !hasDamp(z)).map(([z]) => z);
  $("#zone-levers").innerHTML = zones.filter(([z]) => hasDamp(z)).map(([z, v]) => `
    <label class="check"><input type="checkbox" data-move="${z}"> Move sensitive lots out of ${esc(v.name)} to
      <select data-move-to="${z}">${safe.map((s) => `<option value="${s}">${esc(OV.zones[s].name)}</option>`).join("")}</select></label>
    <label class="check"><input type="checkbox" data-dehum="${z}"> Dehumidifier in ${esc(v.name)}</label>`).join("") ||
    `<p class="muted small">No zone goes over its limit in the forecast.</p>`;
  const parts = Object.keys(OV.inbound);
  $("#inbound-levers").innerHTML = parts.map((p) => `
    <div class="inb-part">${esc(OV.partNames[p])}</div>` + OV.inbound[p].map((i) => `
    <label class="inb"><input type="checkbox" data-expedite="${esc(i.id)}">
      <span>${i.kind === "shipment" ? "In transit" : "PO"} ${esc(i.ref.slice(0, 8))}, ${num(i.qty)} units, due ${day(i.due)}<small>${esc(i.supplierName)}</small></span></label>`).join("")).join("") ||
    `<p class="muted small">No part is at risk of running short.</p>`;
  const sel = $("#eo-part");
  sel.innerHTML = `<option value="">Part\u2026</option>` + Object.entries(OV.partNames).map(([p, n]) => `<option value="${p}">${esc(n)}</option>`).join("");
  const fp = $("#fan-part");
  const worst = [...OV.parts].sort((a, b) => b.basketsShort - a.basketsShort)[0];
  fp.innerHTML = Object.entries(OV.partNames).map(([p, n]) => `<option value="${p}" ${worst && worst.part === p ? "selected" : ""}>${esc(n)}</option>`).join("");
  fp.addEventListener("change", drawFan);
  $("#demand").addEventListener("input", (e) => { $("#demand-out").textContent = e.target.value + "%"; });
}

function hasDamp(z) {
  const d = (OV.damp || {})[z] || {};
  return Object.values(d).some((h) => h > 0);
}

function readLevers() {
  const sc = {};
  const delay = {};
  document.querySelectorAll("[data-supplier]").forEach((i) => { if (+i.value) delay[i.dataset.supplier] = +i.value; });
  if (Object.keys(delay).length) sc.supplierDelay = delay;
  const dem = +$("#demand").value;
  if (dem !== 100) sc.demandPct = dem;
  const ml = +document.querySelector("input[name=minlife]:checked").value;
  if (ml !== 21) sc.minLifeDays = ml;
  const w = document.querySelector("input[name=weather]:checked").value;
  if (w !== "forecast") sc.weather = w;
  const mv = {};
  document.querySelectorAll("[data-move]").forEach((c) => { if (c.checked) mv[c.dataset.move] = document.querySelector(`[data-move-to="${c.dataset.move}"]`).value; });
  if (Object.keys(mv).length) sc.moveZones = mv;
  const dh = [...document.querySelectorAll("[data-dehum]")].filter((c) => c.checked).map((c) => c.dataset.dehum);
  if (dh.length) sc.dehumidify = dh;
  const ex = [...document.querySelectorAll("[data-expedite]")].filter((c) => c.checked).map((c) => c.dataset.expedite);
  if (ex.length) sc.expedite = ex;
  const part = $("#eo-part").value, qty = +$("#eo-qty").value, arrive = $("#eo-date").value;
  if (part && qty > 0 && arrive) sc.extraSupply = [{ part, qty, arrive }];
  return sc;
}

function setLevers(sc) {
  resetLevers();
  sc = sc || {};
  Object.entries(sc.supplierDelay || {}).forEach(([s, v]) => {
    const i = document.querySelector(`[data-supplier="${s}"]`);
    if (i) { i.value = v; $(`#sd-${s}-out`).textContent = "+" + v + " d"; }
  });
  if (sc.demandPct) { $("#demand").value = sc.demandPct; $("#demand-out").textContent = sc.demandPct + "%"; }
  if (sc.minLifeDays) document.querySelector(`input[name=minlife][value="${sc.minLifeDays}"]`).checked = true;
  if (sc.weather) document.querySelector(`input[name=weather][value="${sc.weather}"]`).checked = true;
  Object.entries(sc.moveZones || {}).forEach(([z, to]) => {
    const c = document.querySelector(`[data-move="${z}"]`);
    if (c) { c.checked = true; document.querySelector(`[data-move-to="${z}"]`).value = to; }
  });
  (sc.dehumidify || []).forEach((z) => { const c = document.querySelector(`[data-dehum="${z}"]`); if (c) c.checked = true; });
  (sc.expedite || []).forEach((id) => { const c = document.querySelector(`[data-expedite="${CSS.escape(id)}"]`); if (c) c.checked = true; });
  if (sc.extraSupply && sc.extraSupply[0]) {
    const x = sc.extraSupply[0];
    $("#eo-part").value = x.part; $("#eo-qty").value = x.qty; $("#eo-date").value = x.arrive;
    $("#fan-part").value = x.part;
  }
}

function resetLevers() {
  HTMLFormElement.prototype.reset.call($("#levers"));
  document.querySelectorAll("[data-supplier]").forEach((i) => { $(`#sd-${i.dataset.supplier}-out`).textContent = "+0 d"; });
  $("#demand-out").textContent = "100%";
}

// -------------------------------------------------------------------- run
async function run(scenario, note) {
  const btn = $("#run");
  btn.disabled = true;
  btn.textContent = "Simulating\u2026";
  $(".results").classList.add("busy");
  $("#scenario-note").textContent = note || "";
  try {
    const r = await api("/whatif", { method: "POST", body: JSON.stringify({ scenario, runs: 60 }) });
    LAST = r;
    deltas(r);
    tiles(r.summary, r.baseline);
    partsTable(r.parts, r.baselineParts);
    drawFan();
    toast(`60 futures simulated in ${num(r.seconds, 1)} s`);
  } catch (e) {
    toast("What-if failed: " + e.message, 5000);
  } finally {
    btn.disabled = false;
    btn.textContent = "Run 60 futures";
    $(".results").classList.remove("busy");
  }
}

function deltas(r) {
  const d = r.delta, s = r.summary;
  const chip = (label, value, change, goodWhenNeg, fmt) => {
    const c = Math.abs(change) < 0.05 ? `<span class="c muted">no change</span>` :
      `<span class="c ${(change < 0) === goodWhenNeg ? "good" : "worse"}">${change > 0 ? "+" : "\u2212"}${fmt(Math.abs(change))} vs doing nothing</span>`;
    return `<div class="d"><div class="l">${label}</div><div class="v">${value}</div>${c}</div>`;
  };
  $("#deltas").innerHTML = [
    chip("Late store orders", num(s.lateOrdersExpected, 1), d.lateOrdersExpected, true, (v) => num(v, 1)),
    chip("Order value at risk", usd(s.valueAtRisk), d.valueAtRisk, true, usd),
    chip("Forecast revenue lost", usd(s.forecastLostRevenue), d.forecastLostRevenue, true, usd),
    chip("Written off", usd(s.wasteValue), d.wasteValue, true, usd),
  ].join("");
}

// ---------------------------------------------------------------- fan chart
function drawFan() {
  const part = $("#fan-part").value;
  const svg = $("#fan");
  const base = (OV.fan || {})[part] || [];
  const cur = LAST && LAST.fan ? LAST.fan[part] || [] : [];
  const rows = cur.length ? cur : base;
  if (!rows.length) { svg.innerHTML = ""; return; }
  const W = 640, H = 230, L = 52, R = 10, T = 10, B = 26;
  const maxY = Math.max(1, ...rows.map((r) => r[3]), ...base.map((r) => r[2])) * 1.08;
  const x = (i) => L + (i / (rows.length - 1)) * (W - L - R);
  const y = (v) => T + (1 - v / maxY) * (H - T - B);
  const band = rows.map((r, i) => `${x(i)},${y(r[3])}`).join(" ") + " " + rows.map((r, i) => `${x(rows.length - 1 - i)},${y(rows[rows.length - 1 - i][1])}`).join(" ");
  const line = (rs, k) => rs.map((r, i) => `${i ? "L" : "M"}${x(i).toFixed(1)},${y(r[k]).toFixed(1)}`).join("");
  let grid = "";
  for (let k = 0; k <= 4; k++) {
    const v = (maxY / 4) * k;
    grid += `<line x1="${L}" x2="${W - R}" y1="${y(v)}" y2="${y(v)}" stroke="#eee6da"/><text x="${L - 6}" y="${y(v) + 3}" text-anchor="end">${num(v)}</text>`;
  }
  let ticks = "";
  rows.forEach((r, i) => {
    if (i % 7 === 0) ticks += `<text x="${x(i)}" y="${H - 8}" text-anchor="middle">${day(r[0])}</text>`;
  });
  svg.innerHTML = `${grid}${ticks}
    <polygon points="${band}" fill="#d9ebe3"/>
    ${cur.length ? `<path d="${line(base, 2)}" fill="none" stroke="#b52a2a" stroke-width="1.6" stroke-dasharray="5 4"/>` : ""}
    <path d="${line(rows, 2)}" fill="none" stroke="#1c6b54" stroke-width="2.2"/>
    <line x1="${L}" x2="${W - R}" y1="${y(0)}" y2="${y(0)}" stroke="#b9b1a3"/>`;
}

// ------------------------------------------------------------------ tables
function partsTable(parts, baseParts) {
  const bp = {};
  (baseParts || []).forEach((p) => { bp[p.part] = p; });
  const rows = [...parts].sort((a, b) => b.pShort - a.pShort || b.wasteValue - a.wasteValue);
  $("#parts").innerHTML = `<thead><tr><th>Part</th><th class="num">On hand</th><th>Chance short</th><th class="num">First short</th><th class="num">Baskets short</th><th class="num">Write-off</th></tr></thead><tbody>` +
    rows.map((p) => {
      const b = bp[p.part];
      const ch = b && Math.abs(b.basketsShort - p.basketsShort) >= 1 ? ` <small class="${p.basketsShort < b.basketsShort ? "good" : "worse"}">(${p.basketsShort < b.basketsShort ? "\u2212" : "+"}${num(Math.abs(p.basketsShort - b.basketsShort))})</small>` : "";
      return `<tr class="click" data-part="${p.part}"><td>${esc(p.name)}</td><td class="num">${num(p.onHand)}</td>
        <td><div class="bar"><i style="width:${Math.round(p.pShort * 100)}%"></i></div><small>${pct(p.pShort)}</small></td>
        <td class="num">${p.firstShortP50 ? day(p.firstShortP50) : "\u2013"}</td><td class="num">${num(p.basketsShort)}${ch}</td><td class="num">${usd(p.wasteValue)}</td></tr>`;
    }).join("") + "</tbody>";
  $("#parts").querySelectorAll("tr[data-part]").forEach((tr) => tr.addEventListener("click", () => { $("#fan-part").value = tr.dataset.part; drawFan(); }));
}

function ordersTable(orders) {
  $("#orders").innerHTML = `<thead><tr><th>Store</th><th>Order</th><th class="num">Due</th><th class="num">Value</th><th>Chance late</th><th class="num">Exp. days late</th><th>Blocked by</th></tr></thead><tbody>` +
    orders.slice(0, 25).map((o) => `<tr><td>${esc(o.storeName)}</td><td><code>${esc(o.id.slice(0, 8))}</code></td><td class="num">${day(o.due)}</td>
      <td class="num">${usd(o.value)}</td><td><span class="pill ${o.pLate >= 0.5 ? "High" : o.pLate >= 0.2 ? "Watch" : "Low"}">${pct(o.pLate)}</span></td>
      <td class="num">${num(o.expDaysLate, 1)}</td><td>${esc((o.blockedBy || []).map((p) => OV.partNames[p] || p).join(", ")) || "\u2013"}</td></tr>`).join("") + "</tbody>";
}

function dampStrip() {
  const start = new Date(OV.asOf + "T12:00:00"), end = new Date(OV.horizonEnd + "T12:00:00");
  const days = [];
  for (let d = new Date(start); d <= end; d.setDate(d.getDate() + 1)) days.push(d.toISOString().slice(0, 10));
  const rows = Object.entries(OV.zones).map(([z, v]) => {
    const dz = (OV.damp || {})[z] || {};
    return `<div class="damp-row"><span>${esc(v.name)}<br><small class="muted">limit ${num(v.rhLimit)}% RH</small></span><div class="damp-cells">${days.map((d) => {
      const h = dz[d] || 0;
      const a = Math.min(1, h / 16);
      return `<i title="${day(d)}: ${h} h over" style="background:${h ? `rgba(181,42,42,${0.18 + a * 0.82})` : "#efe9de"}"></i>`;
    }).join("")}</div></div>`;
  }).join("");
  $("#damp").innerHTML = rows + `<div class="damp-axis"><div></div><div><span>${day(OV.asOf)}</span><span>${day(days[Math.floor(days.length / 2)])}</span><span>${day(OV.horizonEnd)}</span></div></div>`;
  const w = OV.weather || {};
  $("#weather-src").textContent = w.hours ? `${w.live} hours from the live Open-Meteo forecast, ${w.recorded} from the recorded winter.${w.error ? " Forecast unavailable: " + w.error : ""}` : "";
}

// ------------------------------------------------------------------ issues
function issues(list) {
  const el = $("#issues");
  if (!list || !list.length) { el.innerHTML = `<p class="muted">No open Rush Ahead issues.</p>`; return; }
  el.innerHTML = list.map((i) => {
    const a = i.analysis;
    const sc = a && a.scenarios && a.scenarios.length ? `<table class="grid"><thead><tr><th>#</th><th>Option (SCO action scenario)</th><th class="num">Cost impact</th><th class="num">Time impact</th><th class="num">Feasibility</th></tr></thead><tbody>` +
      a.scenarios.map((s) => `<tr class="${s.recommended ? "rec" : ""}"><td>${esc(s.option)}</td><td>${esc(s.name)}${s.recommended ? " <b class=\"good\">recommended</b>" : ""}</td>
        <td class="num ${s.costImpact < 0 ? "good" : ""}">${s.costImpact < 0 ? "\u2212" : ""}${usd(Math.abs(s.costImpact))}</td><td class="num">${num(s.timeImpact, 1)} d</td><td class="num">${s.feasibility}/5</td></tr>`).join("") + "</tbody></table>" : "";
    const status = a ? `SCO analysis: <b>${esc(a.status)}</b>${a.statusMessage ? " \u00b7 " + esc(a.statusMessage) : ""}` : "Waiting for SCO's issue analysis";
    return `<div class="issue" data-uid="${esc(i.uid)}">
      <div class="ih"><span class="cat">${esc(i.category)} \u00b7 severity ${i.severity}</span>
        <span class="ib"><button class="btn small" type="button" data-analyze="${esc(i.uid)}">Analyze in SCO</button><button class="btn small ghost" type="button" data-close="${esc(i.uid)}">Close</button></span></div>
      <div class="desc">${esc(i.description)}</div>
      <div class="meta"><code>${esc(i.uid)}</code> \u00b7 ${esc(i.impactedType)} ${esc(i.impactedId)} \u00b7 ${status}</div>
      ${a && a.rootCause ? `<div class="rc">${esc(a.rootCause)}</div>` : ""}
      ${sc}
    </div>`;
  }).join("");
  el.querySelectorAll("[data-analyze]").forEach((b) => b.addEventListener("click", async () => {
    b.disabled = true; b.textContent = "Analyzing\u2026";
    try { await api(`/issues/${encodeURIComponent(b.dataset.analyze)}/analyze`, { method: "POST", body: "{}" }); toast("SCO analysis updated"); await loadIssues(); }
    catch (e) { toast("Analysis failed: " + e.message, 5000); b.disabled = false; b.textContent = "Analyze in SCO"; }
  }));
  el.querySelectorAll("[data-close]").forEach((b) => b.addEventListener("click", async () => {
    b.disabled = true;
    try { await api(`/issues/${encodeURIComponent(b.dataset.close)}/close`, { method: "POST", body: JSON.stringify({ note: "Handled from Rush Ahead" }) }); toast("Issue closed in SCO"); await loadIssues(); }
    catch (e) { toast("Close failed: " + e.message, 5000); b.disabled = false; }
  }));
}

async function loadIssues() {
  issues(await api("/issues"));
}

// -------------------------------------------------------------------- load
async function load() {
  OV = await api("/overview");
  $("#asof").textContent = day(OV.asOf) + ", " + OV.asOf.slice(0, 4);
  $("#horizon").textContent = day(OV.horizonEnd);
  $("#runs").textContent = OV.summary ? `${OV.summary.runs} simulated futures, refreshed ${OV.refreshed || "\u2013"}.` : "";
  if (!OV.summary) { toast("No baseline yet: press Refresh forecast", 6000); return; }
  tiles(OV.summary);
  plan(OV.plan);
  buildLevers();
  partsTable(OV.parts);
  ordersTable(OV.orders);
  dampStrip();
  drawFan();
  issues(OV.issues);
}

$("#levers").addEventListener("submit", (e) => { e.preventDefault(); run(readLevers(), "Your levers."); });
$("#reset-levers").addEventListener("click", () => { resetLevers(); LAST = null; $("#deltas").innerHTML = `<p class="muted">Levers reset.</p>`; tiles(OV.summary); partsTable(OV.parts); drawFan(); $("#scenario-note").textContent = ""; });
$("#refresh").addEventListener("click", async () => {
  const b = $("#refresh");
  b.disabled = true; b.textContent = "Refreshing (about 30 s)\u2026";
  try { await api("/refresh", { method: "POST", body: "{}" }); LAST = null; await load(); toast("Forecast, baseline and issues refreshed"); }
  catch (e) { toast("Refresh failed: " + e.message, 5000); }
  finally { b.disabled = false; b.textContent = "Refresh forecast"; }
});

load().catch((e) => toast("Could not load: " + e.message, 8000));
