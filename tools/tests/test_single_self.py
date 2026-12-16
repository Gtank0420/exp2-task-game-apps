"""自己実験 E1 (exp2/single_self.py と、検証の自己実験の部分) のテスト。

自己実験の形の疑似データ (exp2-single-simulate --self) を一時フォルダに作り、検証を通ること、
始めのベストスコアがアプリ (Swift) と Python で同じ規則で決まること、わざと壊すと検出されることを確かめる。

    .venv/bin/python -m unittest discover -s tools/tests
"""

import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from exp2 import single_schema, single_self  # noqa: E402
from exp2.single_validate import validate_single_session  # noqa: E402

APP_ROOT = Path(__file__).resolve().parents[2]
SELF_SWIFT = APP_ROOT / "Packages/ExperimentCore/Sources/SingleCore/SelfExperiment.swift"


def errors(issues):
    return [i for i in issues if i.level == "ERROR"]


class ScoreRuleTest(unittest.TestCase):
    def test_rule(self):
        rule = {"points_per_correct": 10, "combo_step": 5, "combo_bonus": 50}
        self.assertEqual(single_self.score_answers([True] * 5, rule)["score"], 100)
        mixed = [True] * 4 + [False] + [True] * 5
        r = single_self.score_answers(mixed, rule)
        self.assertEqual((r["score"], r["combo"], r["n_bonus"]), (140, 5, 1))
        self.assertEqual(single_self.score_answers([False, False], rule)["score"], 0)

    def test_constants_match_swift(self):
        """ID の決まり、待ち時間、版、予定がアプリ側 (SelfExperiment.swift) と同じ"""
        src = SELF_SWIFT.read_text(encoding="utf-8")
        self.assertIn(f"selfSchemaVersion = {single_self.SELF_SCHEMA_VERSION}", src)
        lo, hi = single_self.SELF_POPUP_WAIT_MS
        self.assertIn(f"selfPopupWaitMs = {lo:_}...{hi:_}", src)
        for p in single_self.SELF_ID_PATTERNS:
            self.assertIn(f'"{p}"', src)
        schedule = dict(re.findall(r'"(SELF[A-Z]*[0-9]+)": \.([ps])', src))
        self.assertEqual({k: v.upper() for k, v in schedule.items()}, single_self.SCHEDULE)
        rule = re.search(r"standard = SelfScoreRule\(pointsPerCorrect: (\d+), comboStep: (\d+), comboBonus: (\d+)\)", src)
        self.assertEqual(tuple(map(int, rule.groups())), (10, 5, 50))


@unittest.skipUnless(shutil.which("swift"), "swift がないので疑似データを作れない")
class SelfSimulatedTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="exp2-self-pytest-"))
        subprocess.run(
            ["swift", "run", "--package-path", str(APP_ROOT / "Packages/ExperimentCore"), "exp2-single-simulate",
             "--out", str(cls.tmp / "orig"), "--short", "--self", "SPSS"],
            check=True, capture_output=True,
        )
        cls.root = cls.tmp / "orig" / single_schema.DATA_FOLDER

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def meta(self, folder):
        return json.loads((folder / "meta.json").read_text(encoding="utf-8"))

    def test_valid(self):
        for pid in ["DEV_SELF01", "DEV_SELF02", "DEV_SELF03", "DEV_SELF04"]:
            issues = validate_single_session(self.root / pid)
            self.assertEqual(errors(issues), [], pid)
            self.assertEqual(self.meta(self.root / pid)["schema_version"], single_self.SELF_SCHEMA_VERSION)

    def test_best_matches_app(self):
        """アプリが書いた始めのベストスコアが、Python で前の S の回から計算し直した値と同じ"""
        for pid in ["DEV_SELF02", "DEV_SELF03", "DEV_SELF04"]:
            s = self.meta(self.root / pid)["config_snapshot"]["self_experiment"]
            best, sources = single_self.expected_best(self.root / pid)
            self.assertEqual(sources, s["best_source_ids"], pid)
            self.assertEqual(best, s["best_at_start"], pid)
        self.assertEqual(self.meta(self.root / "DEV_SELF04")["config_snapshot"]["self_experiment"]["best_source_ids"],
                         ["DEV_SELF01", "DEV_SELF03"], "P の回 (DEV_SELF02) は入れない")
        self.assertGreater(single_self.session_scores(
            self.root / "DEV_SELF01", self.meta(self.root / "DEV_SELF01")["config_snapshot"]["self_experiment"])["focus"], 0)

    def test_detects_wrong_best(self):
        dest = Path(tempfile.mkdtemp(dir=self.tmp)) / single_schema.DATA_FOLDER
        shutil.copytree(self.root, dest)
        meta_path = dest / "DEV_SELF03" / "meta.json"
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        meta["config_snapshot"]["self_experiment"]["best_at_start"]["focus"] += 10
        meta_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
        msgs = [i.message for i in errors(validate_single_session(dest / "DEV_SELF03"))]
        self.assertTrue(any("始めのベストスコア" in m for m in msgs), msgs)

    def test_detects_missing_self_config_and_wrong_version(self):
        dest = Path(tempfile.mkdtemp(dir=self.tmp)) / "DEV_SELF01"
        shutil.copytree(self.root / "DEV_SELF01", dest)
        meta = json.loads((dest / "meta.json").read_text(encoding="utf-8"))
        del meta["config_snapshot"]["self_experiment"]
        (dest / "meta.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
        msgs = [i.message for i in errors(validate_single_session(dest))]
        self.assertTrue(any("self_experiment の設定がありません" in m for m in msgs), msgs)
        self.assertTrue(any("schema_version" in m for m in msgs), msgs)


if __name__ == "__main__":
    unittest.main()
