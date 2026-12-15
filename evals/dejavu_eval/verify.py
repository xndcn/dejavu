"""Read-only investigative queries bound to the packet's step and snapshot."""

import argparse
import asyncio
import json
import os
from pathlib import Path
from inspect_ai.log import read_eval_log
from . import guard
from .driver import trial
from .packets import digest


async def verify(path, step, query, command):
    root = guard(path.resolve().parents[2])
    label = path.stem[-1]
    item = json.loads((root / "mapping.json").read_text())[path.parent.name][label]
    if digest(path) != item["sha256"]:
        raise ValueError("Changed packet")
    log = read_eval_log(root / item["log"])
    s = next(s for s in log.samples if s.id == item["id"] and s.epoch == item["epoch"])
    if not 1 <= step <= len(s.metadata["bundle"]["outcome"]):
        raise ValueError("Invalid step")
    at = s.metadata["bundle"]["outcome"][step - 1]["atUtc"]
    case = {
        k: s.metadata["case"][k]
        for k in (
            "tier",
            "snapshotPath",
            "synthetic",
            "syntheticScenario",
            "imageFixtures",
            "profiles",
            "persona",
            "scopedBoardIds",
            "visibleBoardIds",
            "tid",
        )
        if k in s.metadata["case"]
    }
    if "scopedBoardIds" not in case and s.metadata["case"].get("boardIds") is not None:
        case["scopedBoardIds"] = s.metadata["case"]["boardIds"]
    case.update(
        verify=True,
        atUtc=at,
        steps=[{"sql": {"query": query}} if query else {"sh": {"command": command}}],
    )
    os.environ.pop("OPENAI_API_KEY", None)
    bundle = await trial(case, root)
    if bundle["remoteCalls"] or bundle["llmEvents"]:
        raise ValueError("Unexpected call")
    print(json.dumps(bundle["outcome"], ensure_ascii=False))


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("packet", type=Path)
    p.add_argument("step", type=int)
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--sql")
    g.add_argument("--sh")
    a = p.parse_args()
    asyncio.run(verify(a.packet, a.step, a.sql, a.sh))
