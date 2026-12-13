// Report designer: organise DeepSee Web (DSW) widgets on one page or several, then print
// this view or download the server-made PDF. Plain JavaScript, no build step.
// Data: /rushahead/api/bi/*  Live widgets: /dsw/index.html#/<ns>/<dashboard>?widget=<name>
"use strict";

const API = "api";
const $ = (s) => document.querySelector(s);
const esc = (s) => String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

let CAT = { dashboards: [], dsw: 0, namespace: "SC" };
let REP = null;      // the report being edited
let SEL = 0;         // selected page
let DIRTY = false;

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

function widgetInfo(ref) {
  const d = CAT.dashboards.find((x) => x.dashboard === ref.dashboard);
  const w = d && d.widgets.find((x) => x.name === ref.widget || String(x.index) === String(ref.widget));
  return { dash: d, w };
}

// ---------------------------------------------------------------- catalog
function renderCatalog() {
  $("#ns").textContent = CAT.namespace;
  const el = $("#catalog");
  if (!CAT.dashboards.length) { el.innerHTML = `<p class="empty">No dashboards in this namespace.</p>`; return; }
  el.innerHTML = CAT.dashboards.map((d, di) => `
    <details class="dash" ${d.dashboard.startsWith("Rush Ahead/") ? "open" : ""}>
      <summary>${esc(d.title)} ${CAT.dsw ? `<a href="${esc(d.dswUrl)}" target="_blank" rel="noopener">open in DSW</a>` : ""}<br><small>${esc(d.dashboard)}</small></summary>
      ${d.widgets.map((w, wi) => `
        <div class="wrow"><span>${esc(w.title)}<br><small>${esc(w.type)}</small></span>
          <button class="btn small ghost" data-add="${di}:${wi}" type="button">Add</button></div>`).join("") || `<p class="empty">No widgets.</p>`}
    </details>`).join("");
}

// ------------------------------------------------------------------ pages
function renderPages() {
  $("#rname").value = REP.name || "";
  $("#rtitle").value = REP.title || "";
  $("#rsub").value = REP.subtitle || "";
  const pages = REP.pages;
  $("#pages").innerHTML = pages.map((p, pi) => `
    <section class="page ${pi === SEL ? "sel" : ""}" data-page="${pi}">
      <h2 class="ptitle">${esc(p.title || REP.title || "")}</h2>
      ${pi === 0 && REP.subtitle ? `<p class="rtitle">${esc(REP.subtitle)}</p>` : ""}
      <div class="page-head">
        <span class="n">Page ${pi + 1}</span>
        <input value="${esc(p.title)}" data-ptitle="${pi}" placeholder="Page title" aria-label="Page ${pi + 1} title">
        <button class="btn small ghost" data-psel="${pi}" type="button">${pi === SEL ? "Adding here" : "Add widgets here"}</button>
        <button class="btn small ghost" data-pdel="${pi}" type="button" ${pages.length < 2 ? "disabled" : ""}>Remove page</button>
      </div>
      ${p.widgets.length ? "" : `<p class="empty">No widgets yet: add some from the list on the left.</p>`}
      ${p.widgets.map((w, wi) => {
        const { w: info } = widgetInfo(w);
        return `<div class="pw"><span>${esc(w.title || (info && info.title) || w.widget)}<br><small>${esc(w.dashboard)} &#183; ${esc(info ? info.type : "?")}</small></span>
          <span class="ctl">
            <button type="button" class="${w.size !== "half" ? "on" : ""}" data-size="${pi}:${wi}:full">Full</button>
            <button type="button" class="${w.size === "half" ? "on" : ""}" data-size="${pi}:${wi}:half">Half</button>
            <button type="button" data-move="${pi}:${wi}:-1" aria-label="Move up">&#8593;</button>
            <button type="button" data-move="${pi}:${wi}:1" aria-label="Move down">&#8595;</button>
            <select data-topage="${pi}:${wi}" aria-label="Move to page">${pages.map((_, k) => `<option value="${k}" ${k === pi ? "selected" : ""}>Page ${k + 1}</option>`).join("")}</select>
            <button type="button" data-rm="${pi}:${wi}" aria-label="Remove">Remove</button>
          </span></div>`;
      }).join("")}
      <div class="sheet">${p.widgets.map((w) => {
        const { w: info } = widgetInfo(w);
        const url = info && CAT.dsw ? info.dswUrl : "";
        return `<div class="cell ${w.size === "half" ? "half" : ""}"><h3>${esc(w.title || (info && info.title) || w.widget)}</h3>
          ${url ? `<iframe src="${esc(url)}" title="${esc(info.title)}"></iframe>` : `<p class="empty" style="padding:0 10px">Live preview needs DeepSee Web; the PDF still prints it.</p>`}</div>`;
      }).join("")}</div>
    </section>`).join("");
  updatePdfLink();
}

function updatePdfLink() {
  const a = $("#pdf");
  a.href = REP && REP.name && !DIRTY ? `${API}/bi/reports/${encodeURIComponent(REP.name)}/pdf` : "#";
  a.title = DIRTY ? "Save first" : "";
}

function touch() { DIRTY = true; updatePdfLink(); }

