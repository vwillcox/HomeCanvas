# What's changed in test build 2.1.2-b

This is the **`testing`** branch, **test build 2.1.2-b**: HomeCanvas 2.1.1
with changes that aren't in the stable version yet. They're all on this
branch, and none of them is in `main` yet.

> **A testing version is unstable and still being tested.** It may not
> build, may not work properly, may change your settings in ways the stable
> version doesn't expect, and may change or disappear. Keep to the stable
> version (`main`) on a panel the household relies on.

## 1. Updates first on the Add-ons page

- An **Updates** card at the top of the editor's Add-ons page lists every
  add-on with a newer version, and the version it would go to.
- **Update all** takes them in one go: the catalogue's add-ons are rebuilt
  together, with one restart.
- An update the panel can't take says why, with no button.
- In the list below, add-ons with an update come first, marked
  "Version 1.0.0 → 1.1.0".

## 2. Updating HomeCanvas itself from the editor

- A **HomeCanvas** card at the top of the Add-ons page shows the version
  the panel runs. When a newer stable version is out it offers **Update the
  panel**: the panel downloads it, builds it and restarts, with a progress
  bar. Your settings and add-ons stay, and a copy of the settings is saved
  first.
- If the new version doesn't build or doesn't start, the panel goes back to
  what it ran before and says so.
- **HomeCanvas versions**, further down and closed at first, lists the
  testing versions. Switching to one takes three steps: pick it, tick that
  you understand it's unstable, and confirm.
- On a testing version, the Add-ons page and the editor's header say so,
  with **Back to the stable version**.
- After any switch, **Go back to it** returns the panel to exactly what it
  ran before.
- Only a panel set up with the installer can do this. A copy put on the
  panel from another computer, or one with changes of its own, is told why
  not and left alone.
- A testing version that can't update itself (one made before this) is
  refused, so the panel can't end up somewhere it has no way back from.
- **Fixed in 2.1.2-b:** after its first build, a panel was told it had
  "changes of its own" and wouldn't update. A panel on 2.1.2-a still says
  so, because its own check is the faulty one: on it, run
  `git -C ~/homecanvas checkout -- lib/dashboard/widgets/custom/custom_registry.dart`
  once, and the update to 2.1.2-b is offered.

## 3. Search when adding a widget

- The editor's **Add a widget** panel starts with a search box. Typing
  shows the widgets that match, best first.
- Accents don't matter ("mull" finds "Mülltag"), and every word you type
  must match.
- **Enter** adds the top match. **Escape** empties the box. **/** from
  anywhere in the editor jumps to the search.
- When nothing on the panel matches, a link searches the add-ons for the
  same words.

## 4. Multi-finger gestures

Anywhere on the panel:

| Fingers | Move | Does |
| --- | --- | --- |
| Two | Across | Brightness |
| Two | Up and down | Main volume |
| Two | Tap | Play or pause |
| Three | Down | Screen off |
| Three | Up | Listen, as if "hey canvas" had been said |
| Three | Left / right | Next / previous track or station |

Pinching still works where it did (photos, the dashboard's overview of every
page). **Settings → Screen** switches the gestures off.

The brightness and volume display is drawn in the panel's theme, its
colours and its font, like everything round it.

## 5. Test builds say so

- Its version is **2.1.2-b**: the letter marks a test build on the way to
  2.1.2, and moves on with each one (2.1.2-a was the first). The About
  screen says "Version 2.1.2-b · test build".
- When 2.1.2 itself comes out, a panel on a test build is offered it as an
  update. Add-ons that need 2.1.1 work on the test builds.

## 6. The visualiser follows the music again

- Since PipeWire 1.6, the full-screen player's bars stood high all the
  time, a little lower when the music was loud than when it was quiet:
  the sound arrived in a form the visualiser read with its bytes the wrong
  way round. It now asks for plain samples, as the voice listener and the
  note taker already do.
- Asking for plain samples made `pw-record` hand them over in lumps an
  eighth of a second apart, so the bars moved eight times a second. It now
  runs through `stdbuf -o0` and the sound arrives as it plays. The bars also
  move on every frame of sound, about thirty times a second: before PipeWire
  1.6 they were held back to every other frame, sixteen a second.

## 7. Smaller editor pages

- The editor's own pages and scripts are sent gzipped to a browser that
  takes it: the editor itself is 40 KB instead of 137 KB, which helps most
  on a phone with a weak Wi-Fi signal. Each is compressed once and kept.
  What the panel answers (`/api/…`, which holds widgets' passwords) is
  sent as it always was.

## Trying it

**Already on it?** Newer versions of `testing` show up at the top of the
Add-ons page as updates.

**A new panel**, in a terminal on it:

```bash
curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/testing/install.sh | HOMECANVAS_BRANCH=testing bash
```

**A panel set up with the installer on the stable version** (2.1.1 can't
switch itself yet), in a terminal on it:

```bash
cd ~/homecanvas
git checkout -q -- lib/dashboard/widgets/custom/custom_registry.dart
git remote set-branches --add origin testing
git fetch origin testing
git checkout -B testing --track origin/testing
bash install.sh
```

## Going back

- **Go back to it** on the Add-ons page returns to whatever the panel ran
  before its last switch.
- **Back to the stable version** goes to `main`. Note that 2.1.1 doesn't
  have the updater yet, so from there the next update is the installer's,
  as before.
- Your settings from before a switch are kept in
  `~/.local/share/homecanvas/widget-build/config.before-update.json`.

## Not yet tried

- **Updating HomeCanvas itself on a real panel.** It has been checked
  end to end against a stand-in panel, not on hardware.
- **The gestures by real touch.** Multi-touch can't be sent remotely.

Something wrong? Say what you did and what happened in an
[issue](https://github.com/vwillcox/HomeCanvas/issues) or in
[Discussions](https://github.com/vwillcox/HomeCanvas/discussions),
and mention the test build (2.1.2-b).
