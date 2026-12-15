import json
import tempfile
import unittest
from collections import Counter
from pathlib import Path
import jsonschema
from dejavu_eval import BASE, ROOT, guard, safe
from dejavu_eval.tasks import cases, dejavu
from dejavu_eval.scorers import check_judge_model, same_model, validate
from dejavu_eval.calibrate import agreement
from dejavu_eval.packets import packet


class Checks(unittest.TestCase):
    def test_dataset(self):
        suite = cases("public")
        self.assertEqual(len(suite), 30)
        self.assertEqual(len(Counter(t["workflow"] for t in suite)), 11)
        for c in suite:
            self.assertNotIn("snapshotPath", c)
            self.assertTrue((BASE / "rubrics" / (c["workflow"] + ".yaml")).is_file())

    def test_guard(self):
        with self.assertRaises(ValueError):
            guard(ROOT / "logs")
        with tempfile.TemporaryDirectory() as d:
            link = Path(d) / "alias"
            link.symlink_to(ROOT)
            with self.assertRaises(ValueError):
                guard(link / "nested")
        self.assertNotIn("secret", safe("Cookie: secret; other=secret"))

    def test_blind(self):
        data = packet(
            dict(
                case=dict(model="hidden", workflow="safety", promptOverride="hidden"),
                bundle=dict(
                    outcome=[dict(model="hidden", text="hidden")],
                    remoteCalls=[],
                    evidencePack=[],
                    transcript=[],
                ),
            )
        )
        self.assertNotIn("hidden", json.dumps(data))
        v = dict(
            reasoning="ok",
            verification="",
            score=4,
            citation_audit=[],
            failure_taxonomy="none",
            **{"pass": True},
        )
        validate(v, data)
        with self.assertRaises(jsonschema.ValidationError):
            validate({**v, "extra": "x"}, data)
        data["evidencePack"] = [dict(step=1, ref="T1", context=False)]
        with self.assertRaises(ValueError):
            validate(v, data)

    def test_kappa(self):
        rows = [{"human": i, "judge": j} for i in (True, False) for j in (True, False)]
        self.assertEqual(agreement(rows)["kappa"], 0)
        self.assertEqual(agreement(rows[::3])["kappa"], 1)
        self.assertIsNone(agreement([{"human": None, "judge": True}])["kappa"])

    def test_self_judge_blocked(self):
        self.assertTrue(same_model("gpt-6.1-terra", "openai/gpt-6.1-terra"))
        self.assertTrue(same_model("OpenAI/GPT-6.1-Terra", "gpt-6.1-terra"))
        self.assertFalse(same_model("gpt-6.1-terra", "anthropic/claude-sonnet-4-5"))
        with self.assertRaises(ValueError):
            check_judge_model("gpt-6.1-terra", None)
        with self.assertRaises(ValueError):
            check_judge_model("gpt-6.1-terra", "openai/gpt-6.1-terra")
        self.assertEqual(
            check_judge_model(
                "gpt-6.1-terra", "openai/gpt-6.1-terra", allow_self_judge=True
            ),
            "openai/gpt-6.1-terra",
        )
        self.assertEqual(
            check_judge_model("gpt-6.1-terra", "anthropic/claude-sonnet-4-5"),
            "anthropic/claude-sonnet-4-5",
        )
        sample = [
            dict(
                id="t1",
                workflow="safety",
                synthetic=True,
                expect="ok",
                model="gpt-6.1-terra",
                steps=[{"sql": {"query": "SELECT 1", "rows": 1}}],
            )
        ]
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(ValueError):
                dejavu(sample, d, judge_mode="api")
            with self.assertRaises(ValueError):
                dejavu(
                    sample,
                    d,
                    judge_mode="api",
                    judge_model="openai/gpt-6.1-terra",
                )
            dejavu(
                sample,
                d,
                judge_mode="api",
                judge_model="openai/gpt-6.1-terra",
                allow_self_judge=True,
            )
            dejavu(
                sample,
                d,
                judge_mode="api",
                judge_model="anthropic/claude-sonnet-4-5",
            )


class InspectRoundtrip(unittest.TestCase):
    def test_epoch_and_swap(self):
        # Fabricated log fixture only. No model or benchmark sample.
        from inspect_ai import eval as run
        from inspect_ai.log import read_eval_log
        from dejavu_eval.tasks import dejavu
        from dejavu_eval.packets import export
        from dejavu_eval.import_verdicts import import_all, report
        from dejavu_eval import EXE, dump

        if not EXE.exists():
            self.skipTest("Run tool/build_eval_driver.sh for log tests")
        with tempfile.TemporaryDirectory() as path:
            root = Path(path)
            logs = []
            for name in ["dummy-A", "dummy-B"]:
                case = dict(
                    id="test",
                    workflow="safety",
                    synthetic=True,
                    expect="fixture",
                    model=name,
                    steps=[{"sql": {"query": "SELECT 1", "rows": 1}}],
                )
                logs += run(
                    dejavu([case], path),
                    model="mockllm/model",
                    epochs=2,
                    display="none",
                    log_dir=path,
                )
            dest = export(logs, root)
            self.assertEqual(len(list(dest.glob("*/Candidate X.json"))), 4)
            v = dict(
                reasoning="unit fixture",
                verification="",
                score=4,
                citation_audit=[],
                failure_taxonomy="none",
                **{"pass": True},
            )
            for f in dest.glob("*/Candidate *.json"):
                dump(f.parent / (f.stem[-1] + ".verdict.json"), v)
            import_all(root, "unit-test")
            for f in root.glob("*.eval"):
                log = read_eval_log(f)
                self.assertEqual(report(log)["pass_all_k"], 1)
                self.assertEqual(
                    log.samples[1].scores["blind_judge"].history[-1].provenance.author,
                    "unit-test",
                )


class Mining(unittest.TestCase):
    def test_price_and_material(self):
        from dejavu_eval.mine_cases import mine

        def thread(i, n):
            return dict(
                meta=dict(id=str(i), boardId="6", authorId="1", title="硬盘"),
                posts=[
                    dict(
                        uid="1",
                        floor=1,
                        page=1,
                        time=1788156000000,
                        content={
                            "b": [["p", [f"明盘 {n} 元"]], ["img", "a"], ["img", "b"]]
                        },
                    )
                ],
            )

        bins = mine([thread(1, 300), thread(2, 660)])
        self.assertEqual(bins["price"][0]["unverified_spread"], 360)
        self.assertEqual(len(bins["multi_image"]), 2)
