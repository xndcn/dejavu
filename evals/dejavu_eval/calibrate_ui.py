"""Local-only interactive web workbench for blind human calibration of anchors."""

from __future__ import annotations

import argparse
import os
import re
import tempfile
from pathlib import Path
from typing import Any

import yaml
from fastapi import FastAPI, HTTPException, Query
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse
from inspect_ai.log import read_eval_log

from . import BASE, LAB, guard
from .calibrate import agreement

_LOOPBACK_HOSTS = {"127.0.0.1", "localhost", "::1"}
_SAFE_IMAGE_NAME = re.compile(r"^[a-zA-Z0-9_-]+$")
_HTML_PATH = Path(__file__).with_name("calibrate_ui.html")


def _check_host(host: str) -> str:
    cleaned = (host or "").strip().lower()
    if cleaned not in _LOOPBACK_HOSTS:
        raise ValueError(
            f"Refusing to bind calibration UI to non-loopback host: {host!r}"
        )
    return cleaned


def _atomic_write_yaml(path: Path, data: Any) -> None:
    os.umask(0o077)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".cal-", suffix=".yaml", dir=path.parent)
    tmp_path = Path(tmp_name)
    try:
        os.chmod(tmp_path, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            yaml.safe_dump(data, fh, allow_unicode=True, sort_keys=False)
        tmp_path.replace(path)
    finally:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)


def _auto_find_log(anchors_path: Path) -> Path | None:
    drafts = anchors_path.with_name("review-drafts.yaml")
    task_id = None
    if drafts.is_file():
        rows = yaml.safe_load(drafts.read_text(encoding="utf-8")) or []
        for row in rows:
            if isinstance(row, dict) and row.get("task_id"):
                task_id = str(row["task_id"])
                break
    runs_dir = LAB / "runs"
    if not runs_dir.is_dir():
        return None
    candidates = sorted(runs_dir.rglob("*.eval"))
    if task_id:
        for cand in candidates:
            if task_id in cand.name:
                return cand
    for preferred in ("private", "public"):
        sub = runs_dir / preferred
        if sub.is_dir():
            found = sorted(sub.glob("*.eval"))
            if found:
                return found[-1]
    return candidates[-1] if candidates else None


