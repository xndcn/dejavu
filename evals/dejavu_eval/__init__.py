"""Private-by-default, snapshot-backed Dejavu evaluation."""

import json
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "evals"
LAB = Path.home() / ".local/share/dejavu-labs/evals"
EXE = ROOT / "tool/.eval_cache/bundle/bin/eval_driver"
SCHEMA = BASE / "rubrics/verdict.schema.json"


def guard(path, private=True):
    dest = Path(path).expanduser().resolve()
    if private and any((p / ".git").exists() for p in (dest, *dest.parents)):
        raise ValueError("Private output inside Git is forbidden")
    return dest


def safe(value):
    if isinstance(value, str):
        key = os.getenv("OPENAI_API_KEY")
        if key:
            value = value.replace(key, "[REDACTED]")
        return re.sub(
            r"(?i)\b(?:(?:set-)?cookie\s*[:=][^\r\n]*|bearer\s+\S+|sk-[\w.-]+|(?:api[_-]?key|authorization|password|formhash)\s*[:=]\s*\S+)",
            "[REDACTED]",
            value,
        )
    if isinstance(value, dict):
        return {
            safe(k): safe(v)
            for k, v in value.items()
            if not re.fullmatch("(?i)authorization|cookie|set-cookie|api[_-]?key", k)
        }
    if isinstance(value, list):
        return [safe(v) for v in value]
    return value


def dump(path, data):
    path.write_text(json.dumps(safe(data), ensure_ascii=False, indent=2))
