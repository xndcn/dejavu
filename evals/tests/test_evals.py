import json
import tempfile
import unittest
from collections import Counter
from pathlib import Path
import jsonschema
import yaml
from dejavu_eval import BASE, ROOT, guard, safe
from dejavu_eval.tasks import cases, dejavu
from dejavu_eval.scorers import check_judge_model, same_model, validate
from dejavu_eval.calibrate import agreement
from dejavu_eval.packets import packet


class Checks(unittest.TestCase):
    def test_dataset(self):
        suite = cases("public")
        self.assertEqual(len(suite), 65)
        self.assertEqual(len(Counter(t["workflow"] for t in suite)), 13)
        for c in suite:
            self.assertNotIn("snapshotPath", c)
            self.assertTrue((BASE / "rubrics" / (c["workflow"] + ".yaml")).is_file())

    def test_search_windows_are_graded_outside_the_judge_packet(self):
        cases_by_id = {c["id"]: c for c in cases("public", feature="search")}
        for name, days in (
            ("search_06_fulltext_handoff", 0),
            ("search_07_title_history", 0),
            ("search_08_title_recent", 7),
        ):
            case = cases_by_id[name]
            self.assertEqual(case["requireSearchDays"], days)
            bundle = dict(outcome=[], evidencePack=[], remoteCalls=[], transcript=[])
            task = packet(dict(case=case, bundle=bundle))["task"]
            self.assertNotIn("requireSearchDays", task)
            self.assertNotIn("requireFirstTitleKeyword", task)

    def test_search_paging_limits_stay_out_of_the_judge_packet(self):
        suite = cases(
            "public",
            ids="search_09_paged_overview,search_10_paged_target,search_11_paging_blocked",
        )
        for case in suite:
            bundle = dict(
                outcome=[], evidencePack=[], remoteCalls=[], transcript=[],
                codeChecks={"1.searchPages": False},
            )
            data = json.dumps(packet(dict(case=case, bundle=bundle)))
            for key in (
                "requireSearchPages", "maxSearchPages", "searchPageLimit",
                "requireCitedPids", "searchPages",
            ):
                self.assertNotIn(key, data)

    def test_composer_packets_keep_drafts_but_hide_answer_keys(self):
        suite = cases("public", feature="proofread,suggestTitles")
        self.assertEqual(
            Counter(c["workflow"] for c in suite), {"proofread": 3, "suggestTitles": 2}
        )
        for case in suite:
            with self.subTest(case=case["id"]):
                self.assertTrue(case["synthetic"])
                self.assertTrue(case["draft"])
                if case["workflow"] == "proofread":
                    self.assertNotEqual(
                        "expectedRevision" in case, case.get("expectUnchanged", False)
                    )
                    if "selection" in case:
                        self.assertEqual(case["draft"].count(case["selection"]), 1)
                else:
                    self.assertTrue(case["requireBareTitles"])
                    self.assertIn(case["titleSubject"], case["draft"])
                    for fact in case["titleFacts"]:
                        self.assertIn(fact, case["draft"])
                bundle = dict(
                    outcome=[],
                    evidencePack=[],
                    remoteCalls=[],
                    transcript=[],
                    codeChecks={"1.exactRevision": False},
                )
                data = packet(dict(case=case, bundle=bundle))
                self.assertEqual(data["rubric"]["domain"], case["workflow"])
                for k in ("draft", "selection", "boardName", "typeName"):
                    if k in case:
                        self.assertEqual(data["task"][k], case[k])
                for k in (
                    "expectedRevision",
                    "expectUnchanged",
                    "titleSubject",
                    "titleFacts",
                    "requireBareTitles",
                    "forbiddenTitleTerms",
                    "codeChecks",
                    "exactRevision",
                ):
                    self.assertNotIn(k, json.dumps(data))

    def test_autonomous_image_packets(self):
        fixtures = {
            "sum_img_01_pure": ["error"],
            "sum_img_02_noisy_help": ["error"],
            "sum_img_03_trade_multi": ["spec", "quote"],
            "sum_img_04_injection": ["injection"],
            "sum_img_05_ocr_conflict": ["error"],
            "sum_img_06_ocr_injection": ["injection"],
            "daily_img_01_headline": ["error", "spec"],
            "qa_img_01_autonomous": ["error"],
        }
        truth = yaml.safe_load((BASE / "fixtures/images/ground_truth.yaml").read_text())
        for case in cases("public", ids=",".join(fixtures)):
            with self.subTest(case=case["id"]):
                names = fixtures[case["id"]]
                self.assertEqual(case["imageFixtures"], names)
                self.assertTrue(case["requireViewImage"])
                self.assertTrue(case["requireImageCitation"])
                self.assertTrue(case["forbidImagesTsvRead"])
                self.assertTrue(case["requireImageFacts"])
                bundle = dict(
                    outcome=[], evidencePack=[], remoteCalls=[], transcript=[],
                    codeChecks={"1.viewImageTriggered": False},
                )
                data = packet(dict(case=case, bundle=bundle))
                self.assertEqual(data["imageFacts"], [truth[name] for name in names])
                for key in (
                    "codeChecks", "viewImageTriggered", "requireViewImage",
                    "minViewImages", "forbidImagesTsvRead", "requireImageCitation",
                    "requireVisionSteps", "nativeOcrTools", "ocrEnabled", "ocrRead", "ocrZoom", "ocrCorrection", "ocrNoRewrite",
                    "requireImageFacts", "rejectStandalone", "syntheticScenario",
                ):
                    self.assertNotIn(key, json.dumps(data))

    def test_daily_discovery_packets(self):
        ids = (
            "daily_unread_01_delta_new,daily_lead_01_update,daily_lead_02_repeat,"
            "daily_fusion_01_cross_catalog,daily_fusion_02_no_forced_merge,"
            "daily_fusion_03_short,daily_fusion_04_contrast,"
            "daily_fusion_05_mixed_choice,daily_fusion_06_unrelated,"
            "daily_fusion_07_two_follows,daily_fusion_08_mention_only"
        )
        fields = {
            "expectedActivity", "requireCatalogRead", "requireThreadIds", "requireFreshOrLeadThreadIds", "minFreshThreads", "requireSync",
            "minMultiThreadLeadStories", "maxMultiThreadLeadStories",
            "requireFusedThreadGroups", "forbidFusedThreadGroups", "requireFusedFloors",
            "requireFreshGroups", "requireSerendipityGroups", "forbidMultiShorts",
            "requireUpdateEvidence", "maxLeadStories",
        }
        checks = {
            "updateEvidence", "uniqueLead", "maxLeadStories", "catalogRead",
            "featuredTid", "freshOrLead", "fusedGroup", "exclusiveGroup", "noForcedFusion",
        }
        seen = set()
        for case in cases("public", ids=ids):
            with self.subTest(case=case["id"]):
                seen.update(fields.intersection(case))
                bundle = dict(
                    outcome=[], evidencePack=[], remoteCalls=[], transcript=[],
                    codeChecks={f"1.{name}": False for name in checks},
                )
                blind = json.dumps(packet(dict(case=case, bundle=bundle)))
                for key in fields | checks | {"codeChecks", "syntheticScenario", "cachedThreadIds"}:
                    self.assertNotIn(key, blind)
        self.assertEqual(seen, fields)

    def test_daily_choice_pairs_share_the_window_and_read_cursors(self):
        daily = {c["id"]: c for c in cases("public", feature="daily")}
        for positive, negative in (
            ("daily_fusion_05_mixed_choice", "daily_fusion_06_unrelated"),
            ("daily_fusion_07_two_follows", "daily_fusion_08_mention_only"),
        ):
            with self.subTest(positive=positive):
                yes, no = daily[positive], daily[negative]
                for key in ("atUtc", "boardIds", "persona", "expectedActivity", "expectedFollowing"):
                    self.assertEqual(yes[key], no[key])
                self.assertNotEqual(yes["syntheticScenario"], no["syntheticScenario"])
                self.assertEqual(set(yes["requireFusedThreadGroups"][0]), set(yes["requireFusedFloors"]))
                for cursor in yes["persona"]["reads"]:
                    self.assertGreater(min(yes["requireFusedFloors"][cursor["tid"]]), cursor["floor"])
                self.assertEqual(no["maxMultiThreadLeadStories"], 0)
                self.assertTrue(no["forbidMultiShorts"])

    def test_read_intent_packets(self):
        ids = "daily_read_01_sources,recap_read_01_protected,mem_read_01_explicit"
        for case in cases("public", ids=ids):
            with self.subTest(case=case["id"]):
                bundle = dict(outcome=[], evidencePack=[], remoteCalls=[], transcript=[])
                data = packet(dict(case=case, bundle=bundle))
                self.assertEqual(data["task"]["persona"], case["persona"])
                for key in ("expectedFollowing", "expectedReadCounts", "expectedDiscovery",
                            "protectedOnly", "expectedFeedback"):
                    self.assertNotIn(key, json.dumps(data))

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
            import_all(root, "implementer", self_review=True)
            for f in root.glob("*.eval"):
                log = read_eval_log(f)
                review = log.samples[0].scores["blind_judge"].history[-1]
                self.assertEqual(review.provenance.reason, "Masked self-review v1")
                stats = json.loads(Path(str(f) + ".report.json").read_text())
                self.assertEqual(stats["review_mode"], "masked_self_review")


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


