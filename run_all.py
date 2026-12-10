"""Run every SQL module in order against DuckDB.

Statements preceded by a `-- name: <query_name>` comment are result queries:
their output is printed and saved to results/<query_name>.csv.
All other statements (CREATE TABLE ...) are executed silently.

Usage:  python run_all.py            # run all modules
        python run_all.py 02 03      # run only modules starting with 02 / 03
"""
import re
import sys
from pathlib import Path

import duckdb

ROOT = Path(__file__).parent
con = duckdb.connect(str(ROOT / "olist.duckdb"))
(ROOT / "results").mkdir(exist_ok=True)

only = sys.argv[1:]
for f in sorted((ROOT / "sql").glob("*.sql")):
    if only and not any(f.name.startswith(p) for p in only):
        continue
    print(f"\n=== {f.name} ===")
    text = f.read_text()
    # split on ';' at line end, keep the comments attached to each statement
    for stmt in [s.strip() for s in re.split(r";\s*\n", text) if s.strip()]:
        body = "\n".join(l for l in stmt.splitlines() if not l.strip().startswith("--")).strip()
        if not body:
            continue
        m = re.search(r"--\s*name:\s*(\w+)", stmt)
        if m:
            df = con.execute(body).df()
            df.to_csv(ROOT / "results" / f"{m.group(1)}.csv", index=False)
            print(f"\n-- {m.group(1)} ({len(df)} rows)")
            print(df.head(25).to_string(index=False))
        else:
            con.execute(body)
