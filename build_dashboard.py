"""Build docs/index.html: a self-contained KPI dashboard from results/*.csv.
No external libraries - charts are inline SVG drawn by a small script,
so the page works offline and on GitHub Pages."""
import json
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).parent
R = lambda n: pd.read_csv(ROOT / "results" / f"{n}.csv")

sla = R("sla_headline").iloc[0]
odr = R("odr_headline").iloc[0]
gmv = R("gmv_at_risk").iloc[0]
pad = R("promise_padding").iloc[0]
imp = R("impact_sizing_seller_handover").iloc[0]
conc = R("failure_concentration").iloc[0]

data = {
    "kpis": [
        {"label": "SLA breach rate", "value": f"{sla.sla_breach_pct:.1f}%", "note": f"{int(sla.orders):,} delivered orders"},
        {"label": "Order defect rate", "value": f"{odr.order_defect_rate_pct:.1f}%", "note": "late or rated 1-2 stars"},
        {"label": "Avg delivery time", "value": f"{sla.avg_delivery_days:.1f} d", "note": f"vs {pad.avg_promised_days:.1f} d promised"},
        {"label": "GMV on defective orders", "value": f"{gmv.pct_gmv_on_defective_orders:.1f}%", "note": f"R$ {gmv.gmv_on_defective_orders/1e6:.2f}M"},
        {"label": "Late orders avoidable", "value": f"{imp.pct_of_late_orders_avoidable:.1f}%", "note": f"~{int(imp.est_late_orders_avoided):,} orders if seller handover fixed"},
    ],
    "national": float(sla.sla_breach_pct),
    "monthly": R("sla_monthly_trend")[["month", "sla_breach_pct", "orders"]].to_dict("records"),
    "state": R("sla_by_state")[["customer_state", "sla_breach_pct", "orders"]].to_dict("records"),
    "bucket": R("rating_by_days_late_bucket")[["bucket", "avg_review_score", "orders"]].to_dict("records"),
    "handover": R("breach_rate_by_seller_handover")[["seller_handover", "sla_breach_pct", "orders"]].to_dict("records"),
    "decile": R("seller_deciles")[["breach_decile", "avg_breach_pct", "sellers"]].to_dict("records"),
    "freight": R("freight_unit_economics_by_state")[["customer_state", "freight_pct_of_value", "orders"]].to_dict("records"),
    "conc": {"orders": float(conc.worst10pct_share_of_orders), "late": float(conc.worst10pct_share_of_late_orders)},
}

html = (ROOT / "dashboard_template.html").read_text().replace("__DATA__", json.dumps(data))
(ROOT / "docs").mkdir(exist_ok=True)
(ROOT / "docs" / "index.html").write_text(html)
print("wrote docs/index.html")
