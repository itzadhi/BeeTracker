#!/usr/bin/env python3
"""Independent Python Decimal cross-check for BeeTracker financial formulas."""

from decimal import Decimal, ROUND_HALF_UP


def round_paise(d: Decimal) -> int:
    return int(d.quantize(Decimal("1"), rounding=ROUND_HALF_UP))


def main() -> None:
    # Account balance with transfer netting to zero
    a = 100000 + 50000 - 20000 - 15000
    b = 15000
    assert a == 115000 and b == 15000 and (a + b) == 130000

    # Savings rate
    rate = ((Decimal(50000) - Decimal(20000)) / Decimal(50000)) * Decimal(100)
    assert rate == Decimal("60")

    # Simple interest: P=100000, R=10%, T=2
    si = round_paise(Decimal(100000) * Decimal(10) * Decimal(2) / Decimal(100))
    assert si == 20000

    # EMI: P=1,00,000 INR (10,000,000 paise), 12% annual, 12 months
    p = Decimal(10000000)
    r = Decimal(12) / Decimal(12) / Decimal(100)
    n = 12
    factor = (Decimal(1) + r) ** n
    emi = round_paise(p * r * factor / (factor - Decimal(1)))
    assert emi == 888488, f"Expected 888488, got {emi}"

    # 10,000 alternating rows net to exactly zero
    total = sum(101 if i % 2 == 0 else -101 for i in range(10000))
    assert total == 0

    print("Decimal cross-check PASSED: balance=130000, rate=60.0%, si=20000, emi=888488, 10k_net=0")


if __name__ == "__main__":
    main()
