# Rush Ahead: CrunchCo's holiday rush, played forward

**TL;DR** Rush Ahead tells Sam, the CrunchCo warehouse manager, what will go wrong between today (Friday Dec 11, 2026) and January 31 **before it happens**, and what each fix is worth. It plays the warehouse forward day by day 200 times on InterSystems Supply Chain Orchestrator (SCO) data: suppliers slip the way their own history says they do, lots age and are written off when they get too close to expiry, damp spells from the live humidity forecast eat the shelf life of cookies in drafty zones, and store orders and the demand plan pull baskets out. Predicted stockouts, write-offs and damp spells are raised as **SCO issues**, and SCO's own issue analysis runs a Rush Ahead process that re-simulates every option (expedite this shipment, emergency order, move lots, dehumidify, shorter shelf-life rule) and writes them back as **SCO action scenarios** with cost impact, time impact and a recommendation. Sam can also pull the levers himself on a what-if page, and organise DeepSee Web widgets into a PDF report (Ideas Portal DPI-I-282). `docker compose up -d --build`, then open http://localhost:52780/rushahead/index.html.

![Rush Ahead](docs/media/rush-ahead.png)

## Why Sam would open this on a Monday morning

Sam's three problems all hurt *later*: the candy canes are late next week, the cookies expire in January, the storm is on Thursday. Rush Ahead answers the forward-looking questions:

| Sam's question | What Rush Ahead shows | SCO features used |
|---|---|---|
| Which late supplier will actually cost me orders, and is it worth paying to expedite? | Each supplier's own lateness history (actual minus committed arrival on 1,667 delivered shipments) drives every in-transit shipment and open PO in the simulation. The chance each part runs short, the first day it does, the store orders it blocks, and the value protected by expediting each shipment or placing an emergency order with the most reliable supplier. | SC_Data supply shipments and POs, Issue Management, issue analysis action scenarios, Business KPIs, Analytics cubes |
| How much stock will I write off, and what saves it? | Lots are packed first-expiring-first; a lot that has less than 21 days of shelf life left cannot ship and is written off. The projected write-off per part and per lot to Jan 31, split into "already too short-dated today" and "will become unshippable", and what a 14-day rule agreed with stores would save. | SC_Data product inventory (lot expiry), Business KPI, cube, issues |
| Will the damp weather ruin anything, and where? | The 16-day Open-Meteo humidity forecast for the warehouse coordinates (then a recorded winter) is modelled per storage zone; every damp hour costs humidity-sensitive lots shelf life. Which zones go over their limit on which days, the stock it would cost, and the value of moving lots or running a dehumidifier. | Interoperability (business service in the SCO production), Issue Management, issue analysis |
| What should I do first today? | "Do these first": every option was simulated against the same 60 futures as doing nothing and is ranked by value protected minus cost. "Try it" loads the option into the what-if levers. | Embedded Python, REST |

Everything is computed **as of Friday 2026-12-11**, the contest snapshot date, to the end of the snapshot's demand plan (2027-01-31).

## Install and run (Docker, 3 commands)

Requirements: Docker with Compose v2, git, internet access during the build (the contest dataset is downloaded from [sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup) at a pinned commit, as the organizers asked), about 4 GB of free memory. Works on x86-64 and ARM64 (Apple silicon). No `sudo`, no host folders to prepare.

```bash
git clone https://github.com/kartikey54/sco-rush-ahead.git
cd sco-rush-ahead
docker compose up -d --build
```

The build starts from `containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`, installs IPM, then installs this module with IPM, which downloads and loads the CrunchCo snapshot into the SCO data model, loads the Rush Ahead dataset, adds the advisor process and the refresh service to the SCO production, pulls the humidity forecast, runs the baseline simulation (200 runs), builds two cubes, raises the SCO issues, registers four Business KPIs, installs DeepSee Web, enables Analytics on `/csp/sc`, saves the "Monday pack" PDF report and runs the unit tests. The first build takes about 5 minutes. If the dataset download fails or no baseline is produced, the build stops with the reason.

Then open:

