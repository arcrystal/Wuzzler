import sys
import unittest
from datetime import date, timedelta
from pathlib import Path


SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))

from validate_puzzles import DATE_FORMAT, require_future_coverage  # noqa: E402


class FutureCoverageTests(unittest.TestCase):
    def setUp(self):
        self.today = date(2027, 1, 1)

    def test_prelaunch_requires_all_31_days_from_january_first(self):
        keys = self.complete_keys(30)
        errors = []
        require_future_coverage({"Diagone": keys}, 30, errors, today=date(2026, 12, 30))
        self.assertEqual(errors, [])
        keys.remove("01/31/2027")
        require_future_coverage({"Diagone": keys}, 30, errors, today=date(2026, 12, 31))
        self.assertEqual(errors, ["Diagone: missing required puzzle date 01/31/2027"])

    def test_after_launch_window_advances_every_day(self):
        errors = []
        require_future_coverage({"Diagone": self.complete_keys(30)}, 30, errors, today=date(2027, 1, 2))
        self.assertEqual(errors, ["Diagone: missing required puzzle date 02/01/2027"])

    def complete_keys(self, days):
        return {
            (self.today + timedelta(days=offset)).strftime(DATE_FORMAT)
            for offset in range(days + 1)
        }

    def test_accepts_today_through_minimum_future_day_inclusively(self):
        errors = []
        require_future_coverage(
            {"Diagone": self.complete_keys(30)},
            30,
            errors,
            today=self.today,
        )
        self.assertEqual(errors, [])

    def test_reports_each_game_missing_a_date(self):
        keys = self.complete_keys(30)
        missing = (self.today + timedelta(days=14)).strftime(DATE_FORMAT)
        keys.remove(missing)
        errors = []
        require_future_coverage(
            {"Diagone": keys, "TumblePuns": self.complete_keys(30)},
            30,
            errors,
            today=self.today,
        )
        self.assertEqual(errors, [f"Diagone: missing required puzzle date {missing}"])

    def test_rejects_negative_horizon(self):
        errors = []
        require_future_coverage({}, -1, errors, today=self.today)
        self.assertEqual(errors, ["--minimum-future-days must be zero or greater"])


class SharedFixtureTests(unittest.TestCase):
    def test_same_cases_as_ios(self):
        import json
        import tempfile
        from validate_puzzles import ROOT, validate_rhymeagrams, validate_tumblepuns

        cases = json.loads((ROOT / "WuzzlerTests/ContentFixtures.json").read_text())
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "content.json"
            for case in cases:
                with self.subTest(case=case["name"]):
                    puzzle = {
                        "words": [
                            {"solution": "STONE", "shadedIndices": [2, 4]},
                            {"solution": "LEMON", "shadedIndices": [2]},
                            {"solution": "PINCH", "shadedIndices": [2]},
                            {"solution": "SNAIL", "shadedIndices": [1, 2]},
                        ],
                        "answer": case.get("answer", "TENNIS"),
                    }
                    if "definition" in case:
                        puzzle["definition"] = case["definition"]
                    if "length" in case:
                        puzzle["definition"] = "A" * case["length"]
                    path.write_text(json.dumps({case.get("date", "01/01/2027"): case.get("rhyme", puzzle)}))
                    errors = []
                    validate = validate_rhymeagrams if "rhyme" in case else validate_tumblepuns
                    validate(path, errors)
                    self.assertEqual(not errors, case["valid"], errors)


if __name__ == "__main__":
    unittest.main()
