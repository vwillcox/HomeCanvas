"""Tests for the translation checks and helpers.

    python3 -m unittest scripts/test_l10n.py
"""

import csv
import io
import json
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l10n_check as check  # noqa: E402
import l10n_en_us as en_us  # noqa: E402
import l10n_people as people  # noqa: E402

SOURCE = {
    "@@locale": "en-GB",
    "a.hello": "Hello {name}",
    "a.shares": "{n, plural, one{# share} other{# shares}}",
    "a.link": 'Read <a href="https://example.com/guide">the guide</a> first.',
    "a.settings": "Settings",
    "a.close": "Close",
}

LANGUAGES = """
const kLanguages = [
  Language('en-GB', 'English (UK)', 'English (UK)'),
  Language('en-US', 'English (US)', 'English (US)', variant: true),
  Language('fr', 'Français', 'French'),
];
"""


def write(root: Path, rel: str, data) -> None:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    text = data if isinstance(data, str) else json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    path.write_text(text, encoding="utf-8")


def quiet(fn, *args, **kwargs):
    with redirect_stdout(io.StringIO()) as out:
        result = fn(*args, **kwargs)
    return result, out.getvalue()


class Repo(unittest.TestCase):
    """A made-up checkout: a source, an AI pack for French, kLanguages."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        write(self.root, check.SOURCE, SOURCE)
        write(self.root, check.LANGUAGES, LANGUAGES)
        write(
            self.root,
            "assets/l10n/fr.arb",
            {
                "@@locale": "fr",
                "@@x-ai-created": True,
                "a.hello": "Bonjour {name}",
                "a.shares": "{n, plural, one{# partage} other{# partages}}",
                "a.link": 'Lisez <a href="https://example.com/guide">le guide</a> d\'abord.',
                "a.settings": "Paramètres",
                "a.close": "Fermer",
            },
        )
        write(self.root, "assets/l10n/en-US.arb", {"@@locale": "en-US", "@@x-ai-created": True})

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, check=True, capture_output=True)

    def commit(self):
        self.git("add", "-A")
        self.git("-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-qm", "x")


class OneString(unittest.TestCase):
    def test_placeholders_kept_by_name(self):
        self.assertEqual(check.string_problems("Bonjour {name}", "Hello {name}"), [])
        self.assertIn("placeholders", check.string_problems("Bonjour {nom}", "Hello {name}")[0])

    def test_plural_kept_with_other(self):
        english = SOURCE["a.shares"]
        self.assertEqual(check.string_problems("{n, plural, one{# x} few{# y} other{# z}}", english), [])
        self.assertTrue(any("other" in p for p in check.string_problems("{n, plural, one{# x} few{# y}}", english)))
        self.assertTrue(any("kept" in p for p in check.string_problems("{n} partages", english)))

    def test_markup_exactly_the_british(self):
        english = SOURCE["a.link"]
        moved = 'D\'abord, <a href="https://example.com/guide">le guide</a>.'
        self.assertEqual(check.string_problems(moved, english), [])
        for bad in (
            'Lisez <a href="https://evil.example/">le guide</a>.',
            'Lisez <a href="https://example.com/guide" onclick="x()">le guide</a>.',
            'Lisez <a href="https://example.com/guide">le guide</a><script>x()</script>.',
            'Lisez le guide <img src=x onerror=alert(1)',
            "Lisez le guide.",
        ):
            self.assertTrue(any("markup" in p for p in check.string_problems(bad, english)), bad)
        self.assertTrue(any("markup" in p for p in check.string_problems("<b>Réglages</b>", "Settings")))

    def test_empty_and_braces(self):
        self.assertEqual(check.string_problems("  ", "Close"), ["empty"])
        self.assertIn("unbalanced braces", check.string_problems("Bonjour {name", "Hello {name}"))


class AmericanSpelling(unittest.TestCase):
    def test_words_change_and_placeholders_do_not(self):
        self.assertEqual(
            en_us.american("Sent {colour}. Another colour in {seconds} s."),
            "Sent {colour}. Another color in {seconds} s.",
        )
        self.assertEqual(en_us.american("Asking for {colours}."), "Asking for {colours}.")

    def test_inside_a_plural_or_select_only_the_cases_words_change(self):
        self.assertEqual(
            en_us.american("{colour, plural, one{# colour} other{# colours}}"),
            "{colour, plural, one{# color} other{# colors}}",
        )
        self.assertEqual(
            en_us.american("{kind, select, colour {a Colour} grey{{n} colours} other{Grey}}"),
            "{kind, select, colour {a Color} grey{{n} colors} other{Gray}}",
        )

    def test_what_cannot_be_parsed_is_left_as_written(self):
        self.assertEqual(en_us.american("Colour {colour"), "Color {colour")


class Packs(Repo):
    def test_the_packs_as_they_are_pass(self):
        result, out = quiet(check.main, [], root=self.root)
        self.assertEqual(result, 0, out)
        self.assertIn("fr: 5 strings — 0 people's, 5 the AI's, 0 still British", out)

    def test_a_peoples_pack_is_held_to_its_rules(self):
        write(
            self.root,
            "assets/l10n/people/fr.arb",
            {
                "@@locale": "fr",
                "@@x-translators": ["Camille (@camille)"],
                "@@x-ai-created": True,
                "a.settings": "Réglages",
                "a.gone": "Parti",
                "a.hello": "",
                "@a.close": {"x-outdated": "Close"},
                "@a.settings": {"x-reviewer": "me"},
            },
        )
        problems = check.check_pack(
            self.root / "assets/l10n/people/fr.arb",
            check.strings(SOURCE),
            check.language_codes(self.root),
            people=True,
        )
        text = "\n".join(problems)
        self.assertIn("@@x-ai-created", text)
        self.assertIn("a.gone: the app no longer has this string", text)
        self.assertIn("@a.close", text)
        self.assertIn("@a.settings", text)
        self.assertEqual(len(problems), 4, text)

    def test_blank_is_untranslated_in_peoples_pack_but_wrong_in_the_ais(self):
        write(self.root, "assets/l10n/people/fr.arb", {"@@locale": "fr", "a.close": "", "a.settings": "Réglages"})
        result, out = quiet(check.main, ["fr"], root=self.root)
        self.assertEqual(result, 0, out)
        self.assertIn("1 people's, 4 the AI's", out)
        ai = check.read_json(self.root / "assets/l10n/fr.arb")
        write(self.root, "assets/l10n/fr.arb", {**ai, "a.close": ""})
        result, out = quiet(check.main, ["fr"], root=self.root)
        self.assertEqual(result, 1)
        self.assertIn("assets/l10n/fr.arb: a.close: empty", out)

    def test_a_language_must_be_listed(self):
        write(self.root, "assets/l10n/people/ja.arb", {"@@locale": "ja", "a.close": "閉じる"})
        result, out = quiet(check.main, ["ja"], root=self.root)
        self.assertEqual(result, 1)
        self.assertIn("not in kLanguages", out)

    def test_status_counts_whose_words_are_shown(self):
        ai = check.read_json(self.root / "assets/l10n/fr.arb")
        theirs = {"a.settings": "Réglages", "a.close": "Fermer", "@a.close": {"x-outdated": "Shut"}}
        s = check.status(check.strings(SOURCE), ai, theirs, variant=False)
        self.assertEqual((s["people"], s["ai"], s["british"], s["outdated"]), (1, 4, 0, 1))
        s = check.status(check.strings(SOURCE), {}, {"a.close": "Fermer"}, variant=False)
        self.assertEqual((s["people"], s["ai"], s["british"]), (1, 0, 4))
        s = check.status(check.strings(SOURCE), {"a.close": "Close"}, {}, variant=True)
        self.assertEqual(s["british"], 0)

    def test_a_mark_counts_while_the_words_are_the_ones_it_recorded(self):
        mark = {"x-outdated": "Shut", "x-outdated-translation": "Fermer"}
        self.assertEqual(check.outdated({"a.close": "Fermer", "@a.close": mark}), {"a.close"})
        # Changed, as in Weblate, which keeps the mark: up to date.
        self.assertEqual(check.outdated({"a.close": "Fermer la fenêtre", "@a.close": mark}), set())
        # Blank: nothing to be out of date.
        self.assertEqual(check.outdated({"a.close": "", "@a.close": mark}), set())
        # One made by hand, with no translation recorded, counts until it goes.
        self.assertEqual(check.outdated({"a.close": "Fermé", "@a.close": {"x-outdated": "Shut"}}), {"a.close"})


class Sheet(Repo):
    def test_a_sheet_filled_in_becomes_peoples_pack(self):
        out = self.root / "fr.csv"
        quiet(people.sheet, self.root, "fr", ["a.s", "a.c"], False, out)
        with out.open(encoding="utf-8-sig", newline="") as f:
            rows = list(csv.DictReader(f))
        self.assertEqual([r["key"] for r in rows], ["a.shares", "a.settings", "a.close"])
        self.assertEqual(rows[1]["from"], "AI")
        rows[1]["yours"] = "Réglages"
        rows[2]["ok"] = "x"
        with out.open("w", encoding="utf-8-sig", newline="") as f:
            w = csv.DictWriter(f, fieldnames=people.COLUMNS)
            w.writeheader()
            w.writerows(rows)

        result, _ = quiet(people.apply, self.root, "fr", out, "Camille (@camille)")
        self.assertEqual(result, 0)
        pack = check.read_json(self.root / "assets/l10n/people/fr.arb")
        self.assertEqual(
            pack,
            {
                "@@locale": "fr",
                "@@x-translators": ["Camille (@camille)"],
                "a.close": "Fermer",
                "a.settings": "Réglages",
            },
        )
        # Done by people now: a to-do sheet leaves them out.
        quiet(people.sheet, self.root, "fr", [], True, out)
        with out.open(encoding="utf-8-sig", newline="") as f:
            keys = [r["key"] for r in csv.DictReader(f)]
        self.assertNotIn("a.close", keys)
        self.assertIn("a.hello", keys)

    def test_a_sheet_made_before_the_british_changed_is_not_taken(self):
        out = self.root / "fr.csv"
        quiet(people.sheet, self.root, "fr", ["a.close"], False, out)
        write(self.root, check.SOURCE, {**SOURCE, "a.close": "Close the window"})
        with out.open(encoding="utf-8-sig", newline="") as f:
            rows = list(csv.DictReader(f))
        rows[0]["ok"] = "yes"
        with out.open("w", encoding="utf-8-sig", newline="") as f:
            w = csv.DictWriter(f, fieldnames=people.COLUMNS)
            w.writeheader()
            w.writerows(rows)
        _, said = quiet(people.apply, self.root, "fr", out, "")
        self.assertIn("British has changed", said)
        self.assertNotIn("a.close", check.read_json(self.root / "assets/l10n/people/fr.arb"))

    def test_bringing_an_outdated_one_up_to_date_takes_the_mark_away(self):
        write(
            self.root,
            "assets/l10n/people/fr.arb",
            {"@@locale": "fr", "a.close": "Fermer", "@a.close": {"x-outdated": "Shut"}},
        )
        out = self.root / "fr.csv"
        quiet(people.sheet, self.root, "fr", ["a.close"], True, out)
        with out.open(encoding="utf-8-sig", newline="") as f:
            rows = list(csv.DictReader(f))
        self.assertIn('"Shut"', rows[0]["notes"])
        rows[0]["yours"] = "Fermer la fenêtre"
        with out.open("w", encoding="utf-8-sig", newline="") as f:
            w = csv.DictWriter(f, fieldnames=people.COLUMNS)
            w.writeheader()
            w.writerows(rows)
        quiet(people.apply, self.root, "fr", out, "")
        pack = check.read_json(self.root / "assets/l10n/people/fr.arb")
        self.assertEqual(pack, {"@@locale": "fr", "a.close": "Fermer la fenêtre"})


class PullRequest(Repo):
    def setUp(self):
        super().setUp()
        self.git("init", "-q")
        self.commit()

    def test_changes_to_the_ais_pack_are_turned_away_and_moved(self):
        pack = check.read_json(self.root / "assets/l10n/fr.arb")
        pack["a.settings"] = "Réglages"
        write(self.root, "assets/l10n/fr.arb", pack)
        self.commit()
        (problems, _), _ = quiet(check.review, self.root, "HEAD~1", False)
        self.assertTrue(any("the AI's pack" in p for p in problems))
        # The maintainer's own may.
        (problems, _), _ = quiet(check.review, self.root, "HEAD~1", True)
        self.assertEqual(problems, [])

        quiet(people.move, self.root, "fr", "HEAD~1")
        self.assertEqual(check.read_json(self.root / "assets/l10n/fr.arb")["a.settings"], "Paramètres")
        self.assertEqual(
            check.read_json(self.root / "assets/l10n/people/fr.arb"),
            {"@@locale": "fr", "a.settings": "Réglages"},
        )

    def test_peoples_changes_are_listed_for_review(self):
        mark = {"x-outdated": "Shut", "x-outdated-translation": "Fermer"}
        write(
            self.root,
            "assets/l10n/people/fr.arb",
            {"@@locale": "fr", "a.close": "Fermer", "@a.close": mark, "a.hello": "Salut {name}"},
        )
        self.commit()
        # As Weblate sends it: a string changed with its mark left behind,
        # one cleared, one added.
        write(
            self.root,
            "assets/l10n/people/fr.arb",
            {
                "@@locale": "fr",
                "@@x-translators": ["Camille"],
                "a.close": "Fermer la fenêtre",
                "@a.close": mark,
                "a.hello": "",
                "a.settings": "Réglages",
            },
        )
        (problems, report), said = quiet(check.review, self.root, "HEAD", False)
        self.assertEqual(problems, [])
        self.assertIn("1 added, 1 changed, 1 removed; 1 no longer out of date; credits Camille", said)
        self.assertIn("| added | `a.settings` | Settings |  | Réglages |", report)
        self.assertIn("| removed | `a.hello` | Hello {name} | Salut {name} |  |", report)

    def test_a_mark_made_by_hand_must_go_when_the_words_change(self):
        write(
            self.root,
            "assets/l10n/people/fr.arb",
            {"@@locale": "fr", "a.close": "Fermer", "@a.close": {"x-outdated": "Shut"}},
        )
        self.commit()
        write(
            self.root,
            "assets/l10n/people/fr.arb",
            {"@@locale": "fr", "a.close": "Fermer la fenêtre", "@a.close": {"x-outdated": "Shut"}},
        )
        (problems, _), _ = quiet(check.review, self.root, "HEAD", False)
        self.assertEqual(len(problems), 1)
        self.assertIn('delete its "@a.close" entry', problems[0])

    def test_peoples_pack_keeps_its_order(self):
        write(
            self.root,
            "assets/l10n/people/fr.arb",
            '{\n  "@@locale": "fr",\n  "a.settings": "Réglages",\n  "a.close": "Fermer"\n}\n',
        )
        pack = people.read_people(self.root, "fr")
        pack["a.hello"] = "Bonjour {name}"
        pack["a.close"] = "Fermer la fenêtre"
        people.write_people(self.root, "fr", pack)
        self.assertEqual(
            list(check.read_json(self.root / "assets/l10n/people/fr.arb")),
            ["@@locale", "a.settings", "a.close", "a.hello"],
        )


if __name__ == "__main__":
    unittest.main()