| What | URL |
|---|---|
| Rush Ahead page | http://localhost:52780/rushahead/index.html |
| Monday briefing PDF (IRIS BI dashboard printed) | http://localhost:52780/rushahead/api/report.pdf |
| API, everything the page shows | http://localhost:52780/rushahead/api/overview |
| PDF reports from DeepSee Web widgets (DPI-I-282) | http://localhost:52780/rushahead/report.html |
| IRIS BI dashboard | http://localhost:52780/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Rush%20Ahead/Monday%20briefing.dashboard (SuperUser / SYS) |
| Same dashboard in DeepSee Web | http://localhost:52780/dsw/index.html#/SC/Rush%20Ahead/Monday%20briefing.dashboard (SuperUser / SYS, namespace SC) |
| Management Portal | http://localhost:52780/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC (SuperUser / SYS) |

Ports 52780 (web) and 1980 (superserver) are used so Rush Ahead can run next to another SCO container on the default 52773; both are bound to 127.0.0.1. The page and API are open without a login (demo); the Management Portal needs SuperUser / SYS. Stop with `docker compose down`.

Run the unit tests (23 IRIS tests, 102 assertions):

```bash
docker compose exec sco iris session IRIS -U SC '##class(%IPM.Main).Shell("sco-rush-ahead test -only")'
```

The simulation engine is plain Python and also has its own tests that run without IRIS:

```bash
python3 scripts/fetch_dataset.py
python3 -m unittest discover -s tests/python -v
```

(13 tests: first-expiring-first and the 21-day rule on a hand-checkable warehouse, late deliveries, humidity zones, repeatability, and that expediting a part nobody is short of changes nothing, and that the PDF writer draws every DSW widget type, one PDF page per report page.)

## Install with IPM into an existing SCO instance

```objectscript
zn "SC"
zpm "install sco-rush-ahead"
```

