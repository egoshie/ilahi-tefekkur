import unittest

from score_assistant_images import GROUPS, LANGUAGES, score


class ReviewScoring(unittest.TestCase):
    def setUp(self):
        self.rows = [
            dict(category=c, language=lang, sample=str(n),
                 verdict="correct" if n <= 16 else "abstain")
            for c in GROUPS for lang in LANGUAGES for n in range(1, 21)
        ]

    def test_language_readability_breakdown(self):
        from score_assistant_images import breakdown
        self.rows[1]["verdict"] = "incorrect"
        details = breakdown(self.rows)
        self.assertEqual(details[("page", "tr", "readable", "false_match")], 1)
        self.assertEqual(details[("book", "ar", "illegible", "safe_abstention")], 4)

    def test_no_partial_or_duplicate_measurement(self):
        with self.assertRaises(ValueError):
            score(self.rows[:-1])
        with self.assertRaises(ValueError):
            score(self.rows + self.rows[:1])

    def test_wrong_guess_and_unnecessary_abstention_are_both_misses(self):
        self.rows[0]["verdict"] = "abstain"
        self.rows[19]["verdict"] = "correct"
        totals, observed, lower = score(self.rows)
        self.assertEqual(totals["page"], 58)
        self.assertAlmostEqual(observed, 358 / 360)
        self.assertLess(lower, .99)
