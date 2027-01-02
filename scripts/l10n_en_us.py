#!/usr/bin/env python3
"""Writes assets/l10n/en-US.arb from the British source, l10n/en-GB.arb.

American spelling is mostly mechanical (colour -> color), so a word list does
that; where the wording itself differs (a bin day is a trash day), whole
strings are given by key below. Only strings that come out different are
written: the rest fall back to the British text, which is the same.

Run after regenerating the source pack:

    python3 scripts/l10n_en_us.py
"""

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# British -> American, whole words, matched case-insensitively and written
# back in the original's case.
SPELLING = {
    "colour": "color", "colours": "colors", "coloured": "colored",
    "favourite": "favorite", "favourites": "favorites", "favourited": "favorited",
    "centre": "center", "centres": "centers", "centred": "centered",
    "metre": "meter", "metres": "meters",
    "kilometre": "kilometer", "kilometres": "kilometers", "litre": "liter", "litres": "liters",
    "grey": "gray", "greyed": "grayed",
    "behaviour": "behavior", "neighbour": "neighbor", "neighbours": "neighbors",
    "honour": "honor", "flavour": "flavor", "humour": "humor",
    "licence": "license", "licences": "licenses",
    "defence": "defense", "offence": "offense",
    "programme": "program", "programmes": "programs",
    "catalogue": "catalog", "dialogue": "dialog",
    "travelled": "traveled", "travelling": "traveling",
    "cancelled": "canceled", "cancelling": "canceling",
    "labelled": "labeled", "labelling": "labeling",
    "modelled": "modeled", "signalled": "signaled", "dialled": "dialed",
    "tyre": "tire", "tyres": "tires", "aluminium": "aluminum",
    "jewellery": "jewelry", "pyjamas": "pajamas",
    "whilst": "while", "amongst": "among",
    "learnt": "learned", "spelt": "spelled",
    "mum": "mom", "maths": "math",
    "analyse": "analyze", "analysed": "analyzed",
    "recognise": "recognize", "recognises": "recognizes",
    "recognised": "recognized",
    "organise": "organize", "organised": "organized",
    "customise": "customize", "customised": "customized",
    "minimise": "minimize", "maximise": "maximize",
    "prioritise": "prioritize", "summarise": "summarize",
    "apologise": "apologize", "realise": "realize",
    "optimise": "optimize", "optimised": "optimized",
    "visualiser": "visualizer", "equaliser": "equalizer",
    "synchronise": "synchronize", "synchronised": "synchronized",
    "authorise": "authorize", "authorised": "authorized",
    "personalise": "personalize", "personalised": "personalized",
    "favour": "favor",
}

# Where the wording, not just the spelling, differs. By key.
PHRASES = {
    "widget.bins.name": "Trash day",
    "widget.bins.description":
        "Which trash and recycling go out next and when. From the evening "
        "before it says to put them out; tap it once they are out.",
    "widget.bins.option.bins.label": "Trash and recycling",
    "widget.bins.option.bins.addLabel": "Add a collection",
    "widget.bins.option.bins.help":
        "One row per collection. The date is any one pickup of it — from "
        "the city’s schedule — written as 2026-10-01.",
    "widget.bins.option.speakAt.help":
        "A time the evening before, like 7:00 PM or 19:00, to hear what goes "
        "out. Leave empty for no reminder.",
    "widget.countdowns.description":
        "Days until the things you are looking forward to — birthdays, "
        "vacations, trips. The soonest first.",
    "widget.countdowns.option.bankHolidays.label": "UK bank holidays",
}


def american(text: str) -> str:
    """[text] in American spelling. Only its words change: a placeholder's
    name, a plural's or select's head and its cases' names are the code's,
    and stay as written. The words inside each case are changed like the
    rest. The grammar is the app's own (`format` in lib/l10n/l10n.dart)."""
    out = []
    i = 0
    while i < len(text):
        open_ = text.find("{", i)
        if open_ < 0:
            out.append(_words(text[i:]))
            break
        out.append(_words(text[i:open_]))
        close = _matching(text, open_)
        if close < 0:  # as the app does: what it can't parse stays as written
            out.append(text[open_:])
            break
        out.append("{" + _argument(text[open_ + 1:close]) + "}")
        i = close + 1
    return "".join(out)


def _words(text: str) -> str:
    def swap(m: re.Match) -> str:
        word = m.group(0)
        us = SPELLING.get(word.lower())
        if us is None:
            return word
        if word.isupper():
            return us.upper()
        if word[0].isupper():
            return us[0].upper() + us[1:]
        return us

    return re.sub(r"[A-Za-z]+", swap, text)


def _matching(s: str, open_: int) -> int:
    """The index of the brace closing the one at [open_], or -1."""
    depth = 0
    for i in range(open_, len(s)):
        if s[i] == "{":
            depth += 1
        elif s[i] == "}":
            depth -= 1
            if depth == 0:
                return i
    return -1


def _argument(body: str) -> str:
    """The inside of `{…}`: `name`, or `name, plural|select, cases`."""
    parts = body.split(",", 2)
    if len(parts) < 3 or parts[1].strip() not in ("plural", "select", "selectordinal"):
        return body
    out = [parts[0], ",", parts[1], ","]
    cases = parts[2]
    i = 0
    while i < len(cases):
        open_ = cases.find("{", i)
        close = _matching(cases, open_) if open_ >= 0 else -1
        if close < 0:
            out.append(cases[i:])
            break
        out.append(cases[i:open_])  # the case's name: one, =0, bus…
        out.append("{" + american(cases[open_ + 1:close]) + "}")
        i = close + 1
    return "".join(out)


def main() -> None:
    source = json.loads((ROOT / "l10n/en-GB.arb").read_text())
    out = {
        "@@locale": "en-US",
        "@@x-ai-created": True,
        "@@x-translator":
            "Claude (AI), from the British source, with "
            "scripts/l10n_en_us.py — not yet checked by a person.",
    }
    for key, text in source.items():
        if key.startswith("@"):
            continue
        us = PHRASES.get(key) or american(text)
        if us != text:
            out[key] = us
    path = ROOT / "assets/l10n/en-US.arb"
    path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n")
    print(f"{path.relative_to(ROOT)}: {len(out) - 3} strings differ")


if __name__ == "__main__":
    main()