class CalibrationStore:
    def __init__(
        self,
        anchors_path: Path,
        log_path: Path | None = None,
        drafts_path: Path | None = None,
    ) -> None:
        self.anchors_path = guard(anchors_path)
        self.log_path = guard(log_path) if log_path else None
        self.drafts_path = (
            guard(drafts_path)
            if drafts_path
            else guard(self.anchors_path.with_name("review-drafts.yaml"))
        )
        raw = yaml.safe_load(self.anchors_path.read_text(encoding="utf-8"))
        if not isinstance(raw, list) or not raw:
            raise ValueError("Anchors YAML must be a non-empty list")
        self.rows: list[dict[str, Any]] = [dict(r) for r in raw]
        self.log = read_eval_log(self.log_path) if self.log_path else None
        self.samples: dict[tuple[str, int], Any] = (
            {(s.id, s.epoch): s for s in (self.log.samples or [])}
            if self.log
            else {}
        )
        self.rubrics: dict[str, Any] = {}
        for rf in (BASE / "rubrics").glob("*.yaml"):
            self.rubrics[rf.stem] = yaml.safe_load(rf.read_text(encoding="utf-8"))
        gt = BASE / "fixtures/images/ground_truth.yaml"
        self.image_truth: dict[str, Any] = (
            yaml.safe_load(gt.read_text(encoding="utf-8")) if gt.is_file() else {}
        )

    def _sample_for(self, row: dict[str, Any]) -> Any | None:
        return self.samples.get((row["id"], row["epoch"]))

    def _judge_value(self, row: dict[str, Any]) -> bool | None:
        sample = self._sample_for(row)
        if sample and sample.scores and "blind_judge" in sample.scores:
            val = sample.scores["blind_judge"].value
            if val in (0, 1):
                return bool(val)
        j = row.get("judge")
        return j if type(j) is bool else None

    def _code_info(self, sample: Any | None) -> dict[str, Any] | None:
        if not sample or not sample.scores or "code_grader" not in sample.scores:
            return None
        sc = sample.scores["code_grader"]
        return {
            "passed": bool(sc.value == 1),
            "explanation": sc.explanation or "",
            "checks": dict(sc.metadata or {}),
        }

    def _judge_detail(self, row: dict[str, Any], sample: Any | None) -> dict[str, Any] | None:
        if sample and sample.scores and "blind_judge" in sample.scores:
            sc = sample.scores["blind_judge"]
            if sc.value in (0, 1):
                meta = sc.metadata or {}
                reviews = meta.get("reviews")
                if not reviews and "reasoning" in meta:
                    reviews = [meta]
                return {
                    "passed": bool(sc.value == 1),
                    "explanation": sc.explanation or "",
                    "reviews": reviews or [],
                }
        j = self._judge_value(row)
        if j is None:
            return None
        return {
            "passed": j,
            "explanation": str(row.get("draft_review") or ""),
            "reviews": [],
        }

    def metrics(self) -> dict[str, Any]:
        merged = [
            {
                "id": r["id"],
                "epoch": r["epoch"],
                "domain": r.get("domain") or "",
                "human": r.get("human"),
                "judge": self._judge_value(r),
                "human_note": r.get("human_note") or "",
            }
            for r in self.rows
        ]
        stats = agreement(merged)
        tp = fp = tn = fn = 0
        disagreements = []
        for idx, m in enumerate(merged):
            h, j = m["human"], m["judge"]
            if type(h) is not bool or type(j) is not bool:
                continue
            if h and j:
                tp += 1
            elif (not h) and j:
                fp += 1
            elif (not h) and (not j):
                tn += 1
            else:
                fn += 1
            if h != j:
                disagreements.append(
                    {
                        "index": idx,
                        "id": m["id"],
                        "epoch": m["epoch"],
                        "domain": m["domain"],
                        "human": h,
                        "judge": j,
                        "human_note": m["human_note"],
                    }
                )
        return {
            **stats,
            "matrix": {"tp": tp, "fp": fp, "tn": tn, "fn": fn},
            "disagreements": disagreements,
        }

    def progress(self) -> dict[str, int]:
        labeled = sum(1 for r in self.rows if type(r.get("human")) is bool)
        passed = sum(1 for r in self.rows if r.get("human") is True)
        failed = sum(1 for r in self.rows if r.get("human") is False)
        return {
            "total": len(self.rows),
            "labeled": labeled,
            "remaining": len(self.rows) - labeled,
            "passed": passed,
            "failed": failed,
        }

    def list_state(self, *, reveal: bool = False) -> dict[str, Any]:
        items = []
        for idx, row in enumerate(self.rows):
            sample = self._sample_for(row)
            code = self._code_info(sample)
            human = row.get("human") if type(row.get("human")) is bool else None
            judge = self._judge_value(row)
            show_judge = reveal or (human is not None)
            workflow = (
                sample.metadata["case"]["workflow"]
                if sample and sample.metadata and "case" in sample.metadata
                else (row.get("domain") or "")
            )
            items.append(
                {
                    "index": idx,
                    "id": row["id"],
                    "epoch": row["epoch"],
                    "domain": row.get("domain") or workflow,
                    "workflow": workflow,
                    "human": human,
                    "human_note": row.get("human_note") or "",
                    "code_pass": code["passed"] if code else None,
                    "judge": judge if show_judge else None,
                    "agree": (
                        (human == judge)
                        if (show_judge and human is not None and judge is not None)
                        else None
                    ),
                }
            )
        return {
            "anchors_path": str(self.anchors_path),
            "log_path": str(self.log_path) if self.log_path else None,
            "drafts_path": str(self.drafts_path),
            "progress": self.progress(),
            "metrics": self.metrics(),
            "items": items,
        }

    def get_item(self, index: int, *, reveal: bool = False) -> dict[str, Any]:
        if not 0 <= index < len(self.rows):
            raise KeyError("Anchor index out of range")
        row = self.rows[index]
        sample = self._sample_for(row)
        human = row.get("human") if type(row.get("human")) is bool else None
        show_judge = reveal or (human is not None)
        case = (
            sample.metadata.get("case", {})
            if sample and sample.metadata
            else {}
        )
        bundle = (
            sample.metadata.get("bundle", {})
            if sample and sample.metadata
            else {}
        )
        workflow = case.get("workflow") or row.get("domain") or ""
        tools = [
            {
                "name": sp.get("name"),
                "status": sp.get("status"),
                "summary": sp.get("summary"),
                "input": sp.get("input"),
                "output": sp.get("output"),
            }
            for run in bundle.get("transcript", [])
            for sp in run.get("spans", [])
            if sp.get("kind") == "toolCall"
        ]
        image_fixtures = list(case.get("imageFixtures") or [])
        image_facts = [
            {"name": name, "fact": self.image_truth.get(name, "")}
            for name in image_fixtures
        ]
        return {
            "index": index,
            "anchor": {
                "id": row["id"],
                "epoch": row["epoch"],
                "domain": row.get("domain") or workflow,
                "draft": row.get("draft") or "",
                "draft_pass_if": row.get("draft_pass_if") or "",
                "draft_fail_if": row.get("draft_fail_if") or "",
                "human": human,
                "human_note": row.get("human_note") or "",
            },
            "task": {
                k: case[k]
                for k in (
                    "workflow",
                    "question",
                    "expect",
                    "atUtc",
                    "date",
                    "tid",
                    "uid",
                    "mode",
                    "remote",
                    "seed",
                    "boardIds",
                    "scopedBoardIds",
                    "visibleBoardIds",
                    "persona",
                    "profiles",
                    "imageFixtures",
                )
                if k in case
            },
            "rubric": self.rubrics.get(workflow),
            "imageFacts": image_facts,
            "outcome": bundle.get("outcome", []),
            "evidencePack": bundle.get("evidencePack", []),
            "remoteCalls": bundle.get("remoteCalls", []),
            "tools": tools,
            "codeGrader": self._code_info(sample),
            "judgeLocked": not show_judge,
            "judge": self._judge_detail(row, sample) if show_judge else None,
        }

    def update_label(
        self, index: int, *, human: bool | None, human_note: str | None = None
    ) -> dict[str, Any]:
        if not 0 <= index < len(self.rows):
            raise KeyError("Anchor index out of range")
        if human is not None and type(human) is not bool:
            raise ValueError("human must be boolean or null")
        row = self.rows[index]
        row["human"] = human
        if human_note is not None:
            cleaned = human_note.strip()
            if cleaned:
                row["human_note"] = cleaned
            else:
                row.pop("human_note", None)
        _atomic_write_yaml(self.anchors_path, self.rows)
        return {
            "item": self.get_item(index),
            "progress": self.progress(),
            "metrics": self.metrics(),
        }

    def sync_drafts(self) -> dict[str, Any]:
        merged = []
        task_id = self.log.eval.task_id if self.log else None
        for row in self.rows:
            sample = self._sample_for(row)
            detail = self._judge_detail(row, sample)
            out = dict(row)
            if detail is not None:
                out["judge"] = detail["passed"]
                out["draft_review"] = detail["explanation"]
            if task_id:
                out["task_id"] = task_id
            merged.append(out)
        _atomic_write_yaml(self.drafts_path, merged)
        return {
            "path": str(self.drafts_path),
            "metrics": self.metrics(),
        }


