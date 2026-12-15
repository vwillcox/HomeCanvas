#!/usr/bin/env python3
"""Checks the language packs against the British source, l10n/en-GB.arb.

    python3 scripts/l10n_check.py                    every pack
    python3 scripts/l10n_check.py fr de              just these languages
    python3 scripts/l10n_check.py --base origin/main a pull request: also says
                                                     what it changes, for
                                                     whoever reviews it

Each language has up to two packs, both ARB (JSON):

    assets/l10n/<code>.arb          the AI's translation, written only by the
                                    maintainer's tooling
    assets/l10n/people/<code>.arb   people's: what a person has translated or
                                    checked, which wins over the AI's

For every string in either: a key the app has, every {placeholder} kept
by name, plural and select forms kept with their `other` case, braces
balanced, and exactly the markup the British string has (a few of the
editor's strings are put into its page as HTML). A blank string in
people's pack is one nobody has translated (Weblate writes "" for one
someone has cleared). Says how much of each language is people's, the AI's
and still British, and exits non-zero if anything is wrong. Needs only
Python 3: see TRANSLATING.md.
"""

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = "l10n/en-GB.arb"
AI_DIR = "assets/l10n"
PEOPLE_DIR = "assets/l10n/people"
LANGUAGES = "lib/l10n/l10n.dart"
SOURCE_LANGUAGE = "en-GB"

# What a people's pack may say about itself, and about a string.
PEOPLE_HEADERS = {"@@locale", "@@x-translators"}
NOTE_FIELDS = {"x-outdated", "x-outdated-translation"}


# ---- One string ------------------------------------------------------------


def placeholders(s: str) -> set:
    """The names in {name} and {count, plural, …}."""
    return set(re.findall(r"\{\s*(\w+)\s*[,}]", s))


def balanced(s: str) -> bool:
    depth = 0
    for c in s:
        depth += (c == "{") - (c == "}")
        if depth < 0:
            return False
    return depth == 0


def forms(s: str) -> dict:
    """{name: (kind, {case, …})} for each plural or select in [s]."""
    out = {}
    for m in re.finditer(r"\{\s*(\w+)\s*,\s*(plural|select|selectordinal)\s*,", s):
        depth, i, cases, label = 1, m.end(), set(), ""
        while i < len(s) and depth:
            c = s[i]
            if c == "{":
                if depth == 1:
                    cases.add(label.strip())
                    label = ""
                depth += 1
            elif c == "}":
                depth -= 1
            elif depth == 1:
                label += c
            i += 1
        out[m.group(1)] = (m.group(2), cases)
    return out


def markup(s: str) -> list:
    """Every tag in [s], spaces evened out, in order of appearance."""
    return [re.sub(r"\s+", " ", t) for t in re.findall(r"</?[A-Za-z!][^<>]*>?", s)]


def string_problems(text, english: str) -> list:
    """What is wrong with [text] as a translation of [english]."""
    if not isinstance(text, str):
        return ["should be text, in quotes"]
    if not text.strip():
        return ["empty"]
    problems = []
    if not balanced(text):
        problems.append("unbalanced braces")
    if placeholders(text) != placeholders(english):
        problems.append(
            f"placeholders {sorted(placeholders(text))} should be "
            f"{sorted(placeholders(english))}"
        )
    theirs = forms(text)
    for name, (kind, _) in forms(english).items():
        if name not in theirs or theirs[name][0] != kind:
            problems.append(f"{{{name}, {kind}, …}} should be kept")
        elif "other" not in theirs[name][1]:
            problems.append(f"{{{name}, {kind}, …}} needs an other{{…}} case")
    # The same tags, links and attributes as the British, in any order a
    # sentence needs: never one more, never a different one.
    if sorted(markup(text)) != sorted(markup(english)) or text.count("<") != english.count("<"):
        problems.append(
            "markup should be exactly the British string's: "
            + (" ".join(markup(english)) or "none")
        )
    return problems


# ---- A pack ----------------------------------------------------------------


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def language_codes(root: Path = ROOT) -> dict:
    """{code: is a variant of British English} for each of kLanguages."""
    dart = (root / LANGUAGES).read_text(encoding="utf-8")
    block = dart[dart.index("const kLanguages") :]
    block = block[: block.index("];")]
    return {
        m.group(1): "variant: true" in m.group(0)
        for m in re.finditer(r"^\s*Language\(\s*'([^']+)'.*$", block, re.M)
    }


def blank(text) -> bool:
    return isinstance(text, str) and not text.strip()


def strings(pack: dict) -> dict:
    """The translated strings: every key not starting with "@", leaving out
    blank ones, which nobody has translated."""
    return {k: v for k, v in pack.items() if not k.startswith("@") and not blank(v)}


