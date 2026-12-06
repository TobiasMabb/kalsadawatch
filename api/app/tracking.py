"""Tracking codes: KW-<year>-<5 chars>. Random, non-guessable, easy to read aloud."""
import secrets
from datetime import datetime, timezone

# No 0/O or 1/I, so codes survive being read out or typed from a screenshot.
ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"


def new_tracking_code(now: datetime | None = None) -> str:
    year = (now or datetime.now(timezone.utc)).year
    suffix = "".join(secrets.choice(ALPHABET) for _ in range(5))
    return f"KW-{year}-{suffix}"
