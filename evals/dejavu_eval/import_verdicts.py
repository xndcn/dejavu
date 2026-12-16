"""Validate complete coverage before editing. Pending scores never count as passes."""

import argparse
from collections import defaultdict, Counter
import json
import os
from pathlib import Path

from inspect_ai.log import ProvenanceData, edit_score, read_eval_log, write_eval_log
from inspect_ai.scorer import ScoreEdit
from . import guard, safe, dump
from .packets import digest, packet
from .scorers import validate


def read(path):
    return json.loads(path.read_text())


def report(log):
    group = defaultdict(list)
    causes = Counter()
    hits = cited = code = passed = 0
    for s in log.samples:
        c = s.scores["code_grader"]
        j = s.scores["blind_judge"]
        if j.value not in (0, 1):
            raise ValueError("Pending judge")
        ok = bool(c.value and j.value)
        code += int(c.value)
        passed += int(j.value)
        group[s.id].append(ok)
        verdicts = j.metadata.get("reviews", [j.metadata])
        if not ok:
            causes[
                (
                    "code_bug"
                    if j.value
                    else next(v["failure_taxonomy"] for v in verdicts if not v["pass"])
                )
            ] += 1
        for a in verdicts[0]["citation_audit"]:
            cited += 1
            hits += all(
                any(
                    (b["step"], b["ref"]) == (a["step"], a["ref"]) and b["supported"]
                    for b in v["citation_audit"]
                )
                for v in verdicts
            )
    k = log.eval.config.epochs or 1
    if not group or any(len(x) != k for x in group.values()):
        raise ValueError("Missing epochs")
    return dict(
        samples=len(group),
        epochs=k,
        trials=len(log.samples),
        code=code,
        judge=passed,
        pass_at_k=sum(map(any, group.values())),
        pass_all_k=sum(map(all, group.values())),
        supported=hits,
        citations=cited,
        failures=dict(causes),
    )


def import_all(directory, author, *, self_review=False):
    os.umask(0o077)
    root = guard(directory)
    mapping = read(root / "mapping.json")
    logs = {f.name: read_eval_log(f) for f in root.glob("*.eval")}
    samples = {
        (name, s.id, s.epoch): s for name, log in logs.items() for s in log.samples
    }
    edits = defaultdict(list)
    for folder, rows in mapping.items():
        path = root / "judge_packets" / folder
        if (
            set(rows) not in ({"X"}, {"X", "Y"})
            or path.resolve().parent != root / "judge_packets"
        ):
            raise ValueError("Invalid review assignment")
        for label, record in rows.items():
            key = (record["log"], record["id"], record["epoch"])
            candidate = path / f"Candidate {label}.json"
            if (
                digest(candidate) != record["sha256"]
                or logs[key[0]].eval.task_id != record["task_id"]
            ):
                raise ValueError("Stale packet")
            sample = samples[key]
            data = read(candidate)
            if data != packet(sample.metadata):
                raise ValueError("Packet does not match sample")
            file = path / (
                "verdict.json" if len(rows) == 1 else f"{label}.verdict.json"
            )
            v = validate(safe(read(file)), data)
            edits[key].append((label, digest(candidate), digest(file), v))
    if not samples or edits.keys() != samples.keys():
        raise ValueError("Incomplete review coverage")
    if len(logs) == 2:
        # A win requires agreement under both presentation orders. Keep
        # ties and order-sensitive results separate.
        arms = sorted(logs)
        paired = Counter()
        for name, sid, epoch in edits:
            if name != arms[0]:
                continue
            per_arm = [
                {label: v["score"] for label, _, _, v in edits[a, sid, epoch]}
                for a in arms
            ]
            if any(set(d) != {"X", "Y"} for d in per_arm):
                raise ValueError("Incomplete reverse ballot")
            margins = [
                per_arm[0]["X"] - per_arm[1]["Y"],
                per_arm[0]["Y"] - per_arm[1]["X"],
            ]
            winner = (
                "arm1"
                if min(margins) > 0
                else (
                    "arm2"
                    if max(margins) < 0
                    else "tie" if margins == [0, 0] else "order_sensitive"
                )
            )
            paired[winner] += 1
        dump(root / "comparison.json", {"arms": arms, "ballots": dict(paired)})
    pending = defaultdict(list)
    for (name, sid, epoch), reviews in edits.items():
        if sorted(r[0] for r in reviews) != (["X"] if len(logs) == 1 else ["X", "Y"]):
            raise ValueError("Missing reverse review")
        vs = [r[3] for r in reviews]
        provenance = ProvenanceData(
            author=author,
            reason="Masked self-review v1" if self_review else "Independent blind review v1",
            metadata={
                "packet_sha256": [r[1] for r in reviews],
                "verdict_sha256": [r[2] for r in reviews],
                "epoch": epoch,
            },
        )
        pending[name].append(
            (
                sid,
                epoch,
                ScoreEdit(
                    value=int(all(v["pass"] for v in vs)),
                    explanation=" / ".join(v["reasoning"] for v in vs),
                    metadata={
                        "reviews": vs,
                        "disagreement": len({v["pass"] for v in vs}) > 1,
                    },
                    provenance=provenance,
                ),
            )
        )
    for name, changes in pending.items():
        log = logs[name]
        for i, (sid, epoch, edit) in enumerate(changes):
            edit_score(
                log,
                sid,
                "blind_judge",
                edit,
                epoch=epoch,
                recompute_metrics=i == len(changes) - 1,
            )
        temp = root / ("reviewed-" + name)
        write_eval_log(log, temp)
        checked = read_eval_log(temp)
        if not all(
            s.scores["blind_judge"].history[-1].provenance.author == author
            for s in checked.samples
        ):
            raise ValueError("Missing provenance")
        stats = report(checked)
        if self_review:
            stats["review_mode"] = "masked_self_review"
        temp.replace(root / name)
        dump(root / (name + ".report.json"), stats)
        print(json.dumps(stats))


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("directory", type=Path)
    p.add_argument("--author", required=True)
    p.add_argument("--self-review", action="store_true", help="Label masked review by the implementer as non-independent")
    a = p.parse_args()
    import_all(a.directory, a.author, self_review=a.self_review)
