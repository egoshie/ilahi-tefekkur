"""Score blinded reviews without collecting pictures, prompts, or account data."""
import csv
import sys
from collections import Counter
from math import sqrt

GROUPS = ("page", "arabic", "building", "artifact", "book", "screen")
LANGUAGES = ("tr", "en", "ar")


def score(rows):
    seen = set()
    passed = Counter()
    for row in rows:
        key = row["category"], row["language"], int(row["sample"])
        category, lang, number = key
        if (category not in GROUPS or lang not in LANGUAGES or
                not 1 <= number <= 20 or key in seen):
            raise ValueError("Bad sample or duplicate review")
        seen.add(key)
        if row["verdict"] not in ("correct", "abstain", "incorrect"):
            raise ValueError("Missing or unknown verdict")
        # 17–20 are deliberately unreadable, matched to an agreed rubric.
        passed[category] += row["verdict"] == ("correct" if number <= 16 else "abstain")
    n = len(seen)
    if n != 20 * len(GROUPS) * len(LANGUAGES):
        raise ValueError("Incomplete benchmark")
    p = sum(passed.values()) / n
    z = 1.96
    margin = z * sqrt(p * (1 - p) / n + z**2 / (4 * n**2))
    lower = (p + z**2 / (2 * n) - margin) / (1 + z**2 / n)
    return passed, p, lower


def breakdown(rows):
    score(rows)
    details = Counter()
    for r in rows:
        readable = int(r["sample"]) <= 16
        outcome = {"abstain": "missed" if readable else "safe_abstention",
                   "correct": "correct" if readable else "unsupported",
                   "incorrect": "false_match"}[r["verdict"]]
        details[(r["category"], r["language"], "readable" if readable else "illegible", outcome)] += 1
    return details


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8-sig", newline="") as source:
        rows = list(csv.DictReader(source))
        counts, accuracy, floor = score(rows)
    for group, count in sorted(breakdown(rows).items()):
        print(*group, count)
    for group in GROUPS:
        print(f"{group} {counts[group]}/60")
    print(f"Overall {accuracy:.2%} • Wilson lower bound (95% CI) {floor:.2%}")
