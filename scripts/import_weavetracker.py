#!/usr/bin/env python3
"""
Reusable, idempotent importer for WeaveTracker SQLite backups -> BeeTracker Supabase.

Reads credentials strictly from environment variables:
  - SUPABASE_URL
  - SUPABASE_SERVICE_ROLE_KEY
  - IMPORT_USER_PASSWORD

Never logs or prints passwords or service-role keys.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sqlite3
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone, timedelta
from typing import Any

IST = timezone(timedelta(hours=5, minutes=30))


def clean_text(value: Any) -> str:
    if value is None:
        return ""
    return re.sub(r"\s+", " ", str(value)).strip()


def parse_amount(value: Any) -> float:
    if value is None:
        return 0.0
    if isinstance(value, (int, float)):
        return float(value)
    cleaned = str(value).replace("₹", "").replace(",", "").strip()
    if not cleaned:
        return 0.0
    return float(cleaned)


def normalize_occurred_at(entry_date: str | None, created_at: str | None) -> str:
    date_str = clean_text(entry_date)
    if not date_str:
        raise ValueError("Missing entry_date")
    # Preserve time-of-day from created_at if same date or valid timestamp, else 09:00 IST
    time_part = "09:00:00"
    created_str = clean_text(created_at)
    if created_str:
        for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S"):
            try:
                dt_c = datetime.strptime(created_str[:19], fmt)
                time_part = dt_c.strftime("%H:%M:%S")
                break
            except ValueError:
                pass
    dt_local = datetime.strptime(f"{date_str} {time_part}", "%Y-%m-%d %H:%M:%S").replace(
        tzinfo=IST
    )
    return dt_local.astimezone(timezone.utc).isoformat()


def infer_category(particulars: str, tx_type: str) -> str:
    p = particulars.lower()
    if tx_type == "income":
        if any(k in p for k in ("opening", "iob", "tmb", "federal", "bank")):
            return "Bank & Opening"
        if any(k in p for k in ("water", "ro")):
            return "Water Income"
        if any(k in p for k in ("loom", "cloth", "beam", "yarn", "weave")):
            return "Business Income"
        return "Income"

    if any(k in p for k in ("diesel", "petrol", "fuel", "auto", "vehicle", "tn37", "tn60")):
        return "Fuel & Vehicle"
    if any(k in p for k in ("emi", "loan", "interest", "bank", "chits", "chit")):
        return "Loan & EMI"
    if any(k in p for k in ("loom", "spares", "workshop", "yarn", "cone", "sizing", "warp")):
        return "Loom & Workshop"
    if any(k in p for k in ("water", "ro ")):
        return "Water Purchase"
    if any(k in p for k in ("eb", "electric", "power", "bill", "recharge", "wifi", "gas")):
        return "Utilities & Bills"
    if any(k in p for k in ("salary", "wages", "advance", "bata", "driver", "staff", "worker")):
        return "Wages & Staff"
    if any(k in p for k in ("tea", "food", "lunch", "dinner", "hotel", "snacks", "grocery")):
        return "Food & Dining"
    if any(k in p for k in ("bus", "travel", "ticket", "toll", "fare")):
        return "Transport"
    if any(k in p for k in ("medical", "hospital", "pharmacy", "doctor")):
        return "Medical"
    return "General Expense"


def http_json(
    method: str,
    url: str,
    service_key: str,
    body: Any = None,
    extra_headers: dict[str, str] | None = None,
) -> Any:
    headers = {
        "apikey": service_key,
        "Authorization": f"Bearer {service_key}",
        "Content-Type": "application/json",
    }
    if extra_headers:
        headers.update(extra_headers)
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        err_body = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {e.code} {method} {url}: {err_body}") from e


def find_auth_user_by_email(base_url: str, service_key: str, email: str) -> dict[str, Any] | None:
    target = email.strip().lower()
    page = 1
    while True:
        res = http_json(
            "GET",
            f"{base_url}/auth/v1/admin/users?page={page}&per_page=200",
            service_key,
        )
        users = res.get("users", []) if isinstance(res, dict) else []
        for u in users:
            if (u.get("email") or "").strip().lower() == target:
                return u
        if len(users) < 200:
            return None
        page += 1


def ensure_target_user(
    base_url: str,
    service_key: str,
    email: str,
    password: str,
    dry_run: bool,
) -> tuple[str, str]:
    existing = find_auth_user_by_email(base_url, service_key, email)
    if existing:
        uid = existing["id"]
        if not dry_run:
            http_json(
                "PUT",
                f"{base_url}/auth/v1/admin/users/{uid}",
                service_key,
                body={
                    "password": password,
                    "email_confirm": True,
                },
            )
        return "existing", uid

    if dry_run:
        return "would_create", "(new user - will be created on import)"

    created = http_json(
        "POST",
        f"{base_url}/auth/v1/admin/users",
        service_key,
        body={
            "email": email.strip().lower(),
            "password": password,
            "email_confirm": True,
            "user_metadata": {
                "onboarding_completed": False,
            },
        },
    )
    uid = created["id"]
    http_json(
        "POST",
        f"{base_url}/rest/v1/profiles?on_conflict=id",
        service_key,
        body={
            "id": uid,
            "display_name": None,
            "default_currency": "INR",
            "onboarding_completed": False,
        },
        extra_headers={"Prefer": "resolution=merge-duplicates,return=minimal"},
    )
    return "created", uid


def load_and_clean_rows(db_path: str, email: str) -> dict[str, Any]:
    conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    cur = conn.cursor()
    user_row = cur.execute(
        "SELECT id, full_name, email FROM users WHERE lower(email) = lower(?)",
        (email.strip(),),
    ).fetchone()
    if not user_row:
        raise ValueError(f"User {email} not found in SQLite users table")

    src_uid, src_name, src_email = user_row
    raw_rows = cur.execute(
        """
        SELECT id, entry_date, particulars, notes, income, expense, balance, created_at
        FROM personal_entries
        WHERE user_id = ?
        ORDER BY entry_date ASC, created_at ASC, id ASC
        """,
        (src_uid,),
    ).fetchall()
    conn.close()

    valid_rows: list[dict[str, Any]] = []
    problem_rows: list[dict[str, Any]] = []
    seen_keys: set[str] = set()
    duplicates = 0
    total_income = 0.0
    total_expense = 0.0
    dates: list[str] = []

    for row in raw_rows:
        row_id, entry_date, particulars, notes, income_raw, expense_raw, _bal, created_at = row
        p_clean = clean_text(particulars)
        n_clean = clean_text(notes)
        inc = parse_amount(income_raw)
        exp = parse_amount(expense_raw)

        if not p_clean and not n_clean and inc == 0.0 and exp == 0.0:
            problem_rows.append({"id": row_id, "reason": "Empty row"})
            continue
        if inc > 0 and exp > 0:
            problem_rows.append({"id": row_id, "reason": "Both income and expense > 0"})
            continue
        if inc <= 0 and exp <= 0:
            problem_rows.append({"id": row_id, "reason": "Zero or negative amount"})
            continue

        try:
            occurred_at = normalize_occurred_at(entry_date, created_at)
        except Exception as exc:
            problem_rows.append({"id": row_id, "reason": f"Invalid date: {exc}"})
            continue

        tx_type = "income" if inc > 0 else "expense"
        amount = round(inc if inc > 0 else exp, 4)
        note_parts = [x for x in (p_clean, n_clean) if x]
        full_note = " — ".join(note_parts)[:1000] if note_parts else None
        category_name = infer_category(p_clean or n_clean, tx_type)

        stable_key = f"wt:personal:{row_id}"
        if stable_key in seen_keys:
            duplicates += 1
            continue
        seen_keys.add(stable_key)

        if tx_type == "income":
            total_income += amount
        else:
            total_expense += amount
        dates.append(clean_text(entry_date))

        valid_rows.append(
            {
                "sync_id": stable_key,
                "type": tx_type,
                "amount": amount,
                "currency": "INR",
                "category_name": category_name,
                "occurred_at": occurred_at,
                "note": full_note,
            }
        )

    return {
        "source_user_id": src_uid,
        "source_name": src_name,
        "source_email": src_email,
        "raw_count": len(raw_rows),
        "valid_rows": valid_rows,
        "problem_rows": problem_rows,
        "duplicates": duplicates,
        "total_income": total_income,
        "total_expense": total_expense,
        "min_date": min(dates) if dates else None,
        "max_date": max(dates) if dates else None,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Import WeaveTracker data into BeeTracker Supabase")
    parser.add_argument("--email", required=True, help="Target user email")
    parser.add_argument("--db", required=True, help="Path to weavetracker.db")
    parser.add_argument("--dry-run", action="store_true", help="Analyze and resolve user without writing")
    args = parser.parse_args()

    supabase_url = os.environ.get("SUPABASE_URL", "").strip().rstrip("/")
    service_key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "").strip()
    password = os.environ.get("IMPORT_USER_PASSWORD", "")

    if not supabase_url or not service_key:
        print("ERROR: SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY env vars are required.", file=sys.stderr)
        return 1
    if not args.dry_run and not password:
        print("ERROR: IMPORT_USER_PASSWORD env var is required for import.", file=sys.stderr)
        return 1

    report = load_and_clean_rows(args.db, args.email)
    user_status, user_id = ensure_target_user(
        supabase_url, service_key, args.email, password or "unused-dry-run", args.dry_run
    )

    print("=== DRY RUN ===" if args.dry_run else "=== IMPORT ===")
    print(f"Target email:   {args.email.strip().lower()}")
    print(f"User status:    {user_status}")
    print(f"User ID:        {user_id}")
    print(f"Password set:   {'***' if password else '(not needed for dry run)'}")
    print(f"Raw rows:       {report['raw_count']}")
    print(f"Valid rows:     {len(report['valid_rows'])}")
    print(f"Problem rows:   {len(report['problem_rows'])}")
    for p in report["problem_rows"][:10]:
        print(f"  - {p['id']}: {p['reason']}")
    print(f"Duplicates:     {report['duplicates']}")
    print(f"Total income:   INR {report['total_income']:,.2f}")
    print(f"Total expense:  INR {report['total_expense']:,.2f}")
    print(f"Date range:     {report['min_date']} .. {report['max_date']}")

    if args.dry_run:
        return 0

    # Ensure default ledger exists (idempotent)
    ledger_sync_id = f"wt:ledger:{user_id}"
    ledger_rows = http_json(
        "POST",
        f"{supabase_url}/rest/v1/ledgers?on_conflict=owner_id,sync_id",
        service_key,
        body=[
            {
                "owner_id": user_id,
                "name": "Personal",
                "currency": "INR",
                "sync_id": ledger_sync_id,
            }
        ],
        extra_headers={"Prefer": "resolution=merge-duplicates,return=representation"},
    )
    ledger_id = ledger_rows[0]["id"]

    # Ensure default account exists (idempotent)
    acc_sync_id = f"wt:account:main:{user_id}"
    acc_rows = http_json(
        "POST",
        f"{supabase_url}/rest/v1/accounts?on_conflict=user_id,sync_id",
        service_key,
        body=[
            {
                "user_id": user_id,
                "ledger_id": ledger_id,
                "name": "Main Account",
                "type": "cash",
                "balance": 0,
                "currency": "INR",
                "sync_id": acc_sync_id,
            }
        ],
        extra_headers={"Prefer": "resolution=merge-duplicates,return=representation"},
    )
    account_id = acc_rows[0]["id"]

    # Upsert categories (idempotent)
    cat_keys: dict[tuple[str, str], str] = {}
    cat_payload = []
    for r in report["valid_rows"]:
        key = (r["type"], r["category_name"])
        if key not in cat_keys:
            slug = hashlib.sha1(f"{r['type']}:{r['category_name']}".encode()).hexdigest()[:12]
            cat_keys[key] = f"wt:cat:{slug}"
            cat_payload.append(
                {
                    "user_id": user_id,
                    "ledger_id": ledger_id,
                    "name": r["category_name"],
                    "kind": r["type"],
                    "sync_id": cat_keys[key],
                }
            )

    cat_rows = http_json(
        "POST",
        f"{supabase_url}/rest/v1/categories?on_conflict=user_id,sync_id",
        service_key,
        body=cat_payload,
        extra_headers={"Prefer": "resolution=merge-duplicates,return=representation"},
    )
    cat_sync_to_id = {c["sync_id"]: c["id"] for c in cat_rows}

    # Batch upsert transactions (idempotent via user_id,sync_id)
    tx_payload = [
        {
            "user_id": user_id,
            "ledger_id": ledger_id,
            "account_id": account_id,
            "category_id": cat_sync_to_id[cat_keys[(r["type"], r["category_name"])]],
            "type": r["type"],
            "amount": r["amount"],
            "currency": "INR",
            "note": r["note"],
            "occurred_at": r["occurred_at"],
            "sync_id": r["sync_id"],
        }
        for r in report["valid_rows"]
    ]

    inserted = 0
    for i in range(0, len(tx_payload), 500):
        batch = tx_payload[i : i + 500]
        http_json(
            "POST",
            f"{supabase_url}/rest/v1/transactions?on_conflict=user_id,sync_id",
            service_key,
            body=batch,
            extra_headers={"Prefer": "resolution=merge-duplicates,return=minimal"},
        )
        inserted += len(batch)

    print(f"Upserted transactions: {inserted}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