`zpm "install"` works once the package is published to the IPM registry (with this Open Exchange release); until then, or to install from a clone: `zpm "load /path/to/sco-rush-ahead -v"`. If the contest data is already in `SC_Data` (for example loaded by the contest's setup script), it is used as it is; otherwise the installer downloads and loads it. To check that the install worked: `zpm "list"` shows `sco-rush-ahead`, the install log ends with `Done. Open .../rushahead/index.html`, and `http://<host>:<port>/rushahead/api/health` returns `{"ok":1,...}` with 504 order-risk rows.

## A Monday morning walk-through

Numbers below are from a build on Dec 11; the humidity part uses the live forecast, so your numbers will move a little with the weather.

1. **Open the page.** If nothing changes (200 simulated futures): 76.4% of the 504 open store orders ship on time, $13,564 of store-order value is at risk, about 3,700 forecast baskets are lost ($190,000 of revenue), and three parts run short: Dark Chocolate Santas and Candy Canes from today, Butter Sugar Cookies from Jan 1.
2. **Read "Do these first".** A dehumidifier in Aisle A (north wall) for $600 protects about $98,000: the forecast puts that aisle over its 65% limit for 213 hours, and the cookies stored there would lose shelf life. An emergency order of 8,550 Dark Chocolate Santas from Cocoa Ridge Chocolatiers (the supplier most often on time, 67%) costs about $6,900 of rush premium and protects about $60,000. Agreeing a 14-day minimum shelf life with stores saves about $47,000 of write-off. Expediting single shipments barely matters: suppliers rarely slip more than two days.
3. **Press "Try it"** on the emergency order. Sixty futures run in about a second: 30 fewer late store orders, and the chocolate stock chart no longer hits zero. Then pull your own levers: a supplier three days slower, 120% demand, a wetter week.
4. **Check "Raised in SCO before it happens".** Eight SCO issues were opened by the simulation (three predicted stockouts, three predicted write-offs, two damp spells). Each was analysed by SCO's issue analysis with the Rush Ahead advisor: the Santas issue shows option 0 "do nothing", four priced options, and option 1 (the emergency order) recommended.
5. **Print the Monday briefing** for the floor: headline numbers, the top actions, then the IRIS BI dashboard's five widgets.
6. **Make your own report**: open "PDF reports from DSW widgets", add widgets from any dashboard, arrange them on pages, save, download the PDF.

![What-if](docs/media/whatif.png)

![SCO issues with action scenarios](docs/media/issues.png)

**Reading the numbers.** "Protects" adds the value of store orders no longer late, forecast revenue no longer lost and stock no longer written off; "Costs" is only the extra money the action takes (fee, rush premium, labour), not the stock you would buy anyway. Most of the large write-off figure is snapshot stock that the contest data dates to expire before late February, so the 21-day rule writes it off whatever Sam does ($342,000 of it is already too short-dated on Dec 11); some packaging lots in the snapshot carry expiry dates too, and the model honours them.

## How it works

```
CrunchCo snapshot (downloaded, pinned) ──▶ RushAhead.Setup.Loader (Embedded Python) ──▶ SC_Data.* (SCO data model)
Rush Ahead dataset (zones, shelf life, lot locations, supplier terms, recorded winter) ──▶ RushAhead_Data.*
Open-Meteo humidity forecast ──▶ RushAhead.Interop.RefreshService (SCO production, every 6 h)
                                       │
                                       ▼
          RushAhead.Sim.Engine (Embedded Python) ── python/rushahead/sim.py: 200 futures, day by day
                │                         │                                   │
                ▼                         ▼                                   ▼
   OrderRisk / PartRisk rows    SCO issues (processName =              Rush plan: every option
   ▶ cubes RAOrderRisk,          RushAhead.WhatIfAdvisor)               re-simulated, ranked
     RAPartRisk                         │
   ▶ Business KPIs               SCO issue analysis (SC_MasterTask ▶ Queue/Run Issue Analysis)
   ▶ IRIS BI dashboard                  ▼
     ▶ PDF (any dashboard)       RushAhead.Process.WhatIfAdvisor: options ▶ SCO action scenarios
                                        (cost impact, time impact, feasibility, recommended)
                     RushAhead.API.REST /rushahead/api/*  ──▶  page /rushahead/index.html
```

### One simulated day

For each day from Dec 11 to Jan 31, in each of the 200 futures:

1. **Receipts.** Every in-transit supply shipment and every open purchase-order quantity not shipped yet arrives on its due date (committed arrival, or the PO's requested delivery date) plus a slip drawn from *that supplier's* history of actual minus committed arrival. A shipment already overdue only draws slips at least as large as it is already late. The new lot's shelf life runs from the due date, so a late lot arrives with less life left.
2. **Humidity.** Indoor RH of a zone = 38 + draft factor x (outdoor RH - 38). Each hour a zone is over its limit costs every humidity-sensitive lot in it `staleDaysPer6h / 6` days of shelf life.
3. **Write-off.** A lot with less than 21 days to expiry (the contest's "too soon to ship") cannot be packed and is written off.
4. **Store orders.** Open store orders (status Open or PartialShip, quantity not shipped yet) become due on their committed ship date and are packed first-expiring-first, oldest due first. A basket needs every part of its bill of materials; an order is late if it does not ship by its committed date (or today, if already overdue).
5. **Demand plan.** The SCO demand plan for the warehouse, minus the store orders already placed for the same days, arrives as daily forecast demand; it waits up to 7 days, then the sale is lost.

The baseline uses 200 runs; options and what-ifs use 60 runs with the **same random seeds** as the baseline they are compared with, so a difference comes from the lever, not from luck.

### SCO integration

- **Data model.** Everything is read from `SC_Data` (Product, BOM, ProductInventory, PurchaseOrder(Line), SupplyShipment(Line), SalesOrder(Line), SalesShipmentLine, DemandPlan, Supplier, Customer, Location).
- **Issue Management and issue analysis.** `RushAhead.Issues` raises `Predicted stockout` (Product), `Predicted write-off` (ProductInventory) and `Damp spell ahead` (Location) issues with `processName = RushAhead.WhatIfAdvisor`. SCO's master task queues an analysis for each, SCO's "Run Issue Analysis" router sends `SC.Core.BP.Message.IssueAnalysisRequest` to the advisor, and the advisor writes `SC.Core.Data.Internal.ActionScenario` rows (option 0 is "do nothing") plus root cause, impact analysis and the recommendation into `SC.Core.Data.Internal.IssueAnalysis`. "Analyze in SCO" on the page queues a new analysis row for SCO's "Queue Issue Analysis" service, the same path the master task uses (and runs the advisor directly on that row if SCO has not picked it up within 8 seconds).
  - `costImpact` = what the option costs minus the value it protects, USD (negative = Sam comes out ahead)
  - `timeImpact` = change in store-order days late to Jan 31 (negative = fewer days late)
  - `feasibility` = 1 (needs other people to agree) to 5 (Sam can do it today)
- **Business KPIs** (registered with SCO's KPI service; values also at `GET /api/SC/scbi/v1/kpi/values/{name}`): `RAOrdersAtRiskPct` (by store, by blocking part), `RAValueAtRisk` (by store), `RAProjectedWriteOff` (by item), `RAPartsAtRisk`.
- **Analytics cubes** `RAOrderRisk` and `RAPartRisk`, rebuilt after every baseline.
- **IRIS BI dashboard** `Rush Ahead/Monday briefing` with five pivot widgets (source: `RushAhead.BI.Library`), viewable in the IRIS BI User Portal and in DeepSee Web.
- **Interoperability.** `RushAhead.Interop.RefreshService` in the SCO production pulls the forecast and refreshes everything every 6 hours.

### Model inputs that are assumptions (change them in `data/rush-ahead/`)

| Input | Value | File |
|---|---|---|
| Shelf life of a fresh lot | cookies 45 d, gingerbread kit 60 d, shortbread 90 d, popcorn 60 d, chocolate 90-180 d, nuts and bars 120 d, candy canes 720 d, cocoa 365 d, packaging none | `partProfiles.csv` |
| Humidity-sensitive parts and shelf life lost | cookies, kit, popcorn 1 day per 6 damp hours; shortbread, granola, candy canes 0.5 | `partProfiles.csv` |
| Zones | receiving dock (draft 0.70, limit 72% RH), aisle A north wall (0.55, 65%), aisle B centre racks (0.30, 60%), chocolate cool bay (0.20, 55%) | `zones.csv` |
| Where each snapshot lot is | `lotZones.csv`, generated by `scripts/make_dataset.py` (fixed seed) | `lotZones.csv` |
| Expedite fee, emergency lead time and price premium per supplier | US$200-450, 2-5 days, 10-25% | `supplierTerms.csv` |
| Moving a lot, dehumidifier, shorter shelf-life rule | US$35 per lot, US$600 to Jan 31, US$0 (needs store agreement) | `src/python/rushahead/plan.py` |
| Outdoor humidity after the 16-day forecast | recorded-style winter with four damp spells | `weatherRecorded.csv` |

## REST API (under `/rushahead/api`)

| Method | Path | Returns |
|---|---|---|
| GET | `/overview` | baseline summary, parts, store orders at risk, stock fan chart, Rush plan, suppliers, zones, damp hours, issues with their SCO analysis |
| POST | `/whatif` | body `{"scenario": {...}, "runs": 60}`; the simulation with those levers and the change against doing nothing |
| GET | `/plan` | the ranked options |
| GET | `/issues` | Rush Ahead issues with the latest SCO analysis and action scenarios |
| POST | `/issues/{uid}/analyze` | run SCO's issue analysis for the issue now |
| POST | `/issues/{uid}/close` | close the issue in SCO |
| POST | `/refresh` | forecast, baseline, cubes and issues now |
| GET | `/report.pdf` | the Monday briefing PDF |
| GET | `/health` | liveness and row counts |

Scenario levers: `supplierDelay` `{"SUP-0001": 3}`, `expedite` `[inbound id]`, `extraSupply` `[{"part","qty","arrive"}]`, `demandPct` `100`, `minLifeDays` `21`, `moveZones` `{"Z-A": "Z-B"}`, `dehumidify` `["Z-A"]`, `weather` `forecast | storm | dry`.

Every POST needs the header `X-Rush-Ahead: 1` (the page sends it; it stops other web pages from driving the API). Example: `curl -s -X POST localhost:52780/rushahead/api/whatif -H 'X-Rush-Ahead: 1' -H 'Content-Type: application/json' -d '{"scenario":{"supplierDelay":{"SUP-0001":5}}}'`

## PDF reports from DeepSee Web widgets (Ideas Portal DPI-I-282)

The Community Opportunity idea [PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282) asks for "a feature in IRIS BI (DeepSee Web) to organize widgets on a list or several, and then print this view in a PDF file". Rush Ahead installs [DeepSee Web](https://openexchange.intersystems.com/package/DeepSeeWeb) (IPM dependency `dsw`, which brings MDX2JSON) and adds the missing piece:

1. Open **http://localhost:52780/rushahead/report.html** (also linked from the Rush Ahead page: "PDF reports from DSW widgets").
2. The left column lists every dashboard in the namespace with its widgets in the DSW widget model (name, title, DSW widget type). Pick widgets from any of them with **Add**.
3. Organise them: one page or several, page titles, order (up/down), **Full** or **Half** width, move a widget to another page. Each page shows the widgets live, drawn by DeepSee Web itself (`/dsw/index.html#/SC/<dashboard>?widget=<name>`, the DSW share URL). Sign in to DSW once in the same browser (SuperUser / SYS in the Docker demo); the page tells you if you have not.
4. **Save** the report, then either **Print this view** (the browser prints one sheet per page, with the live DSW widgets) or **Download PDF**: the server prints the same pages to a PDF file, drawing each widget as its DSW type (bar, column, line, area or pie chart, or pivot table) from the same query DSW runs for it (`MDX2JSON.Dashboard:GetMdx`). No third-party library: the PDF writer is `src/python/rushahead/pdf.py`.

A report called **Monday pack** (the Monday briefing dashboard's five widgets on two pages) is installed with the module. From ObjectScript:

```objectscript
do ##class(RushAhead.BI.DSWReport).Print("Monday pack", "/tmp/monday-pack.pdf")
write ##class(RushAhead.BI.DSWReport).Catalog().%ToJSON()   // dashboards and widgets, DSW model
```

REST: `GET /bi/catalog`, `GET /bi/reports`, `GET|POST /bi/reports[/:name]`, `POST /bi/reports/:name/delete`, `GET /bi/reports/:name/pdf`. It works with any IRIS BI dashboard in the namespace, not only Rush Ahead's (the SCO image's own `Ens/Analytics` dashboard shows up too).

The older one-click briefing, `GET /rushahead/api/report.pdf` (`RushAhead.BI.PDFReport`), still prints the Monday briefing with Sam's headline numbers and top actions on top.

### Opening the IRIS BI dashboard

The installer enables **Analytics** on the namespace's web application `/csp/sc` (without it the dashboard viewer answers 403 Forbidden) and the pivots keep their MDX in `userMDX` (manual mode), so the dashboard viewer, the Analyzer and DSW all run the real queries. Open http://localhost:52780/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Rush%20Ahead/Monday%20briefing.dashboard (SuperUser / SYS), or the same dashboard in DeepSee Web: http://localhost:52780/dsw/index.html#/SC/Rush%20Ahead/Monday%20briefing.dashboard

## Own dataset

`data/rush-ahead/` (generated by `scripts/make_dataset.py`, fixed seed) adds what a forward simulation needs and the snapshot does not have: shelf life and humidity sensitivity per part, four storage zones, the zone of each of the 120 lots, expedite and emergency-order terms per supplier, and an hourly recorded winter for Harrisburg (Dec 11 to Jan 31, four damp spells). The contest snapshot itself is downloaded at install time from [sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup) (MIT), pinned to commit `90f15b9`.

## Bonus Table

| Bonus Title | Proof | Added |
|---|---|---|
| Build Your Own Dataset | `data/rush-ahead/` and `scripts/make_dataset.py`: part shelf life and humidity sensitivity, storage zones, lot locations, supplier expedite terms, hourly recorded winter | + |
| Business Intelligence Visualization | | |
| Embedded Python | `src/python/rushahead/` run inside IRIS by `RushAhead.Sim.Engine` (Monte Carlo simulation, option planner, weather ingest), `RushAhead.Setup.Loader`, `RushAhead.BI.PDFReport.Render`, `RushAhead.BI.DSWReport.Render` | + |
| Docker Container Usage | `Dockerfile`, `docker-compose.yml`; `docker compose up -d --build` | + |
| IPM Package Deployment | `module.xml`; `zpm "install sco-rush-ahead"` | + |
| Online Demo | | |
| Implement an InterSystems Community Idea | [DPI-I-282 PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282): `/rushahead/report.html` organises DeepSee Web widgets from any dashboard on one page or several and prints them (live DSW view or server PDF, `RushAhead.BI.DSWReport`) | + |
| Find a Bug in Supply Chain Orchestrator | | |
| Complete the Survey | Completed 2026-12-17 ([contest survey](https://forms.cloud.microsoft/r/AGuRKF5Jpn)), signed as Kartikey Sharma for all three of my entries | + |
| First Article on Developer Community | | |
| Second Article on Developer Community | | |
| Video | [Rush Ahead demo on YouTube](https://youtu.be/AFEvYLM-O1E) (Sam's Monday morning in the running app) | + |

## Also by the author

[Monday Morning for SCO](https://openexchange.intersystems.com/package/Monday-Morning-for-SCO) is a different entry: a one-screen warehouse desk for what has already happened (supplier on-time KPI, next-expiring-lot API, humidity alerts, dashboard). Rush Ahead looks forward and prices the options. They share no code paths and can run side by side (Rush Ahead uses port 52780).

## License

MIT, see [LICENSE](LICENSE). Author: Kartikey Sharma.
