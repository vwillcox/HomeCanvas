# Contributing to HomeCanvas

Thank you for wanting to help. Whichever of these you have in mind, there's
a place for it:

| | Where |
|---|---|
| **Something broken** | [An issue](https://github.com/vwillcox/HomeCanvas/issues/new): see below for what helps. |
| **A question, or an idea** | [Discussions](https://github.com/vwillcox/HomeCanvas/discussions). |
| **A language: a correction, a check, a new one** | [On Weblate](https://hosted.weblate.org/engage/homecanvas/), in your browser, or as [TRANSLATING.md](TRANSLATING.md) says. No code, and no git if you'd rather not. |
| **A widget or a theme** | The catalogue's own repository, [HomeCanvas-Widgets](https://github.com/vwillcox/HomeCanvas-Widgets/blob/main/CONTRIBUTING.md). |
| **A change to the app itself** | A pull request here: [Changing the code](#changing-the-code). |

Wherever you take part, in issues, Discussions or pull requests, please
keep to the [Code of Conduct](CODE_OF_CONDUCT.md). If someone doesn't,
write to [talking@talktech.info](mailto:talking@talktech.info).

## Reporting something broken

Say what you did, what happened, and what you expected to happen. Then:

- the version, from **Settings → System → About** on the panel;
- what it runs on: the Pi and screen, or the computer;
- what the log said at the time, if you keep one (INSTALL.md, step 8 of
  the manual install: `/tmp/kiosk.log`);
- a photo or screenshot, if it's something you can see.

Before posting a log or a screenshot, look for anything of your own in it,
such as addresses, names and keys, and blank it out.

## Changing the code

For anything bigger than a small fix, open an issue or a discussion first,
so that the approach is agreed before you spend time on it.

### Setting up

You need [Flutter](https://docs.flutter.dev/get-started) 3.47 or later on
Linux, and the widget catalogue checked out beside this repository, because
many of the app's tests use its widgets:

```bash
git clone https://github.com/vwillcox/HomeCanvas
git clone https://github.com/vwillcox/HomeCanvas-Widgets
cd HomeCanvas
HOMECANVAS_ADDONS=../HomeCanvas-Widgets/widgets HOMECANVAS_ADDON_TESTS=1 \
  scripts/widget-build.sh generate
flutter analyze
flutter test
```

`lib/dashboard/widgets/README.md` says more about working on widgets, and
[TECHNICAL.md](TECHNICAL.md) how the whole app fits together.

### What a change keeps to

- **Words on screen are British English**, each through
  `tr('area.key', 'British English')`, so that they can be translated.
  After adding or changing any,
  `L10N_WRITE=1 flutter test test/l10n_source_test.dart` writes
  `l10n/en-GB.arb` again. Other languages needn't be touched: they're
  translated after.
- **Smooth on a Raspberry Pi.** Nothing should poll, animate or redraw
  while it can't be seen: `ShownTimers` and `PauseWhenHidden` are there
  for that.
- **Tests** for what it changes, beside the ones already there.
- **Nothing of anybody's own.** Examples, tests, hint text and screenshots
  use made-up addresses, names and keys: this repository is public.
- **Generated files stay out of the commit:** the add-ons' registry
  (`git checkout -- lib/dashboard/widgets/custom/custom_registry.dart`
  after linking them) and what Flutter rewrites under `linux/flutter/`.
- **Releases are the maintainer's.** Say in the pull request what it
  changes; the version and CHANGELOG.md are written when a release is made.

If a tool wrote some of it, say so in the pull request, and make sure you
have read, understood and run all of it.

### The pull request

Branch from `main`, keep to one change, and fill in the checklist the pull
request opens with. The checks run by themselves; your first pull request's
may wait for the maintainer to start them, because GitHub holds them for
anyone contributing for the first time.

## Licence

HomeCanvas is under the [MIT licence](LICENSE). By sending a contribution
you say that you wrote it, or may share it, and that you offer it under the
same licence.
