#!/usr/bin/env python3
"""Tests with sample data only. They never contact the site or Slack."""
import json, tempfile, unittest
from pathlib import Path

import app

# REPLACE_ME: a small, made-up copy of the site's reply, and what parse() should return.
SAMPLE = b"REPLACE_ME"
EXPECTED = {"REPLACE_ME": "REPLACE_ME"}
EMPTY = b"REPLACE_ME"      # a valid reply with nothing in it
BROKEN = b"<html>Blocked</html>"


class AppTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.said = []
        app.PUBLIC = Path(folder.name) / "public"
        app.say = self.said.append
        self.reply(SAMPLE)

    def reply(self, raw):
        app.fetch = lambda *args, **kwargs: raw

    def page(self):
        return json.loads((app.PUBLIC / "results.json").read_text(encoding="utf-8"))

    def test_reads_sample(self):
        self.assertEqual(app.parse(SAMPLE), EXPECTED)

    def test_reads_empty_reply(self):
        self.assertEqual(app.parse(EMPTY), {})

    def test_rejects_broken_reply(self):
        with self.assertRaises(ValueError):
            app.parse(BROKEN)

    def test_posts_only_when_something_changes(self):
        app.run()
        app.run()
        self.assertEqual(len(self.said), 1)
        self.reply(EMPTY)
        app.run()
        self.assertEqual(len(self.said), 2)

    def test_failure_keeps_last_good_results(self):
        app.run()
        good = self.page()
        self.reply(BROKEN)
        with self.assertRaises(SystemExit):
            app.run()
        self.assertTrue(self.page()["status"].startswith("failed"))
        self.assertEqual(self.page()["results"], good["results"])
        self.assertEqual(self.page()["last_success"], good["last_success"])


if __name__ == "__main__":
    unittest.main()
