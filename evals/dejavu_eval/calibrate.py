"""Attach independent reviews to anchor drafts. Human labels are never inferred."""

import argparse
import os
import yaml
from . import guard, safe


def agreement(rows):
    pairs = [
        (r["human"], r["judge"])
        for r in rows
        if None not in (r.get("human"), r.get("judge"))
    ]
    n = len(pairs)
    if not n:
        return {"n": 0, "agreement": None, "kappa": None}
    if not all(type(x) is bool for pair in pairs for x in pair):
        raise ValueError("Labels must be boolean")
    observed = sum(a == b for a, b in pairs) / n
    p, q = (sum(col) / n for col in zip(*pairs))
    expected = p * q + (1 - p) * (1 - q)
    return {
        "n": n,
        "agreement": observed,
        "kappa": (observed - expected) / (1 - expected) if expected != 1 else None,
    }


def attach(rows, log):
    by_id = {(s.id, s.epoch): s for s in log.samples}
    result = []
    for row in rows:
        sample = by_id[row["id"], row["epoch"]]
        judge = sample.scores["blind_judge"]
        if judge.value not in (0, 1):
            raise ValueError("Unrated anchor")
        result.append(
            {
                **row,
                "judge": bool(judge.value),
                "draft_review": judge.explanation,
                "task_id": log.eval.task_id,
            }
        )
    return result


if __name__ == "__main__":
    os.umask(0o077)
    p = argparse.ArgumentParser()
    p.add_argument("anchors")
    p.add_argument("--log")
    p.add_argument("--output")
    args = p.parse_args()
    rows = yaml.safe_load(guard(args.anchors).read_text())
    if args.log:
        from inspect_ai.log import read_eval_log

        rows = attach(rows, read_eval_log(guard(args.log)))
    if args.output:
        with guard(args.output).open("x") as f:
            yaml.safe_dump(safe(rows), f, allow_unicode=True, sort_keys=False)
    print(agreement(rows))
