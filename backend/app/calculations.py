from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP

TAX_RATE = Decimal("0.20")
MAINTENANCE_PER_MILE = Decimal("0.15")
BREAK_INTERVAL_MINUTES = 80


def money(value: Decimal | float | int) -> Decimal:
    return Decimal(str(value)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def as_utc(value: datetime | None) -> datetime | None:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def total_minutes(started_at: datetime, ended_at: datetime | None, now: datetime | None = None) -> int:
    start = as_utc(started_at)
    end = as_utc(ended_at) or as_utc(now)
    if start is None or end is None:
        return 0
    return max(int((end - start).total_seconds() // 60), 0)


def metrics(
    *,
    started_at: datetime,
    ended_at: datetime | None,
    gross_earnings: Decimal,
    miles: Decimal,
    gas_cost: Decimal,
    other_expenses: Decimal,
    now: datetime | None = None,
) -> dict[str, Decimal | int]:
    minutes = total_minutes(started_at, ended_at, now)
    hours = Decimal(minutes) / Decimal(60) if minutes else Decimal("0")
    tax_set_aside = money(gross_earnings * TAX_RATE)
    maintenance_reserve = money(miles * MAINTENANCE_PER_MILE)
    net_profit = money(gross_earnings - gas_cost - other_expenses - tax_set_aside - maintenance_reserve)
    gross_hourly = money(gross_earnings / hours) if hours else Decimal("0.00")
    net_hourly = money(net_profit / hours) if hours else Decimal("0.00")
    earnings_per_mile = money(gross_earnings / miles) if miles else Decimal("0.00")

    return {
        "total_minutes": minutes,
        "gross_hourly": gross_hourly,
        "net_hourly": net_hourly,
        "earnings_per_mile": earnings_per_mile,
        "tax_set_aside": tax_set_aside,
        "maintenance_reserve": maintenance_reserve,
        "net_profit": net_profit,
    }


def break_status(minutes: int) -> dict[str, str | int]:
    if minutes >= 8 * 60:
        return {"level": "warning", "message": "Fatigue warning: consider ending your shift or taking a recovery break.", "suggested_minutes": 30}
    if minutes >= BREAK_INTERVAL_MINUTES:
        intervals = minutes // BREAK_INTERVAL_MINUTES
        next_due = (intervals + 1) * BREAK_INTERVAL_MINUTES
        return {
            "level": "due",
            "message": "Break due: head to your closest safe comfort zone, park, and confirm arrival to begin a 15 minute reset.",
            "suggested_minutes": 15,
            "next_due_minutes": next_due,
        }
    remaining = BREAK_INTERVAL_MINUTES - minutes
    return {"level": "ready", "message": f"Keep stacking clean trips. Break cash-in unlocks in {remaining} min.", "suggested_minutes": 0, "next_due_minutes": BREAK_INTERVAL_MINUTES}
