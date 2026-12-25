# BeeTracker Financial Formulas (`docs/formulas.md`)

All monetary calculations use **integer minor units (paise, `1 INR = 100 paise`)** in `lib/utils/finance_formulas.dart` and round **once at the end**. Zero never displays a sign.

| Metric | Formula | Edge Rule | Example |
| --- | --- | --- | --- |
| Account Balance | `opening + income - expense + transfersIn - transfersOut` | Transfers never count as income/expense; two sides net to `0` | `100000 + 50000 - 20000 = 130000` (`₹1,300.00`) |
| Net Savings | `income - expense` | Negative allowed for deficit | `50000 - 20000 = 30000` (`₹300.00`) |
| Savings Rate % | `(income - expense) / income * 100` | Returns `0.0` when `income <= 0` (never `NaN`) | `(50000 - 20000) / 50000 * 100 = 60.0%` |
| Percent Change | `(current - previous) / |previous| * 100` | Returns `null` when `previous == 0` (UI shows `New` / `—`) | `(120 - 100) / 100 * 100 = +20.0%` |
| Category Share % | Largest-remainder rounding of `cat / total * 100` | Always sums to **exact `100`** when `total > 0` | `[1, 1, 1] -> [34, 33, 33]` |
| Budget Used % | `spent / budget * 100` | Returns `0.0` when `budget <= 0` | `75000 / 100000 * 100 = 75.0%` |
| Budget Remaining | `budget - spent` | Negative means over budget | `100000 - 120000 = -20000` (`-₹200.00`) |
| Goal Progress % | `clamp(saved / target * 100, 0, 100)` | Ring clamped `0..100`; real amount shown | `150000 / 100000 -> 100.0%` |
| Daily Average | `round(total / days)` | Returns `0` when `days <= 0` | `31000 / 31 = 1000` |
| Recurring Date | Month-end preserved via `anchorDay` | `Jan 31 + 1m = Feb 28/29`, next `Mar 31` | Leap year `2024-02-29` handled |
| EMI | `P * r * (1+r)^n / ((1+r)^n - 1)` | `r = annualRate / 12 / 100`; `0%` -> `P / n` | Verified in Python `Decimal` cross-check |
| Simple Interest | `P * R * T / 100` | Rounded once to nearest paisa | `100000 * 10 * 2 / 100 = 20000` |
| Compound Interest | `P * (1 + r/n)^(n*t) - P` | Rounded once to nearest paisa | Verified in unit + Python tests |

## Time Zones & Periods
- Timestamps are stored in **UTC** ISO 8601 and converted to local time zone (default **IST `UTC+05:30`**) for period boundaries (`Today`, `This Week` starting Monday, `This Month`).
