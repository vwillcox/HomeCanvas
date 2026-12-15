# Translating HomeCanvas

HomeCanvas is written in British English. Every other language it comes in
began as an AI's translation, and the panel says so beside the language's
name. A person who reads the language is what each one needs: to put right
what the AI got wrong, to confirm what it got right, or to add a language
it doesn't have yet.

Your translations sit alongside the AI's and win over them, one string at a
time. Once people have translated or checked a language's every string, the
AI's work has been replaced, and the panel stops calling it AI-created.

- **One thing wrong?** [Tell us in an issue](https://github.com/vwillcox/HomeCanvas/issues/new?template=translation.yml).
  No git needed.
- **Rather do it in your browser?** [Translate on Weblate](https://hosted.weblate.org/engage/homecanvas/),
  string by string, with the AI's translation to start from.
- **Going through a lot?** Use [the spreadsheet](#going-through-a-language-the-spreadsheet).
- **Comfortable with pull requests?** [Edit the pack by hand](#by-hand-in-a-pull-request).
- **A new language?** [Adding a language](#adding-a-language).

If you mean to take on a whole language, please
[say so first](https://github.com/vwillcox/HomeCanvas/issues/new?template=help-translate.yml),
so two people don't do the same work.

## Where the words are kept

| File | What it is | Yours to change? |
|---|---|---|
| `l10n/en-GB.arb` | Every string the app shows, by key, in British English: what everything is translated from. | No: it's written from the code. |
| `assets/l10n/<code>.arb` | The AI's translation into a language, such as `fr.arb`. | No: only the maintainer's tooling writes it. |
| `assets/l10n/people/<code>.arb` | People's translation: every string a person has translated or checked. | **Yes. This is the one.** |

All three are [ARB](https://github.com/google/app-resource-bundle) files,
which are JSON: a key, and the words for it. A string left empty, `""`,
counts as not translated.

The panel shows each string from people's pack if it's there, the AI's if
not, and British English if neither has it. Beside the language's name it
says:

| It says | Because |
|---|---|
| **AI-created** | Every string is the AI's; nobody has checked any yet. |
| **AI · 40% checked** | People have translated or checked 40% of it. The rest is the AI's. |
| **60% translated** | No AI's translation under it: people have done 60%, and the rest shows in British English. |
| *nothing* | People have translated or checked all of it. |

### Alongside the AI's, or instead of it

Correct or check as much or as little as you like; the rest stays the AI's.
When people's pack has every string, the AI's is no longer shown at all.
Strings the app gains later then arrive as the AI's translation until a
person checks them, and the label comes back until they do. If your
language's translators would rather new strings showed in British English
until a person has translated them, say so in a pull request, and the AI's
pack for that language goes.

## On Weblate

[HomeCanvas on Weblate](https://hosted.weblate.org/engage/homecanvas/) is a
web page for translating: sign in, pick your language, and go string by
string. Each one shows the British beside the box for yours, and the AI's
translation among the suggestions, to take as it is (that's a check) or to
correct.

What you save there goes into people's pack, the same file as everywhere
below. Weblate gathers the day's changes into a pull request, the same
checks run on it, and the maintainer reviews it before it's merged.

- The [rules](#the-rules-every-translation-keeps) hold there too. Weblate
  points out a placeholder or plural that doesn't match as you type.
- **Needs editing** can't be stored in the file, so a string you leave
  marked that way still reaches the panel as finished. If you're not sure
  of one, leave it empty and say why in a comment on the string.
- To take a translation away, empty it: it counts as not translated.
- A string [out of date](#when-the-british-changes) is brought up to date
  by changing its words. If they're still right as they are, say so in a
  comment on the string, and the maintainer takes the mark away.

## Going through a language: the spreadsheet

The easiest way to check a lot of strings is side by side, in a
spreadsheet. You need [Python 3](https://www.python.org/downloads/) and a
copy of this repository: a clone, or **Code → Download ZIP** above.

```
python3 scripts/l10n_people.py sheet fr --todo --only settings.
```

writes `fr-translations.csv`, which opens in LibreOffice, Excel, Numbers or
Google Sheets. `--todo` leaves out what people have already done, and
`--only settings.` keeps the strings whose key starts with `settings.`;
leave it out for everything, or give it more than once. Each row is one
string:

| Column | |
|---|---|
| `key` | The string's name. Leave it alone. |
| `british` | The British English. |
| `shown` | What the panel shows now. |
| `from` | Whose words those are: `AI`, `people` or `British`. |
| `ok` | **Yours:** put anything here (an `x` will do) if `shown` is right as it is. |
| `yours` | **Yours:** your translation, if `shown` is wrong. |
| `notes` | For a translation that is out of date, what it was. |

Fill in `ok` or `yours` for the rows you've read, and leave the rest empty.
Save it as CSV, then:

```
python3 scripts/l10n_people.py apply fr fr-translations.csv --by "Your name (@you)"
```

puts them into `assets/l10n/people/fr.arb`, names you as a translator, and
checks the pack. Send it in a pull request. If you'd rather not, attach the
filled-in spreadsheet to
[an issue](https://github.com/vwillcox/HomeCanvas/issues/new?template=help-translate.yml)
and it will be done for you.

## By hand, in a pull request

1. Find the string's key: search `l10n/en-GB.arb` for the British words, or
   the AI's pack for the words you saw.
2. Put it in your language's file in `assets/l10n/people/`, with your
   translation. To confirm the AI's translation is right, copy it across
   unchanged: that's how a check is recorded.

   ```json
   {
     "@@locale": "fr",
     "@@x-translators": ["Camille (@camille)"],
     "settings.language.title": "Langue",
     "settings.title": "Réglages"
   }
   ```

   `@@locale` is the language's code, the same as the file's name.
   `@@x-translators` is who to thank: add yourself, or leave yourself out.
3. Check it: `python3 scripts/l10n_check.py fr`. It says what, if anything,
   to put right.
4. Send a pull request. The same checks run on it, and its summary lists
   every string you changed beside the British, for whoever reviews it.

All of this works in GitHub's own editor too: open
`assets/l10n/people/` on GitHub and add or edit the file there, and GitHub
makes the fork and the pull request for you.

Changed the AI's pack, `assets/l10n/fr.arb`, by mistake? The checks will
say so.

```
python3 scripts/l10n_people.py move fr
```

moves each string you changed there into people's pack, and puts the AI's
back as it was.

## Adding a language

1. [Say so in an issue](https://github.com/vwillcox/HomeCanvas/issues/new?template=help-translate.yml)
   first.
2. Add it to `kLanguages` in `lib/l10n/l10n.dart`: its code
   ([BCP 47](https://www.rfc-editor.org/info/bcp47), such as `is`, or
   `pt-BR` for a country's own form), its name in its own words, and in
   English.

   ```dart
   Language('is', 'Íslenska', 'Icelandic'),
   ```

3. Create `assets/l10n/people/is.arb`, starting
   `{"@@locale": "is", "@@x-translators": []}`, and translate (Weblate
   finds it there, once it's merged). The panel shows it
   from the first string, with the rest in British English; there's no
   need to finish before sending it. The settings (`settings.`), the
   editor (`web.editor.`) and the clock and weather (`widget.clock.`,
   `widget.weather.`) are what everybody sees first.
4. Add it to the list in `.github/ISSUE_TEMPLATE/translation.yml` and to
   the languages the README names.

The app takes care of the rest: plural forms by the language's own rules,
dates and numbers written its way, and Flutter's own buttons and date
pickers if Flutter has the language. Nobody has tried a language written
right to left yet: open an issue before starting one. Voice commands stay
in English whatever the language.

## The rules every translation keeps

The checks hold every translation to the first four, and say where one
isn't kept.

- **Placeholders.** `{name}`, `{count}`, `{time}`: the panel puts something
  there. Keep each one, by the same name, and put it where your sentence
  needs it. Never translate what's inside the braces.
- **Plurals.** `{count, plural, one{# share} other{# shares}}` picks the
  words by the number, which `#` stands for. Translate the words inside each
  case, and use your language's own cases (`zero`, `one`, `two`, `few`,
  `many`, `other`) as the
  [CLDR's plural rules](https://www.unicode.org/cldr/charts/latest/supplemental/language_plural_rules.html)
  give them. Polish needs `few` and `many`; Welsh all six. `other` is always
  needed. `=0{…}` is for exactly nought.
- **Choices.** `{kind, select, bus{…} train{…} other{…}}`: keep the names
  before each `{`, and translate the words inside.
- **Markup.** A few of the editor's strings carry HTML: a link, a bold word.
  Keep exactly the same tags, and the links exactly as they are; move them
  around the words as your grammar needs. These strings go into the editor's
  page as they are, which is why nothing else gets through.
- **Short.** Tiles are small, and a panel is read from across the room. If
  yours is much longer than the British, look for a shorter way to say it.
- **Names stay names.** HomeCanvas, Immich, Home Assistant, Spotify, UniFi,
  Raspberry Pi and the like aren't translated.
- **The same voice.** Plain and friendly, like the British. Speak to the
  reader the way your language's phones and home apps do, and use its own
  quotation marks and punctuation.
- **A person decides.** A translation tool may help you, but a string in
  people's pack means a person has read it against the British and stands
  by it. That's what lets the panel stop saying "AI-created", so please
  don't send what you haven't read.

### Words already chosen

So that a word is the same everywhere, each language has its words for the
things HomeCanvas talks about most. Keep to them; if you think one is
wrong, say so in an issue, because changing a word means changing it
everywhere at once.

| | Settings | Widget | Screen | Dashboard | Add-ons |
|---|---|---|---|---|---|
| French | Réglages | widget | écran | tableau de bord | extensions |
| German | Einstellungen | Widget | Bildschirm | Dashboard | Add-ons |
| Spanish | Ajustes | widget | pantalla | panel | complementos |
| Italian | Impostazioni | widget | schermo | dashboard | estensioni |
| Dutch | Instellingen | widget | scherm | dashboard | add-ons |
| Portuguese | Definições | widget | ecrã | painel | extensões |
| Polish | Ustawienia | widżet | ekran | pulpit | dodatki |
| Swedish | Inställningar | widget | skärm | instrumentpanel | tillägg |
| Norwegian | Innstillinger | widget | skjerm | dashbord | tillegg |
| Danish | Indstillinger | widget | skærm | dashboard | tilføjelser |
| Welsh | Gosodiadau | teclyn | sgrin | dangosfwrdd | ychwanegion |
| Irish | Socruithe | giuirléid | scáileán | deais | breiseáin |

And the choices made for the rest:

- **French:** « guillemets », with a space before `:` `;` `?` `!` and `%`;
  straight apostrophes.
- **German:** „Anführungszeichen“, *du*, and *Kachel* for a tile.
- **Portuguese** is European Portuguese, with *mosaico* for a tile. Brazilian
  Portuguese would be a language of its own, `pt-BR`.
- **Danish:** *felt* for a tile.
- **Welsh:** the informal *ti*.
- **Irish:** *tíl* for a tile, *painéal* for the panel.

## When the British changes

When a British string is reworded, a translation people made from the old
wording is marked as out of date:

```json
"settings.title": "Réglages",
"@settings.title": {
  "x-outdated": "Settings",
  "x-outdated-translation": "Réglages"
}
```

`x-outdated` is the British it was translated from, and
`x-outdated-translation` the translation as it was then. While the
translation is still that, the panel shows the AI's translation of the new
wording instead. To bring it up to date, change the words: the mark then no
longer counts, and the maintainer's tooling takes it away later. If they're
still right as they are, delete the `@settings.title` entry. `l10n_check.py`
counts how many a language has, and a `--todo` spreadsheet lists them with
what they were.

## Credit, and what happens next

To be credited as one of a language's translators, add yourself to its
pack's `@@x-translators`: the list goes wherever the pack does. Weblate
can't change that list, but it names you in its commits and on its page;
to be in the pack's list as well, say so in an issue, or in a comment on
Weblate.

Once you send a pull request, the checks run by themselves and say what, if
anything, to put right. The maintainer then reads it, with someone who
reads the language where there is one. Once it is merged it reaches panels
with the next update. Your pull request's first run may wait for the
maintainer to start it: GitHub holds them for anyone contributing for the
first time.

By sending a translation you say that you wrote it, or may share it, and
that you offer it under the MIT licence this repository carries. As
everywhere in HomeCanvas, the [Code of Conduct](CODE_OF_CONDUCT.md)
applies.

## For the maintainer

- When the code gains or changes strings,
  `L10N_WRITE=1 flutter test test/l10n_source_test.dart`, with the add-ons
  linked, writes `l10n/en-GB.arb` again. It also brings people's packs into
  step: translations of reworded strings marked out of date, marks that no
  longer count taken away, and strings the app no longer has deleted. It
  prints the keys whose British changed, for the AI's packs to translate
  again.
- With Weblate in use, merge its open pull request before a change like
  that, so the two don't change the same lines. How Weblate is set up, and
  looking after it: [docs/weblate.md](docs/weblate.md).
- The AI's translations go only into `assets/l10n/<code>.arb`, for keys
  that are new or reworded. People's packs are written by people; a pull
  request from anyone else that changes an AI's pack is turned away by the
  checks, and `--owner` (the repository owner's own pull requests) lets it
  through.
- `python3 -m unittest scripts/test_l10n.py` tests the checks themselves.
