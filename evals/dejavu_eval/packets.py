"""Expose only task, candidate output, scoped evidence and tool observations."""

import hashlib
import json
import secrets
from pathlib import Path

import yaml
from . import BASE, SCHEMA, dump, safe, guard

OMIT = {
    "model",
    "provider",
    "protocol",
    "promptHash",
    "steps",
    "runId",
    "elapsedMs",
    "createdAtMs",
    "updatedAtMs",
    "elapsed_ms",
    "auditSummary",
    "durationMs",
}


def scrub(obj, names):
    if isinstance(obj, dict):
        return {k: scrub(v, names) for k, v in obj.items() if k not in OMIT}
    if isinstance(obj, list):
        return [scrub(v, names) for v in obj]
    if isinstance(obj, str):
        for name in names:
            if name:
                obj = obj.replace(name, "[blind]")
    return obj


def packet(meta, names=()):
    case, bundle = meta["case"], meta["bundle"]
    rubric = yaml.safe_load(
        (BASE / "rubrics" / (case["workflow"] + ".yaml")).read_text()
    )
    data = dict(
        task={
            k: case[k]
            for k in (
                "question",
                "expect",
                "atUtc",
                "date",
                "tid",
                "uid",
                "persona",
                "profiles",
                "boardIds",
                "scopedBoardIds",
                "visibleBoardIds",
                "imageFixtures",
                "mode",
                "remote",
            )
            if k in case
        },
        rubric=rubric,
        outcome=bundle["outcome"],
        evidencePack=bundle["evidencePack"],
        remoteCalls=bundle["remoteCalls"],
        tools=[
            {k: s.get(k) for k in ("name", "input", "output", "status")}
            for run in bundle["transcript"]
            for s in run["spans"]
            if s["kind"] == "toolCall"
        ],
    )
    if case["workflow"] in ("proofread", "suggestTitles"):
        data["task"].update(
            {
                k: case[k]
                for k in ("draft", "selection", "boardName", "typeName")
                if k in case
            }
        )
    if case.get("imageFixtures"):
        labels = yaml.safe_load(
            (BASE / "fixtures/images/ground_truth.yaml").read_text()
        )
        data["imageFacts"] = [labels[name] for name in case["imageFixtures"]]
    return scrub(safe(data), [*names, case.get("model")])


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def export(logs, directory):
    parent = guard(directory)
    dest = parent / "judge_packets"
    dest.mkdir(mode=0o700, parents=True, exist_ok=False)
    index, groups = {}, {}
    for log in logs:
        for s in log.samples:
            groups.setdefault((s.id, s.epoch), []).append((log, s))
    if any(len(g) not in {1, 2} for g in groups.values()):
        raise ValueError("Use exactly two arms per comparison")
    for group in groups.values():
        if len(group) != len(logs):
            raise ValueError("Unpaired sample")
        secrets.SystemRandom().shuffle(group)
        for order in ([group, group[::-1]] if len(group) == 2 else [group]):
            name = secrets.token_hex(8)
            folder = dest / name
            folder.mkdir(mode=0o700)
            records = {}
            for label, (log, s) in zip(("X", "Y"), order):
                path = folder / f"Candidate {label}.json"
                dump(path, packet(s.metadata))
                records[label] = dict(
                    log=Path(log.location).name,
                    id=s.id,
                    epoch=s.epoch,
                    sha256=digest(path),
                    task_id=log.eval.task_id,
                )
            index[name] = records
    dump(parent / "mapping.json", index)
    (dest / "verdict.schema.json").write_bytes(SCHEMA.read_bytes())
    (dest / "protocol.md").write_bytes((BASE / "AGENT_JUDGE_PROTOCOL.md").read_bytes())
    return dest
