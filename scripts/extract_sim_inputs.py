#!/usr/bin/env python3
"""
FulôFiló — Extract Monte Carlo simulation inputs from live sales data.
==============================================================================
Queries the DuckDB views (backed by data/parquet/*.parquet) populated by
scripts/sync_excel.py and writes data/sim_input_cohort.json.

Usage:
    python3 scripts/extract_sim_inputs.py [--year 2024]

Defaults:
    - lead_time_days = 14.0
    - lead_time_std  = 3.0
    - service_level  = 0.95

Vendor-specific lead times can be overridden via config/sim_vendor_lead_times.json
or by setting the FULOFILO_VENDOR_LEAD_TIMES environment variable to a JSON path.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path
from typing import Any

import duckdb

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT / "data"
PARQUET_DIR = DATA_DIR / "parquet"
OUTPUT_PATH = DATA_DIR / "sim_input_cohort.json"
DEFAULT_LEAD_TIME_DAYS = 14.0
DEFAULT_LEAD_TIME_STD = 3.0
DEFAULT_SERVICE_LEVEL = 0.95


def _load_vendor_lead_times() -> dict[str, dict[str, float]]:
    """Load optional per-SKU vendor lead-time overrides."""
    paths = [
        Path(os.environ["FULOFILO_VENDOR_LEAD_TIMES"]) if "FULOFILO_VENDOR_LEAD_TIMES" in os.environ else None,
        ROOT / "config" / "sim_vendor_lead_times.json",
    ]
    for path in paths:
        if path and path.exists():
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    return {str(k): v for k, v in data.items()}
            except (json.JSONDecodeError, OSError):
                pass
    return {}


def _get_effective_year(conn: duckdb.DuckDBPyConnection, requested_year: int | None) -> int | None:
    """Return the requested year if it has sales; otherwise fall back to the latest year present."""
    if requested_year is None:
        return None

    row = conn.execute(f"""
        SELECT COUNT(*) AS n
        FROM read_parquet('{PARQUET_DIR / "daily_sales.parquet"}')
        WHERE Date LIKE '{requested_year}%'
    """).fetchone()
    if row and row[0] and row[0] > 0:
        return requested_year

    years = conn.execute(f"""
        SELECT DISTINCT substr(CAST(Date AS VARCHAR), 1, 4) AS year
        FROM read_parquet('{PARQUET_DIR / "daily_sales.parquet"}')
        WHERE Date IS NOT NULL AND Date <> ''
        ORDER BY year
    """).fetchall()
    available = [int(y[0]) for y in years if y[0] and y[0].isdigit()]
    if available:
        fallback = available[-1]
        print(
            f"[extract_sim_inputs] Warning: no sales found for {requested_year}; "
            f"falling back to latest available year ({fallback}).",
            file=sys.stderr,
        )
        return fallback
    return None


def _build_stats_query(year: int | None) -> str:
    """Build the daily-demand statistics CTE for the chosen year."""
    sales_p = PARQUET_DIR / "daily_sales.parquet"
    where = ""
    if year is not None:
        where = f"WHERE Date LIKE '{year}%'"
    return f"""
        daily AS (
            SELECT
                sku,
                Date,
                SUM(CAST(Quantity AS DOUBLE)) AS day_qty
            FROM read_parquet('{sales_p}')
            {where}
            GROUP BY sku, Date
        ),
        nonzero AS (
            SELECT sku, Date, day_qty FROM daily WHERE day_qty > 0
        ),
        stats AS (
            SELECT
                sku,
                SUM(day_qty)                              AS total_qty,
                COUNT(DISTINCT Date)                      AS active_days,
                AVG(day_qty)                              AS avg_day_qty,
                COALESCE(STDDEV_SAMP(day_qty), 0.0)     AS std_day_qty
            FROM nonzero
            GROUP BY sku
        )
    """


def _extract_sku_inputs(year: int | None) -> list[dict[str, Any]]:
    """Return a list of SKUInput-shaped dictionaries from live data."""
    products_p = PARQUET_DIR / "products.parquet"
    inventory_p = PARQUET_DIR / "inventory.parquet"

    for p in (products_p, inventory_p, PARQUET_DIR / "daily_sales.parquet"):
        if not p.exists():
            raise SystemExit(f"[extract_sim_inputs] Required parquet not found: {p}")

    conn = duckdb.connect()
    effective_year = _get_effective_year(conn, year)

    vendor_overrides = _load_vendor_lead_times()

    query = f"""
        WITH {_build_stats_query(effective_year)},
        ranked AS (
            SELECT
                p.sku,
                p.full_name,
                p.abc_class,
                p.revenue,
                i.current_stock,
                i.lead_time_days               AS inventory_lead_time,
                COALESCE(s.total_qty, 0.0)     AS total_qty,
                COALESCE(s.active_days, 0)     AS active_days,
                COALESCE(s.avg_day_qty, 0.0)   AS avg_day_qty,
                COALESCE(s.std_day_qty, 0.0)   AS std_day_qty
            FROM read_parquet('{products_p}') p
            LEFT JOIN read_parquet('{inventory_p}') i ON p.sku = i.sku
            LEFT JOIN stats s ON p.sku = s.sku
        )
        SELECT *
        FROM ranked
        WHERE abc_class = 'A' AND COALESCE(current_stock, 0) > 0
        ORDER BY revenue DESC
    """

    rows = conn.execute(query).fetchall()
    columns = [desc[0] for desc in conn.description]
    records = [dict(zip(columns, row)) for row in rows]

    if not records:
        # Fallback: any SKU with active inventory and sales history.
        query = f"""
            WITH {_build_stats_query(effective_year)},
            ranked AS (
                SELECT
                    p.sku,
                    p.full_name,
                    p.abc_class,
                    p.revenue,
                    i.current_stock,
                    i.lead_time_days               AS inventory_lead_time,
                    COALESCE(s.total_qty, 0.0)       AS total_qty,
                    COALESCE(s.active_days, 0)       AS active_days,
                    COALESCE(s.avg_day_qty, 0.0)     AS avg_day_qty,
                    COALESCE(s.std_day_qty, 0.0)     AS std_day_qty
                FROM read_parquet('{products_p}') p
                LEFT JOIN read_parquet('{inventory_p}') i ON p.sku = i.sku
                LEFT JOIN stats s ON p.sku = s.sku
            )
            SELECT *
            FROM ranked
            WHERE COALESCE(current_stock, 0) > 0
            ORDER BY revenue DESC
            LIMIT 20
        """
        rows = conn.execute(query).fetchall()
        records = [dict(zip(columns, row)) for row in rows]
        print(
            "[extract_sim_inputs] Warning: no Class A SKUs with inventory; "
            "falling back to top active-inventory SKUs.",
            file=sys.stderr,
        )

    conn.close()

    inputs: list[dict[str, Any]] = []
    for r in records:
        sku = str(r["sku"])
        override = vendor_overrides.get(sku, {})
        lead_time = float(override.get("lead_time_days", r["inventory_lead_time"] or DEFAULT_LEAD_TIME_DAYS))
        lead_std = float(override.get("lead_time_std", DEFAULT_LEAD_TIME_STD))

        active_days = int(r["active_days"] or 1)
        total_qty = float(r["total_qty"] or 0.0)
        daily_avg = total_qty / active_days if active_days > 0 else 0.0
        daily_std = float(r["std_day_qty"] or 0.0)

        # Ensure a minimum positive std to keep the simulation well-conditioned.
        if daily_std <= 0.0:
            daily_std = max(daily_avg * 0.1, 0.1)

        inputs.append(
            {
                "sku": sku,
                "name": str(r["full_name"]),
                "daily_avg_demand": round(daily_avg, 4),
                "daily_demand_std": round(daily_std, 4),
                "lead_time_days": round(lead_time, 2),
                "lead_time_std": round(lead_std, 2),
                "current_stock": float(r["current_stock"] or 0.0),
                "service_level": DEFAULT_SERVICE_LEVEL,
            }
        )

    return inputs


def main() -> None:
    parser = argparse.ArgumentParser(description="Build Monte Carlo SKU cohort from live parquet data.")
    parser.add_argument(
        "--year",
        type=int,
        default=2024,
        help="Calendar year for sales history (default: 2024; falls back to latest year if absent).",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=OUTPUT_PATH,
        help="Path to write the SKUInput JSON cohort.",
    )
    args = parser.parse_args()

    inputs = _extract_sku_inputs(args.year)
    if not inputs:
        raise SystemExit("[extract_sim_inputs] No suitable SKUs found for simulation cohort.")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(inputs, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[extract_sim_inputs] Wrote {len(inputs)} SKUs to {args.output}")


if __name__ == "__main__":
    main()