// ------------------------------------------------------------------ events
document.addEventListener("click", (e) => {
  const t = e.target.closest("button");
  if (!t) return;
  const d = t.dataset;
  if (d.add) {
    const [di, wi] = d.add.split(":").map(Number);
    const dash = CAT.dashboards[di], w = dash.widgets[wi];
    const page = REP.pages[SEL] || REP.pages[0];
    page.widgets.push({ dashboard: dash.dashboard, widget: w.name || String(w.index), size: "full" });
    touch(); renderPages();
    toast(`Added "${w.title}" to page ${SEL + 1}`);
  } else if (d.size) {
    const [pi, wi, size] = d.size.split(":");
    REP.pages[+pi].widgets[+wi].size = size; touch(); renderPages();
  } else if (d.move) {
    const [pi, wi, dir] = d.move.split(":").map(Number);
    const list = REP.pages[pi].widgets, j = wi + dir;
    if (j < 0 || j >= list.length) return;
    [list[wi], list[j]] = [list[j], list[wi]]; touch(); renderPages();
  } else if (d.rm) {
    const [pi, wi] = d.rm.split(":").map(Number);
    REP.pages[pi].widgets.splice(wi, 1); touch(); renderPages();
  } else if (d.psel) {
    SEL = +d.psel; renderPages();
  } else if (d.pdel) {
    REP.pages.splice(+d.pdel, 1); SEL = Math.min(SEL, REP.pages.length - 1); touch(); renderPages();
  }
});

document.addEventListener("change", (e) => {
  const d = e.target.dataset;
  if (d.topage) {
    const [pi, wi] = d.topage.split(":").map(Number);
    const to = +e.target.value;
    const [w] = REP.pages[pi].widgets.splice(wi, 1);
    REP.pages[to].widgets.push(w); touch(); renderPages();
  }
});

document.addEventListener("input", (e) => {
  const d = e.target.dataset;
  if (d.ptitle) { REP.pages[+d.ptitle].title = e.target.value; touch(); }
  else if (e.target.id === "rname") { REP.name = e.target.value; touch(); }
  else if (e.target.id === "rtitle") { REP.title = e.target.value; touch(); }
  else if (e.target.id === "rsub") { REP.subtitle = e.target.value; touch(); }
});

$("#addpage").addEventListener("click", () => { REP.pages.push({ title: "", widgets: [] }); SEL = REP.pages.length - 1; touch(); renderPages(); });
$("#new").addEventListener("click", () => { REP = { name: "", title: "", subtitle: "", pages: [{ title: "", widgets: [] }] }; SEL = 0; DIRTY = true; renderPages(); $("#rname").focus(); });
$("#print").addEventListener("click", () => {
  document.body.classList.add("printing");
  window.scrollTo(0, 0);
  setTimeout(() => window.print(), 2500);   // DSW widgets redraw at paper width first
});
window.addEventListener("afterprint", () => document.body.classList.remove("printing"));
$("#save").addEventListener("click", save);
$("#saved").addEventListener("change", (e) => load(e.target.value));
$("#pdf").addEventListener("click", (e) => { if (DIRTY || !REP.name) { e.preventDefault(); toast("Save the report first, then download the PDF."); } });

async function save() {
  if (!REP.name || !REP.name.trim()) { toast("Give the report a name."); $("#rname").focus(); return; }
  try {
    await api("/bi/reports", { method: "POST", body: JSON.stringify(REP) });
    DIRTY = false;
    await listReports(REP.name);
    updatePdfLink();
    toast(`Saved "${REP.name}"`);
  } catch (err) { toast("Not saved: " + err.message, 5000); }
}

async function load(name) {
  try {
    REP = await api(`/bi/reports/${encodeURIComponent(name)}`);
    SEL = 0; DIRTY = false; renderPages();
  } catch (err) { toast("Cannot open: " + err.message, 5000); }
}

async function listReports(select) {
  const list = await api("/bi/reports");
  $("#saved").innerHTML = list.map((r) => `<option value="${esc(r.name)}" ${r.name === select ? "selected" : ""}>${esc(r.name)}</option>`).join("");
  return list;
}

async function checkDsw() {
  const n = $("#dswnote");
  if (!CAT.dsw) {
    n.innerHTML = "DeepSee Web is not installed in this instance (<code>zpm \"install dsw\"</code>). The designer and the PDF still work; live previews need DSW.";
    n.hidden = false;
    return;
  }
  // DSW signs in through MDX2JSON; the live widgets below need that session
  try {
    const r = await fetch(`/MDX2JSON/Test?Namespace=${encodeURIComponent(CAT.namespace)}`, { credentials: "include" });
    if (r.ok) return;
  } catch (e) { /* not signed in */ }
  n.innerHTML = `Live widgets are drawn by DeepSee Web. <a href="/dsw/index.html#/login" target="_blank" rel="noopener">Sign in to DSW</a> once (SuperUser / SYS in the Docker demo), then <a href="#" onclick="location.reload();return false">reload</a>. The PDF download works without it.`;
  n.hidden = false;
}

(async function init() {
  try {
    CAT = await api("/bi/catalog");
    renderCatalog();
    const list = await listReports();
    if (list.length) await load(list[0].name);
    else { REP = { name: "", title: "", subtitle: "", pages: [{ title: "", widgets: [] }] }; renderPages(); }
    checkDsw();
  } catch (err) { toast("Could not load: " + err.message, 6000); }
})();