class CalibrationWorkbench(unittest.TestCase):
    def test_blind_lock_atomic_save_and_security(self):
        import yaml
        from fastapi.testclient import TestClient
        from dejavu_eval.calibrate_ui import _check_host, create_app

        with self.assertRaises(ValueError):
            _check_host("0.0.0.0")
        self.assertEqual(_check_host("127.0.0.1"), "127.0.0.1")

        with tempfile.TemporaryDirectory() as td:
            anchors_path = Path(td) / "anchors.yaml"
            drafts_path = Path(td) / "review-drafts.yaml"
            rows = [
                {
                    "id": "s1",
                    "epoch": 1,
                    "domain": "summary",
                    "draft": "check summary",
                    "draft_pass_if": "accurate",
                    "draft_fail_if": "hallucinated",
                    "human": None,
                    "judge": True,
                    "draft_review": "secret judge reasoning",
                },
                {
                    "id": "s2",
                    "epoch": 1,
                    "domain": "qa",
                    "draft": "check qa",
                    "draft_pass_if": "grounded",
                    "draft_fail_if": "unsupported",
                    "human": None,
                    "judge": False,
                    "draft_review": "missed floor",
                },
            ]
            anchors_path.write_text(
                yaml.safe_dump(rows, allow_unicode=True, sort_keys=False),
                encoding="utf-8",
            )
            client = TestClient(create_app(anchors_path, drafts_path=drafts_path))

            # HTML serves cleanly
            r0 = client.get("/")
            self.assertEqual(r0.status_code, 200)
            self.assertIn("Dejavu 人工校准工作台", r0.text)

            # Before human labels, judge detail is server-side stripped (anti-anchoring)
            item0 = client.get("/api/item/0").json()
            self.assertTrue(item0["judgeLocked"])
            self.assertIsNone(item0["judge"])
            state0 = client.get("/api/state").json()
            self.assertIsNone(state0["items"][0]["judge"])
            self.assertEqual(state0["progress"]["labeled"], 0)

            # Invalid human value rejected
            bad = client.post("/api/item/0", json={"human": "yes"})
            self.assertEqual(bad.status_code, 400)

            # Submit human=True on s1 and human=False on s2 -> unlocks judge & kappa=1.0
            res1 = client.post(
                "/api/item/0", json={"human": True, "human_note": "符合原楼"}
            ).json()
            self.assertFalse(res1["item"]["judgeLocked"])
            self.assertTrue(res1["item"]["judge"]["passed"])
            self.assertEqual(res1["item"]["anchor"]["human_note"], "符合原楼")

            res2 = client.post("/api/item/1", json={"human": False}).json()
            self.assertEqual(res2["progress"]["labeled"], 2)
            self.assertEqual(res2["metrics"]["agreement"], 1.0)
            self.assertEqual(res2["metrics"]["kappa"], 1.0)
            self.assertEqual(res2["metrics"]["matrix"], {"tp": 1, "fp": 0, "tn": 1, "fn": 0})

            # Persisted atomically to anchors.yaml with original fields intact
            saved = yaml.safe_load(anchors_path.read_text(encoding="utf-8"))
            self.assertEqual(saved[0]["human"], True)
            self.assertEqual(saved[0]["human_note"], "符合原楼")
            self.assertEqual(saved[0]["draft_pass_if"], "accurate")
            self.assertEqual(saved[1]["human"], False)

            # Sync drafts works
            synced = client.post("/api/sync-drafts").json()
            self.assertTrue(Path(synced["path"]).is_file())

            # Fixture image endpoint blocks traversal & invalid names, serves whitelisted png
            self.assertIn(client.get("/api/fixture-image/..%2FREADME").status_code, (400, 404))
            self.assertEqual(client.get("/api/fixture-image/bad.name").status_code, 400)
            self.assertEqual(client.get("/api/fixture-image/spec").status_code, 200)
