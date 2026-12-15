import argparse
import os
import subprocess
from datetime import datetime
from pathlib import Path

import yaml
from inspect_ai import Task, task, eval as inspect_eval
from inspect_ai.dataset import Sample
from . import BASE, ROOT, LAB, guard, safe
from .driver import dart_driver
from .scorers import code_grader, blind_judge, check_judge_model
from .packets import export


def cases(tier, suite=None, feature=None, ids=None):
    path = (
        Path(suite).expanduser().resolve()
        if suite
        else (BASE if tier == "public" else LAB) / "suites" / tier
    )
    files = [path] if path.is_file() else sorted(path.rglob("*.yaml"))
    data = []
    for f in files:
        entries = yaml.safe_load(f.read_text())
        for case in entries if isinstance(entries, list) else [entries]:
            if feature and case["workflow"] not in feature.split(","):
                continue
            if ids and case["id"] not in ids.split(","):
                continue
            if (
                tier == "private"
                or not f.is_relative_to(BASE / "suites/public")
                or case.get("tier") == "private"
            ):
                case["tier"] = "private"
            if "snapshotPath" in case:
                case["snapshotPath"] = str(
                    (f.parent / Path(case["snapshotPath"]).expanduser()).resolve()
                )
            data.append(safe(case))
    if not data or len({c["id"] for c in data}) != len(data):
        raise ValueError("Empty or duplicate dataset")
    if ids and set(ids.split(",")) != {c["id"] for c in data}:
        raise ValueError("Unknown sample id")
    return data


@task
def dejavu(
    data,
    log_dir,
    judge_mode="agent",
    judge_model=None,
    allow_self_judge=False,
):
    guard(log_dir)
    if judge_mode == "api":
        for c in data:
            check_judge_model(
                c.get("model") or "gpt-6.1-terra",
                judge_model,
                allow_self_judge=allow_self_judge,
            )
    return Task(
        dataset=[
            Sample(
                id=c["id"], input=c.get("question") or c["expect"], metadata={"case": c}
            )
            for c in data
        ],
        solver=dart_driver(str(log_dir)),
        scorer=[code_grader(), blind_judge(judge_mode, judge_model, allow_self_judge)],
    )


def main():
    os.umask(0o077)
    p = argparse.ArgumentParser()
    p.add_argument("--tier", choices=["public", "private"], default="public")
    for opt in (
        "suite",
        "ids",
        "feature",
        "log-dir",
        "compare-models",
        "compare-prompts",
    ):
        p.add_argument("--" + opt)
    p.add_argument("--epochs", type=int, default=1)
    p.add_argument("--concurrency", type=int, default=4)
    p.add_argument("--model", default="gpt-6.1-terra")
    p.add_argument("--judge-mode", choices=["agent", "api"], default="agent")
    p.add_argument("--judge-model", default=None)
    p.add_argument("--allow-self-judge", action="store_true")
    a = p.parse_args()
    try:
        out = guard(
            a.log_dir or LAB / "runs" / datetime.now().strftime("%Y%m%d-%H%M%S-%f")
        )
        data = cases(a.tier, a.suite, a.feature, a.ids)
        if (
            a.epochs < 1
            or a.concurrency < 1
            or (a.compare_models and a.compare_prompts)
        ):
            raise ValueError("Invalid trial configuration")
        arms = [(a.model, {})]
        if a.compare_models or a.compare_prompts:
            if a.judge_mode != "agent":
                raise ValueError("Paired runs require agent XY and YX")
            arms = (
                [(m, {}) for m in a.compare_models.split(",")]
                if a.compare_models
                else [
                    (a.model, yaml.safe_load(Path(f).read_text()))
                    for f in a.compare_prompts.split(",")
                ]
            )
            if len(arms) != 2 or arms[0] == arms[1]:
                raise ValueError("Expected two different arms")
        if a.judge_mode == "api":
            for m, _ in arms:
                check_judge_model(
                    m, a.judge_model, allow_self_judge=a.allow_self_judge
                )
    except (OSError, ValueError, yaml.YAMLError, KeyError) as exc:
        p.error(
            str(exc)
            if isinstance(exc, ValueError) and "judge" in str(exc).lower()
            else "Unsafe log directory, invalid dataset or comparison"
        )
    out.mkdir(mode=0o700, parents=True, exist_ok=True)
    if any(out.iterdir()):
        p.error("Use an empty run directory")
    subprocess.run(
        [ROOT / "tool/build_eval_driver.sh"], cwd=ROOT, check=True, stdout=-1
    )
    logs = []
    for model, overrides in arms:
        samples = [
            {
                **c,
                "model": model,
                "maxOutputTokens": 3200,
                "promptOverride": safe({**c.get("promptOverride", {}), **overrides}),
            }
            for c in data
        ]
        logs += inspect_eval(
            dejavu(
                samples,
                str(out),
                a.judge_mode,
                a.judge_model,
                a.allow_self_judge,
            ),
            model="mockllm/model",
            epochs=a.epochs,
            max_samples=a.concurrency,
            log_dir=str(out),
            display="none",
            log_model_api=False,
            log_images=False,
            fail_on_error=False,
            log_realtime=False,
        )
    if any(
        log.status != "success"
        or len(log.samples or []) != len(data) * a.epochs
        or any(s.error or not s.scores for s in log.samples)
        for log in logs
    ):
        raise SystemExit("Incomplete Inspect run. Check private logs.")
    if a.judge_mode == "agent":
        export(logs, out)
    else:
        from .report import tables, markdown

        for log in logs:
            Path(log.location).with_suffix(".md").write_text(markdown(tables(log)))
    print(out)


if __name__ == "__main__":
    main()