def create_app(
    anchors_path: Path,
    log_path: Path | None = None,
    drafts_path: Path | None = None,
) -> FastAPI:
    store = CalibrationStore(anchors_path, log_path=log_path, drafts_path=drafts_path)
    app = FastAPI(title="Dejavu Human Calibration Workbench", docs_url=None, redoc_url=None)

    @app.get("/", response_class=HTMLResponse)
    def index_page() -> HTMLResponse:
        return HTMLResponse(
            content=_HTML_PATH.read_text(encoding="utf-8"),
            headers={"Cache-Control": "no-store"},
        )

    @app.get("/api/state")
    def api_state(reveal: int = Query(0, ge=0, le=1)) -> JSONResponse:
        return JSONResponse(
            store.list_state(reveal=bool(reveal)),
            headers={"Cache-Control": "no-store"},
        )

    @app.get("/api/item/{index}")
    def api_item(index: int, reveal: int = Query(0, ge=0, le=1)) -> JSONResponse:
        try:
            data = store.get_item(index, reveal=bool(reveal))
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        return JSONResponse(data, headers={"Cache-Control": "no-store"})

    @app.post("/api/item/{index}")
    def api_update(index: int, payload: dict[str, Any]) -> JSONResponse:
        if "human" not in payload:
            raise HTTPException(status_code=400, detail="Missing 'human' field")
        try:
            res = store.update_label(
                index,
                human=payload["human"],
                human_note=payload.get("human_note"),
            )
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        return JSONResponse(res, headers={"Cache-Control": "no-store"})

    @app.post("/api/sync-drafts")
    def api_sync_drafts() -> JSONResponse:
        return JSONResponse(store.sync_drafts(), headers={"Cache-Control": "no-store"})

    @app.get("/api/fixture-image/{name}")
    def api_fixture_image(name: str) -> FileResponse:
        if not _SAFE_IMAGE_NAME.fullmatch(name):
            raise HTTPException(status_code=400, detail="Invalid fixture name")
        img_dir = (BASE / "fixtures/images").resolve()
        target = (img_dir / f"{name}.png").resolve()
        if target.parent != img_dir or not target.is_file():
            raise HTTPException(status_code=404, detail="Fixture image not found")
        return FileResponse(target, media_type="image/png")

    return app


def main() -> None:
    os.umask(0o077)
    p = argparse.ArgumentParser(
        description="Local blind-first human calibration workbench for Dejavu eval anchors."
    )
    p.add_argument(
        "anchors",
        nargs="?",
        default=str(LAB / "calibration/anchors.yaml"),
        help="Path to private anchors.yaml (outside Git)",
    )
    p.add_argument(
        "--log",
        default=None,
        help="Optional matching .eval log (auto-detected from review-drafts.yaml if omitted)",
    )
    p.add_argument("--drafts", default=None, help="Optional review-drafts.yaml output path")
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=8765)
    args = p.parse_args()

    host = _check_host(args.host)
    anchors_path = guard(args.anchors)
    log_path = guard(args.log) if args.log else _auto_find_log(anchors_path)
    drafts_path = guard(args.drafts) if args.drafts else None

    app = create_app(anchors_path, log_path=log_path, drafts_path=drafts_path)
    print(f"Dejavu Calibration Workbench: http://{host}:{args.port}")
    print(f"  Anchors: {anchors_path}")
    print(f"  Eval log: {log_path or '(none)'}")

    import uvicorn

    uvicorn.run(app, host=host, port=args.port, log_level="warning")


if __name__ == "__main__":
    main()
