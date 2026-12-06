"""Priority score. Pure function, staff-adjustable weights.

Design note: the original spec formula used severity x 10, which let an old minor report on a main
road near a school outrank a new severe one (43 vs 33). Severity now carries weight 100 while all
other factors together stay under 100 with default weights (max 53), so severity always decides the
tier and the other factors only order reports inside a tier.
"""
from dataclasses import dataclass

ROAD_CLASS_WEIGHT = {"main": 10, "secondary": 6, "local": 3}


@dataclass(frozen=True)
class Weights:
    severity: float = 100
    confirmation: float = 2
    confirmation_cap: int = 10
    sensitive_bonus: float = 8
    age_per_day: float = 0.5
    age_cap_days: int = 30


def priority_score(severity: int, confirmations: int, road_class: str,
                   near_sensitive: bool, age_days: float, w: Weights = Weights()) -> float:
    """Hazardous (severity 4) items are pinned above everything else by the queue, not by this score."""
    if not 1 <= severity <= 4:
        raise ValueError("severity must be 1 to 4")
    return (
        severity * w.severity
        + min(confirmations, w.confirmation_cap) * w.confirmation
        + ROAD_CLASS_WEIGHT.get(road_class, ROAD_CLASS_WEIGHT["local"])
        + (w.sensitive_bonus if near_sensitive else 0)
        + min(max(age_days, 0), w.age_cap_days) * w.age_per_day
    )
