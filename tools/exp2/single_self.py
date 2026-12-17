"""自己実験 E1 (研究計画 ../plan/research_plan_2026-12.md 5章) の記録の読み方と確かめ。

アプリ側は Packages/ExperimentCore/Sources/SingleCore/SelfExperiment.swift。1台版の記録の形 (列) は同じで、
meta.json の config_snapshot.self_experiment に条件 (P / S)、得点の規則、その回の始めのベストスコアが入る
(schema_version 3)。得点は items.csv の回答の並びだけから決まるので、ここで同じ手順で計算し直せる。

得点の規則 (single_decisions S63): 正解1問で points_per_correct、連続正答が combo_step の倍数に達するたびに
combo_bonus を足す。誤答は連続を 0 に戻すだけ。未回答 (ポップアップ、区間の終わり) の行は数えない。
"""

from __future__ import annotations

import json
import re
from pathlib import Path

import pandas as pd

SELF_SCHEMA_VERSION = 3
SELF_ID_PATTERNS = (r"^SELF[0-9]+$", r"^SELFPILOT[0-9]+$")
SELF_POPUP_WAIT_MS = (45_000, 90_000)
CONDITIONS = ("P", "S")
# アプリの SingleConfig.selfSchedule と同じ (分析計画 3.2。種 20261215 で決めた順)
SCHEDULE = {
    "SELFPILOT01": "P", "SELFPILOT02": "S",
    "SELF01": "S", "SELF02": "P", "SELF03": "P", "SELF04": "S",
    "SELF05": "S", "SELF06": "P", "SELF07": "S", "SELF08": "P",
}


def is_self_id(pid: str) -> bool:
    """自己実験の ID か (開発用の DEV_ は外して見る)"""
    pid = pid.removeprefix("DEV_")
    return any(re.search(p, pid) for p in SELF_ID_PATTERNS)


def score_answers(correct: list[bool], rule: dict) -> dict:
    """回答の並び (正解かどうか) から、得点と連続正答の数を計算する。アプリの SelfScoreState.replay と同じ手順"""
    score = combo = 0
    n_bonus = 0
    for c in correct:
        if c:
            combo += 1
            score += rule["points_per_correct"]
            if rule["combo_step"] > 0 and combo % rule["combo_step"] == 0:
                score += rule["combo_bonus"]
                n_bonus += 1
        else:
            combo = 0
    return {"score": score, "combo": combo, "n_answered": len(correct), "n_bonus": n_bonus}


def answers_by_segment(items: pd.DataFrame) -> dict[str, list[bool]]:
    """items.csv の回答した行を、区間ごとに item_index の順で、正解かどうかの列にする"""
    out: dict[str, list[bool]] = {}
    if items.empty:
        return out
    answered = items[items["is_correct"].astype(str).isin(["0", "1", "0.0", "1.0", "True", "False"])]
    for segment, g in answered.groupby("segment"):
        g = g.sort_values("item_index", key=lambda s: s.astype(int))
        out[str(segment)] = [str(v) in ("1", "1.0", "True") for v in g["is_correct"]]
    return out


def session_scores(folder: Path, self_config: dict) -> dict[str, int]:
    """1回分の、得点を出す区間ごとの最終得点"""
    items = pd.read_csv(folder / "items.csv", dtype=str, keep_default_na=False)
    answers = answers_by_segment(items)
    return {seg: score_answers(answers.get(seg, []), self_config["score"])["score"]
            for seg in self_config["scored_segments"]}


def _read_meta(folder: Path) -> dict | None:
    try:
        return json.loads((folder / "meta.json").read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None


def expected_best(folder: Path) -> tuple[dict[str, int], list[str]] | None:
    """同じ親フォルダにある、この回より前に作った S の回 (同じモード) から、この回の始めのベストスコアを求め直す。
    アプリの SingleSessionStore.selfBestScores と同じ規則。この回の meta.json が読めなければ None"""
    meta = _read_meta(folder)
    if meta is None:
        return None
    created = meta["created_at"]["unix_ms"]
    best = {"focus": 0, "free": 0}
    sources: list[str] = []
    for other in sorted(folder.parent.iterdir()):
        if other == folder or not (other / "meta.json").exists():
            continue
        m = _read_meta(other)
        s = (m or {}).get("config_snapshot", {}).get("self_experiment")
        if not s or s.get("condition") != "S" or m.get("mode") != meta.get("mode"):
            continue
        if m["created_at"]["unix_ms"] >= created:
            continue
        for seg, score in session_scores(other, s).items():
            best[seg] = max(best.get(seg, 0), score)
        sources.append(m["participant_id"])
    return best, sorted(sources)
