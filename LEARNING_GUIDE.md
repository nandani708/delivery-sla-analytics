# Learning guide — how this project works (for interview prep)

Read this alongside each `.sql` file. For every module: **what question it answers, how the SQL does it, and what to say if asked.**

---

## The data model (draw this from memory before an interview)

```
customers --(customer_id)--> orders --(order_id)--> order_items --(seller_id)--> sellers
                                 |                       |
                                 +--(order_id)--> reviews +--(product_id)--> products --> category_translation
```
- `orders` = 1 row per order, with 5 timestamps: purchased → approved → handed to courier → delivered, plus the *promised* (estimated) date.
- `order_items` = 1 row per item. An order can have many items and even many sellers. Each item has a `shipping_limit_date` = the **seller's deadline** to hand over to the courier.
- `customers.customer_id` is per order; `customer_unique_id` is the real person. Use the unique id for repeat-customer analysis.

## Module 1 — Data hygiene (`01_data_hygiene.sql`)
**Question:** can we trust the data, and what does a clean analysis table look like?
- `hygiene_checks` stacks 7 checks with `UNION ALL`; each uses `COUNT(*) FILTER (WHERE ...)`, which is the same as `SUM(CASE WHEN ... THEN 1 ELSE 0 END)`.
- `orders_clean` is built from **CTEs**:
  - `item_agg` rolls items up to order level (`GROUP BY order_id`): number of items, value, freight, latest seller deadline.
  - `review_dedup` keeps one review per order: `ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY review_answer_timestamp DESC)` and then `WHERE rn = 1`. **This is the classic de-duplication pattern. Know it cold.**
- Grain matters: `orders_clean` = 1 row per order; `order_sellers` = 1 row per order × seller.

*If asked "why not just join reviews directly?":* 547 orders have 2+ reviews, so a direct join would duplicate those orders and inflate counts and GMV.

## Module 2 — SLA breach (`02_sla_breach.sql`)
**Question:** how often do we miss the promise, where, and why?
- `AVG(is_late::INT)` gives the breach *rate*: the average of a 0/1 flag is the share of 1s.
- `sla_by_state`: CTE + `HAVING COUNT(*) >= 500` (drop small, noisy states) + `RANK() OVER (ORDER BY ...)`.
- `sla_root_cause`: `COUNT(*) / SUM(COUNT(*)) OVER ()` → % of total in one pass. A window function over an aggregate. Interviewers love this.
- **Root-cause logic:** if the courier picked up the parcel *after* the seller's deadline, the seller started the delay; if the seller was on time but the order was still late, the delay happened in transit.

## Module 3 — Order defect rate (`03_defect_rate.sql`)
**Question:** does lateness actually hurt customers?
- ODR = late OR rated 1–2★ (a common marketplace health metric).
- `CASE WHEN days_vs_promise <= -7 THEN ...` buckets days late into bands. Prefixing labels with "1)", "2)" keeps `ORDER BY` in logical order.
- Insight pattern: **dose-response**. Ratings fall steadily as lateness increases, which strengthens a causal story beyond a single comparison.

## Module 4 — Seller performance (`04_seller_performance.sql`)
**Question:** which sellers and weeks drive failures?
- `NTILE(10) OVER (ORDER BY breach)` splits sellers into 10 equal groups (deciles).
- `RANK() OVER (PARTITION BY seller_state ORDER BY breach DESC)` → ranking *within* each state, then `WHERE state_rank <= 3` = top-N per group. **Top-N per group is the #1 window-function interview question.**
- `PERCENT_RANK()` → each seller's position from 0 to 1, used to pick the worst 10%.
- `LAG(x) OVER (ORDER BY week)` → previous week's value, for week-over-week change.
- `AVG(x) OVER (ORDER BY week ROWS BETWEEN 3 PRECEDING AND CURRENT ROW)` → 4-week rolling average.
- `QUALIFY` filters on a window result directly (DuckDB/Snowflake). In PostgreSQL/MySQL, wrap it in a subquery and use `WHERE` instead.

## Module 5 — Impact (`05_impact_and_cohorts.sql`)
**Question:** what is it costing, and what is fixing it worth?
- Cohorts: `ROW_NUMBER()` finds each customer's first order; `COUNT(*) OVER (PARTITION BY customer)` finds how many orders they ever placed. Both run in the same pass, without self-joins.
- First orders are restricted to before March 2018 so every customer has had time to come back. Otherwise recent customers would look "non-repeat" unfairly (a **right-censoring** bias).
- **Impact sizing:** late-handover orders × (their breach rate − on-time breach rate) = late orders that would not have happened ≈ 1,347. Simple counterfactual logic; say "estimated, assuming the on-time rate would apply".
- Category query: picks each order's highest-value item via `ROW_NUMBER() ... ORDER BY price DESC`, and uses `LEFT JOIN` + `COALESCE` so products with no category aren't lost.

---

## Likely interview questions & short answers
1. **"Walk me through your project in 60 seconds."** Problem (marketplace missing delivery promises) → cleaned 96K orders → found 6.8% breach, root-caused to seller handover vs courier → showed lateness drives 1–2★ ratings → sized fix at ~20% fewer late orders → recommended seller SLA alerts, regional promise dates, peak playbook.
2. **"WHERE vs HAVING?"** WHERE filters rows before grouping; HAVING filters groups after aggregation.
3. **"RANK vs DENSE_RANK vs ROW_NUMBER?"** Ties: RANK skips numbers (1,1,3), DENSE_RANK doesn't (1,1,2), ROW_NUMBER always gives unique numbers (1,2,3).
4. **"How would this apply to Blinkit?"** Same chain, different clock: order → picker/packer at dark store (≈ seller handover) → rider (≈ courier). Metrics map directly: SLA breach = orders over the promised ETA (e.g. 10 min), ODR = late/missing/damaged items, deciles = worst dark stores, weekly LAG/rolling = monitoring during peaks such as festivals and rain.
5. **"Limitations?"** Brazil marketplace, not quick-commerce; promise dates set by the platform; repeat rates are low, so the cohort finding is directional; handover-before-approval timestamps suggest some source-system clock issues.
