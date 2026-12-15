#!/usr/bin/env python3
"""Helps with people's translations: see TRANSLATING.md. Needs only Python 3.

    python3 scripts/l10n_people.py sheet fr [--only settings.] [--todo]
        Writes fr-translations.csv, a spreadsheet to go through: every
        string's key, its British English, what the panel shows now and
        whose words those are, and two columns for you, "ok" and "yours".
        --only keeps the keys starting with what you give (as many times as
        you like); --todo leaves out what people have already done.

    python3 scripts/l10n_people.py apply fr fr-translations.csv --by "Name (@you)"
        Puts what you filled in into assets/l10n/people/fr.arb: a row with
        "yours" filled in is your translation; a row with "ok" marked (with
        anything) is what the panel shows now, checked by you and right as
        it is. --by credits you in the pack. Then checks it.

    python3 scripts/l10n_people.py move fr [--base origin/main]
        For translations made in the AI's pack, assets/l10n/fr.arb: moves
        each one you changed there into people's pack, and puts the AI's
        pack back as it was.
"""

import argparse
import csv
import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l10n_check as check  # noqa: E402

COLUMNS = ["key", "british", "shown", "from", "ok", "yours", "notes"]


def people_path(root: Path, code: str) -> Path:
    return root / check.PEOPLE_DIR / f"{code}.arb"


def read_people(root: Path, code: str) -> dict:
    path = people_path(root, code)
    return check.read_json(path) if path.exists() else {"@@locale": code}


def write_people(root: Path, code: str, pack: dict) -> None:
    """As Weblate writes it too: the headers, then the strings in the order
    they were in, each with its note straight after it, and new ones at the
    end. Keeping the order keeps the changes small."""
    keys = [k for k in pack if not k.startswith("@")]
    out = {"@@locale": code}
    out.update({k: v for k, v in pack.items() if k.startswith("@@") and k != "@@locale"})
    for k in keys:
        out[k] = pack[k]
        if f"@{k}" in pack:
            out[f"@{k}"] = pack[f"@{k}"]
    out.update(
        {k: v for k, v in pack.items() if k.startswith("@") and not k.startswith("@@") and k[1:] not in pack}
    )
    path = people_path(root, code)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def sheet(root: Path, code: str, only: list, todo: bool, out: Path) -> int:
    source = check.strings(check.read_json(root / check.SOURCE))
    ai_path = root / check.AI_DIR / f"{code}.arb"
    ai = check.strings(check.read_json(ai_path)) if ai_path.exists() else {}
    people = read_people(root, code)
    theirs = check.strings(people)
    gone = check.outdated(people)
    rows = 0
    with out.open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(COLUMNS)
        for key, british in source.items():
            if only and not any(key.startswith(p) for p in only):
                continue
            notes = ""
            if key in theirs and key not in gone:
                shown, whose = theirs[key], "people"
            elif key in ai:
                shown, whose = ai[key], "AI"
            else:
                shown, whose = british, "British"
            if key in gone:
                was = people.get(f"@{key}", {}).get("x-outdated", "")
                notes = f'People\'s, from the British "{was}" before it changed: {people[key]}'
            if todo and whose == "people":
                continue
            w.writerow([key, british, shown, whose, "", "", notes])
            rows += 1
    print(f"{out}: {rows} strings. Fill in \"ok\" or \"yours\", then: "
          f"python3 scripts/l10n_people.py apply {code} {out}")
    return 0


def apply(root: Path, code: str, path: Path, by: str) -> int:
    source = check.strings(check.read_json(root / check.SOURCE))
    pack = read_people(root, code)
    taken, skipped = 0, []
    with path.open(newline="", encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            key = (row.get("key") or "").strip()
            yours = (row.get("yours") or "").strip()
            ok = (row.get("ok") or "").strip()
            if not key or not (yours or ok):
                continue
            if key not in source:
                skipped.append(f"{key}: the app no longer has it")
                continue
            if (row.get("british") or "") != source[key]:
                skipped.append(f"{key}: its British has changed since the sheet was made")
                continue
            text = yours or (row.get("shown") or "")
            if not text.strip():
                skipped.append(f"{key}: nothing to take")
                continue
            pack[key] = text
            pack.pop(f"@{key}", None)
            taken += 1
    if by:
        names = pack.get("@@x-translators")
        names = names if isinstance(names, list) else []
        if by not in names:
            pack["@@x-translators"] = names + [by]
    write_people(root, code, pack)
    print(f"{people_path(root, code).relative_to(root)}: {taken} strings taken.")
    for s in skipped:
        print(f"  skipped {s}")
    return check.main([code], root=root)


def move(root: Path, code: str, base: str) -> int:
    rel = f"{check.AI_DIR}/{code}.arb"
    fork = check.git(root, "merge-base", base, "HEAD").strip()
    try:
        before_raw = check.git(root, "show", f"{fork}:{rel}")
    except subprocess.CalledProcessError:
        before_raw = None
    before = check.strings(json.loads(before_raw)) if before_raw else {}
    path = root / rel
    if not path.exists():
        print(f"{rel} is not there: nothing to move.")
        return 0
    after = check.strings(check.read_json(path))
    moved = {k: v for k, v in after.items() if before.get(k) != v}
    if not moved:
        print(f"Nothing in {rel} differs from {base}. If your changes are on your "
              "fork's main already, compare with this repository's instead:\n"
              "  git remote add upstream https://github.com/vwillcox/HomeCanvas\n"
              "  git fetch upstream\n"
              f"  python3 scripts/l10n_people.py move {code} --base upstream/main")
        return 0
    pack = read_people(root, code)
    for k, v in moved.items():
        pack[k] = v
        pack.pop(f"@{k}", None)
    write_people(root, code, pack)
    if before_raw is None:
        print(f"Moved {len(moved)} strings to {check.PEOPLE_DIR}/{code}.arb. "
              f"{rel} is new: delete it, and the move is done.")
    else:
        path.write_text(before_raw, encoding="utf-8")
        print(f"Moved {len(moved)} strings to {check.PEOPLE_DIR}/{code}.arb, "
              f"and put {rel} back as it was.")
    return 0


def main(argv=None, root: Path = check.ROOT) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__.split("\n\n")[0], formatter_class=argparse.RawDescriptionHelpFormatter
    )
    sub = parser.add_subparsers(dest="command", required=True)
    s = sub.add_parser("sheet", help="a spreadsheet of a language to go through")
    s.add_argument("code")
    s.add_argument("--only", action="append", default=[], help="keys starting with this")
    s.add_argument("--todo", action="store_true", help="leave out what people have done")
    s.add_argument("-o", "--out", help="where to write it (default <code>-translations.csv)")
    a = sub.add_parser("apply", help="put a filled-in spreadsheet into people's pack")
    a.add_argument("code")
    a.add_argument("csv")
    a.add_argument("--by", default="", help='to be credited as, e.g. "Name (@you)"')
    m = sub.add_parser("move", help="move translations out of the AI's pack")
    m.add_argument("code")
    m.add_argument("--base", default="origin/main")
    args = parser.parse_args(argv)

    if args.code == check.SOURCE_LANGUAGE:
        print("British English is the source: it isn't translated.")
        return 1
    if args.command == "sheet":
        out = Path(args.out or f"{args.code}-translations.csv")
        return sheet(root, args.code, args.only, args.todo, out)
    if args.command == "apply":
        return apply(root, args.code, Path(args.csv), args.by.strip())
    return move(root, args.code, args.base)


if __name__ == "__main__":
    sys.exit(main())