def is_outdated(note, text) -> bool:
    """Whether [note], a string's "@key" entry, still marks [text] out of
    date: while [text] is the translation it recorded, or it recorded none.
    The same rule as PeoplePack.isOutdated in lib/l10n/l10n.dart."""
    if not isinstance(note, dict) or "x-outdated" not in note:
        return False
    then = note.get("x-outdated-translation")
    return not isinstance(then, str) or then == text


def outdated(pack: dict) -> set:
    """The keys of people's translations still marked out of date."""
    return {k for k, v in strings(pack).items() if is_outdated(pack.get(f"@{k}"), v)}


def check_pack(path: Path, source: dict, languages: dict, people: bool) -> list:
    """What is wrong with the pack at [path]."""
    try:
        pack = read_json(path)
    except Exception as e:
        return [f"not valid JSON: {e}"]
    if not isinstance(pack, dict):
        return ["should be a JSON object: { \"key\": \"translation\", … }"]
    problems = []
    code = path.stem
    if pack.get("@@locale") != code:
        problems.append(f'"@@locale" should be "{code}"')
    if code == SOURCE_LANGUAGE:
        problems.append("British English is the source: it has no pack")
    elif code not in languages:
        problems.append(f"{code} is not in kLanguages ({LANGUAGES}): add it there")
    if people:
        for k in pack:
            if k.startswith("@@") and k not in PEOPLE_HEADERS:
                problems.append(f'"{k}": not something people\'s pack says (only {sorted(PEOPLE_HEADERS)})')
        names = pack.get("@@x-translators", [])
        if not isinstance(names, list) or not all(isinstance(n, str) and n.strip() for n in names):
            problems.append('"@@x-translators" should be a list of names: ["Your name (@you)"]')
        for k, v in pack.items():
            if not k.startswith("@") or k.startswith("@@"):
                continue
            if k[1:] not in pack:
                problems.append(f'"{k}": a note for a string this pack doesn\'t have')
            elif not isinstance(v, dict) or not set(v) <= NOTE_FIELDS:
                problems.append(f'"{k}": only {sorted(NOTE_FIELDS)} goes here')
            elif not isinstance(v.get("x-outdated", ""), str):
                problems.append(f'"{k}": "x-outdated" should be the British it was translated from')
            elif not isinstance(v.get("x-outdated-translation", ""), str):
                problems.append(f'"{k}": "x-outdated-translation" should be the translation it marked')
    else:
        if "@@x-ai-created" not in pack:
            problems.append('missing "@@x-ai-created"')
        for k, v in pack.items():
            if k.startswith("@") and not k.startswith("@@"):
                problems.append(f'"{k}": the AI\'s pack has no notes')
            elif not k.startswith("@") and blank(v):
                problems.append(f"{k}: empty")
    for key, text in strings(pack).items():
        if key not in source:
            problems.append(
                f"{key}: the app no longer has this string: delete it"
                if people
                else f"{key}: not in the app"
            )
            continue
        problems += [f"{key}: {p}" for p in string_problems(text, source[key])]
    return problems


def status(source: dict, ai: dict, people: dict, variant: bool) -> dict:
    """How much of a language is people's, the AI's and still British."""
    gone = outdated(people)
    theirs = {k for k in strings(people) if k in source and k not in gone}
    ais = {k for k in strings(ai) if k in source and k not in theirs}
    return {
        "total": len(source),
        "people": len(theirs),
        "ai": len(ais),
        "british": 0 if variant else len(source) - len(theirs) - len(ais),
        "outdated": len(gone & set(source)),
        "untranslated": [] if variant else sorted(set(source) - theirs - ais),
    }


def describe(code: str, s: dict) -> str:
    line = (
        f"{code}: {s['total']:,} strings — {s['people']:,} people's, "
        f"{s['ai']:,} the AI's, {s['british']:,} still British"
    )
    if s["outdated"]:
        line += f"; {s['outdated']} of people's out of date (see TRANSLATING.md)"
    return line


# ---- A pull request --------------------------------------------------------


def git(root: Path, *args: str) -> str:
    return subprocess.run(
        ["git", *args], cwd=root, capture_output=True, text=True, check=True
    ).stdout


def at(root: Path, commit: str, rel: str):
    """The pack at [rel] as it was at [commit], or None."""
    try:
        return json.loads(git(root, "show", f"{commit}:{rel}"))
    except (subprocess.CalledProcessError, ValueError):
        return None


def changed_packs(root: Path, base: str) -> tuple:
    """The fork point from [base], and the packs changed since, committed or
    not."""
    fork = git(root, "merge-base", base, "HEAD").strip()
    names = set(git(root, "diff", "--name-only", fork, "--", AI_DIR).split())
    names |= set(git(root, "ls-files", "--others", "--exclude-standard", "--", AI_DIR).split())
    return fork, sorted(n for n in names if n.endswith(".arb"))


