import re
import pytest
from app.tracking import new_tracking_code
from app.priority import priority_score


def test_tracking_code_format_and_uniqueness():
    codes = {new_tracking_code() for _ in range(2000)}
    assert len(codes) == 2000
    assert all(re.fullmatch(r"KW-\d{4}-[2-9A-HJ-NP-Z]{5}", c) for c in codes)


def test_priority_matches_spec_formula():
    # severity 3, 4 confirmations, main road, near school, 10 days old
    assert priority_score(3, 4, "main", True, 10) == 300 + 8 + 10 + 8 + 5


def test_priority_caps():
    capped = priority_score(2, 99, "local", False, 400)
    assert capped == 200 + 20 + 3 + 0 + 15  # confirmations cap 10, age cap 30 days


def test_old_minor_item_does_not_outrank_new_hazard():
    old_minor = priority_score(1, 0, "main", True, 400)
    new_severe = priority_score(3, 0, "local", False, 0)
    assert new_severe > old_minor


def test_invalid_severity_rejected():
    with pytest.raises(ValueError):
        priority_score(5, 0, "local", False, 0)


def test_severity_always_outranks_any_combination_of_other_factors():
    best_minor = priority_score(1, 999, "main", True, 9999)
    worst_moderate = priority_score(2, 0, "local", False, 0)
    assert worst_moderate > best_minor
