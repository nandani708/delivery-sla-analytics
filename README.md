# Delivery SLA & Order-Defect Analytics (SQL)

**Where do marketplace deliveries break their promise, why, and what is it costing?**
An end-to-end SQL analysis of ~96K delivered e-commerce orders, from raw-data audit to root cause to impact sizing.

*By Nandani Maheshwari (IIT Madras)*

**Stack:** SQL (DuckDB, PostgreSQL-compatible syntax) · Python (runner only) · HTML/SVG dashboard
**Data:** [Olist public e-commerce dataset](https://github.com/olist/work-at-olist-data) (Brazil, 2016–2018, MIT licence). 7 linked tables: orders, order items, reviews, customers, sellers, products, category translation.
**Dashboard:** [`docs/index.html`](docs/index.html) (open in a browser or via GitHub Pages)

---

## Executive summary

| Metric | Value |
|---|---|
| Delivered orders analysed (after cleaning) | **96,432** (99.95% of delivered) |
| SLA breach rate (delivered after promised date) | **6.77%** |
| Order Defect Rate (late **or** 1–2★) | **15.3%** |
| Avg delivery time vs avg promised time | **12.6 days vs 24.4 days** |
| GMV flowing through defective orders | **17.6% (R$ 2.33M)** |
| Late orders avoidable by fixing seller handover | **~1,347 (20.6% of all late orders)** |

## Key findings

**1. Late seller handover makes a late delivery ~3.9× more likely.**
When a seller hands the parcel to the courier after its shipping deadline, the order misses its delivery promise **20.9%** of the time, vs **5.4%** when the seller is on time.

**2. But most delays happen in transit, not at the seller.**
72% of late orders had an on-time seller; for those, courier transit averaged **31.6 days** (vs ~8 days for on-time orders). Seller discipline is a lever, but last-mile capacity is the bigger one.

**3. Lateness is the single biggest driver of bad ratings.**
Late orders average **2.27★ vs 4.29★** for on-time orders; **62%** of late orders get 1–2★ (vs 9%). Late orders are just 6.8% of volume but **32.5% of all 1–2★ reviews**. Ratings fall with every extra day: 3.29★ at 1–3 days late, **1.70★ at 8+ days**.

**4. Failures are concentrated and predictable.**
- **Sellers:** the worst 10% (63 of 627 sellers with 30+ orders) handle 6.4% of orders but **15.6% of late orders**.
- **Regions:** north-eastern states breach 2–4× more than São Paulo (Maranhão 17.5%, Ceará 13.8% vs SP 4.5%), and also pay the most for freight (26.3% of basket value in MA vs 13.9% in SP).
- **Time:** breaches spike under demand stress, in Black Friday month (Nov 2017: 12.4%) and in Feb–Mar 2018 (up to **26% in the worst week**).

**5. Delivery promises are heavily padded.**
The platform promises 24.4 days on average but delivers in 12.6; 79% of orders arrive 7+ days early. Padding hides operational problems and likely costs conversion at checkout.

**6. A late first order is associated with lower repeat purchase** (3.1% vs 4.0% repeat rate). Repeat rates are low overall, so this is directional.

## Recommendations

1. **Seller handover SLA programme.** Alert sellers approaching their shipping deadline; put the worst-decile sellers on a performance improvement plan, and down-rank persistent breachers. *Sized impact: ~20% fewer late orders.*
2. **Region-specific promise dates.** Promise by destination state and season instead of one padded estimate: tighten in SP/MG/PR, stay realistic in the North-East.
3. **Peak-season playbook.** Add courier capacity and earlier cut-offs ahead of Black Friday and similar peaks, where breach rates triple.
4. **Track ODR weekly** (late OR 1–2★) as the north-star health metric for operations, with a 4-week rolling view to separate noise from trend.

## What's in the repo

| File | What it does | SQL techniques |
|---|---|---|
| `sql/00_load.sql` | Loads the raw CSVs | `read_csv_auto` |
| `sql/01_data_hygiene.sql` | 7 data-quality checks, builds the clean order-level table | CTEs, `ROW_NUMBER` de-duplication, `FILTER` aggregates, multi-table joins |
| `sql/02_sla_breach.sql` | Breach rate overall / by month / by state; root cause seller vs courier | CTEs, `RANK`, window `SUM() OVER ()` for % of total |
| `sql/03_defect_rate.sql` | ODR, rating vs lateness, promise padding | `CASE` bucketing, conditional aggregation |
| `sql/04_seller_performance.sql` | Seller scorecards, deciles, worst-per-state, weekly trend | `NTILE`, `RANK ... PARTITION BY`, `PERCENT_RANK`, `LAG`, rolling `AVG ... ROWS BETWEEN`, `QUALIFY` |
| `sql/05_impact_and_cohorts.sql` | Retention cohorts, GMV at risk, freight economics, impact sizing, category hot-spots | cohort CTEs, `COUNT() OVER (PARTITION BY)`, nested window logic |
| `results/` | Output of every query as CSV | |
| `run_all.py` | Runs all modules in order and saves results | |
| `build_dashboard.py` | Builds the dashboard from `results/` | |

## Data-quality notes

The audit (`01_data_hygiene.sql`) found and handled: 8 "delivered" orders with no delivery timestamp, 23 orders delivered before courier pickup (excluded), 547 orders with multiple reviews (latest kept), 1,359 orders handed to the courier before payment approval (kept; flagged as a source-system timestamp issue), and 610 products with no category (labelled `unknown`).

**Definitions:** *Late* = delivered on a calendar day after the promised date. *Seller missed ship deadline* = courier pickup after the latest `shipping_limit_date` of the order's items. *Defect* = late or review score ≤ 2.

## Run it yourself

```bash
pip install duckdb pandas
python run_all.py          # builds olist.duckdb, runs every query, writes results/
python build_dashboard.py  # writes docs/index.html
```
Place the Olist CSVs in `data/` first (download from the link above).