def review(root: Path, base: str, owner: bool) -> tuple:
    """(problems, a Markdown account of what changed) for a pull request."""
    fork, names = changed_packs(root, base)
    problems, report = [], []
    source = read_json(root / SOURCE)
    for rel in names:
        code = Path(rel).stem
        people = rel.startswith(PEOPLE_DIR + "/")
        before = at(root, fork, rel) or {}
        path = root / rel
        after = read_json(path) if path.exists() else {}
        if not people:
            if not owner:
                problems.append(
                    f"{rel}: this is the AI's pack, written only by the maintainer's "
                    f"tooling. Put your translations in {PEOPLE_DIR}/{code}.arb "
                    f"instead: `python3 scripts/l10n_people.py move {code}` moves "
                    "them there for you."
                )
            continue
        was, now = strings(before), strings(after)
        added = [k for k in now if k not in was]
        edited = [k for k in now if k in was and now[k] != was[k]]
        removed = [k for k in was if k not in now]
        # Out of date before, and not now: changed, or checked and the mark
        # deleted.
        current = sorted(outdated(before) - outdated(after) - set(removed))
        for k in edited:
            if k in outdated(after):
                # A mark that records no translation, as one made by hand
                # may not: it hides the new words until it goes.
                problems.append(
                    f'{rel}: {k}: changed, but still marked out of date. If it now '
                    f'translates the British as it is, delete its "@{k}" entry.'
                )
        named = sorted(set(after.get("@@x-translators") or []) - set(before.get("@@x-translators") or []))
        line = f"{rel}: {len(added)} added, {len(edited)} changed, {len(removed)} removed"
        if current:
            line += f"; {len(current)} no longer out of date"
        if named:
            line += f"; credits {', '.join(named)}"
        print(line)
        report.append(f"### {code}\n\n{line}\n")
        rows = [("added", k) for k in added] + [("changed", k) for k in edited] + [("removed", k) for k in removed]
        if rows:
            report.append("| | Key | British | Was | Now |\n|---|---|---|---|---|")
            for what, k in rows[:300]:
                report.append(
                    f"| {what} | `{k}` | {cell(source.get(k, '—'))} | "
                    f"{cell(was.get(k, ''))} | {cell(now.get(k, ''))} |"
                )
            if len(rows) > 300:
                report.append(f"\n…and {len(rows) - 300} more.")
            report.append("")
    return problems, "\n".join(report)


def cell(s) -> str:
    """[s] for a Markdown table cell, markup shown rather than made."""
    s = str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    return s.replace("|", "\\|").replace("\n", " ")


# ----------------------------------------------------------------------------


def main(argv=None, root: Path = ROOT) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("codes", nargs="*", help="languages to check: fr de …")
    parser.add_argument("--base", help="a pull request's base, to say what it changes")
    parser.add_argument(
        "--owner", action="store_true", help="the maintainer's change: may write the AI's packs"
    )
    args = parser.parse_args(argv)

    source = strings(read_json(root / SOURCE))
    languages = language_codes(root)
    codes = args.codes or sorted(
        {p.stem for d in (AI_DIR, PEOPLE_DIR) for p in (root / d).glob("*.arb")}
        | {c for c in languages if c != SOURCE_LANGUAGE}
    )
    bad = 0
    for code in codes:
        ai_path, people_path = root / AI_DIR / f"{code}.arb", root / PEOPLE_DIR / f"{code}.arb"
        problems = []
        if not ai_path.exists() and not people_path.exists():
            problems.append(f"no pack: neither {AI_DIR}/{code}.arb nor {PEOPLE_DIR}/{code}.arb")
        for path, is_people in ((ai_path, False), (people_path, True)):
            if path.exists():
                problems += [
                    f"{path.relative_to(root)}: {p}"
                    for p in check_pack(path, source, languages, is_people)
                ]
        try:
            ai = read_json(ai_path) if ai_path.exists() else {}
            people = read_json(people_path) if people_path.exists() else {}
            s = status(source, ai if isinstance(ai, dict) else {}, people if isinstance(people, dict) else {}, languages.get(code, False))
            print(describe(code, s))
            if 0 < len(s["untranslated"]) <= 20 and not people:
                for k in s["untranslated"]:
                    print(f"  untranslated: {k}")
        except ValueError:
            pass
        for p in problems:
            print(f"  PROBLEM {p}")
        bad += len(problems)

    if args.base:
        problems, report = review(root, args.base, args.owner)
        for p in problems:
            print(f"  PROBLEM {p}")
        bad += len(problems)
        summary = os.environ.get("GITHUB_STEP_SUMMARY")
        if summary and report:
            with open(summary, "a", encoding="utf-8") as f:
                f.write("## Translations in this pull request\n\n" + report + "\n")
    if bad:
        print(f"\n{bad} to put right: see above, and TRANSLATING.md.")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
