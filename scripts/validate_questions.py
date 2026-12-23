#!/usr/bin/env python3
"""Validate the GORENIE EXAM question bank without inventing missing questions."""
import argparse
import json
import re
from collections import Counter
from difflib import SequenceMatcher
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = {"single": 450, "multi": 250, "term": 200, "matching": 100}
TOPICS = {
    "Горение газов", "Горение жидкостей", "Горение твёрдых материалов",
    "Взрывы техногенных веществ", "Разновидности взрывов", "Основные параметры взрыва",
}

def norm(value: str) -> str:
    value = value.lower().replace("ё", "е")
    return re.sub(r"[^\w]+", " ", value, flags=re.UNICODE).strip()

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--require-1000", action="store_true", help="Fail unless the exact target distribution is reached")
    args = parser.parse_args()
    questions = json.loads((ROOT / "data/questions.json").read_text(encoding="utf-8"))
    errors, warnings = [], []
    ids, wording = set(), {}
    counts = Counter(q.get("type") for q in questions)
    for i, q in enumerate(questions, 1):
        qid = q.get("id")
        if not qid or qid in ids:
            errors.append(f"#{i}: missing or duplicate id {qid!r}")
        ids.add(qid)
        for field in ("topic", "q", "explanation", "source"):
            if not isinstance(q.get(field), str) or not q[field].strip():
                errors.append(f"{qid}: empty or invalid {field}")
        if q.get("topic") not in TOPICS:
            errors.append(f"{qid}: unknown topic {q.get('topic')!r}")
        typ = q.get("type")
        if typ in ("single", "multi"):
            options, correct = q.get("options"), q.get("correct")
            if not isinstance(options, list) or len(options) != 4 or len(set(options)) != 4:
                errors.append(f"{qid}: {typ} must have exactly four unique options")
            if not isinstance(correct, list) or not correct or len(set(correct)) != len(correct):
                errors.append(f"{qid}: invalid correct answer indexes")
            elif any(not isinstance(x, int) or x < 0 or x >= len(options or []) for x in correct):
                errors.append(f"{qid}: correct answer index out of range")
            elif typ == "single" and len(correct) != 1:
                errors.append(f"{qid}: single question must have exactly one correct answer")
            elif typ == "multi" and len(correct) < 2:
                errors.append(f"{qid}: multi question must have at least two correct answers")
        elif typ == "term":
            accepted = q.get("accepted")
            if not isinstance(accepted, list) or not accepted or any(not isinstance(x, str) or not x.strip() for x in accepted):
                errors.append(f"{qid}: term question needs accepted answers")
        elif typ == "matching":
            pairs = q.get("pairs")
            if not isinstance(pairs, list) or len(pairs) < 2:
                errors.append(f"{qid}: matching needs at least two pairs")
            elif any(not p.get("left") or not p.get("right") for p in pairs):
                errors.append(f"{qid}: matching pair is incomplete")
            elif len({p['right'] for p in pairs}) != len(pairs):
                errors.append(f"{qid}: matching right-hand values must be unique")
        else:
            errors.append(f"{qid}: unsupported question type {typ!r}")
        key = norm(q.get("q", ""))
        if key in wording:
            errors.append(f"duplicate question wording: {wording[key]} / {qid}")
        wording[key] = qid

    # Avoid an O(n²) all-pairs similarity scan for the 1000-item production bank.
    # Compare only candidates sharing a normalized 3-word prefix and similar length.
    buckets = {}
    for key, qid in wording.items():
        words = key.split()
        prefix = " ".join(words[:3])
        buckets.setdefault(prefix, []).append((key, qid))
    for candidates in buckets.values():
        if len(candidates) > 80:
            candidates = candidates[:80]
        for i, (a, aid) in enumerate(candidates):
            for b, bid in candidates[i + 1:]:
                if abs(len(a) - len(b)) <= max(8, int(len(a) * 0.08)) and len(a) > 24 and SequenceMatcher(None, a, b).ratio() >= 0.94:
                    warnings.append(f"near duplicate wording: {aid} / {bid}")

    print(f"Questions: {len(questions)}")
    print("Types: " + ", ".join(f"{k}={counts.get(k, 0)} / target {v}" for k, v in TARGET.items()))
    print(f"Unique IDs: {len(ids)}")
    print(f"Topics represented: {len({q.get('topic') for q in questions})}/6")
    if len(questions) != 1000 or any(counts.get(k, 0) != v for k, v in TARGET.items()):
        msg = "Target bank not complete; do not present this dataset as 1000 questions."
        (errors if args.require_1000 else warnings).append(msg)
    if warnings:
        print("WARNINGS:")
        for item in warnings:
            print("- " + item)
    if errors:
        print("ERRORS:")
        for item in errors:
            print("- " + item)
        return 1
    print("Structural validation: PASS")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
