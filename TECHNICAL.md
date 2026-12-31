# HomeCanvas — technical notes

How it works, and why it is the way it is rather than the obvious way. For
setting it up, see [INSTALL.md](INSTALL.md).

- [Overview](#overview)
- [The dashboard](#the-dashboard)
- [Music](#music)
- [Photos](#photos)
- [The news, the forecast and the TV](#the-news-the-forecast-and-the-tv)
- [Sharing and encryption](#sharing-and-encryption)
- [The camera](#the-camera)
- [The screen](#the-screen)
- [One look throughout](#one-look-throughout)
- [Talking to other things](#talking-to-other-things)
- [Development](#development)
- [Known gaps](#known-gaps)
- [Third-party libraries](#third-party-libraries)
- [Credits and sources](#credits-and-sources)

---

## Overview

A Flutter app built as a native **arm64 Linux** binary, running fullscreen and
borderless under the **labwc** Wayland compositor on Raspberry Pi OS. State is
held in `ChangeNotifier` services handed down with `provider`; each screen and
widget watches the ones it needs. Configuration is one JSON file,
`~/.config/homecanvas/config.json`, read and written by `ConfigService`;
things the household adds — notes, the shopping list, chores done, parcels on
their way — are kept in small files beside it (`notes.json`, `shopping.json`,
`chores.json`, `parcels.json`), written atomically through a temporary file.

Around the app, a few small pieces on the Pi:

| Piece | What it is |
|---|---|
| `homecanvas.service` | the app, a systemd **user** unit started from labwc's autostart |
| `screen_control.py` | screen power and touch-to-wake, on `127.0.0.1:8765` |
| The kiosk's control endpoint | lets the TV remote app open places in the kiosk, on `127.0.0.1:8766` |
| The editor | the dashboard editor and household pages, on port 8090 |
| The share listener | shares from the companion app, on port 8081 |
| `librespot.service` | the Spotify Connect device |

---

## The dashboard

### Widgets are add-ons

Every widget lives in [HomeCanvas-Widgets](https://github.com/vwillcox/HomeCanvas-Widgets)
and are downloaded to a panel from the editor's Add-ons page. The
catalogue's checks publish an index of what passed, with a SHA-256 for
every file; `lib/services/addons.dart` lists it, `scripts/addons.py`
fetches from it and refuses what does not match, and
`scripts/widget-build.sh` builds what was fetched into the app, putting the
last good build back if the new one does not check, build or start. The
whole path, and how to work on add-ons with the app, is in
[`lib/dashboard/widgets/README.md`](lib/dashboard/widgets/README.md).

Beside the catalogue a panel can read **third-party libraries**:
repositories laid out the same way, named on the Add-ons page and kept as
`addonLibraries` under `dashboard`. Their files are held to their own
index's sums and nothing more — nobody has reviewed them — so the page
marks each add-on from one as untested, and one written in Dart is built
in only while the panel's own "Widgets written in Dart" switch is on. The
catalogue is read first: a library's add-on with a name or a widget type
the catalogue has is left out. Nor is one in Dart built in where it brings
a widget type the panel already has — the types its `addon.json` lists —
and the Add-ons page says when a downloaded add-on is not in the app, and
why. The builder is asked for one as `name@owner/repository`.

### Updating HomeCanvas itself

The same builder switches the panel's own copy of HomeCanvas:
`widget-build.sh update <branch>` fetches the newest of a branch, checks it
out, rebuilds and restarts, and `widget-build.sh rollback` goes back to what
ran before the last switch, noted in `rollback.json` in the builder's state
folder with a copy of the settings beside it (`config.before-update.json`).
A switch that does not build or start is undone. It runs from a copy of the
script in the state folder, since the checkout it lives in is what changes.

`lib/services/app_updates.dart` says what is on offer, read from
`git ls-remote` and each branch's `pubspec.yaml` at most every five minutes:

- On `main`, the stable version, a newer `main` is offered only once its
  version is higher, so translations and fixes merged between releases do
  not ask anyone to rebuild.
- Every other branch on GitHub, except Weblate's (`weblate-*`), is a testing
  version. On one, any new commit is an update, and a newer stable version
  than the one it runs is offered too (`stableNewer`). Test builds carry a
  letter (`2.1.2-a`), which `Addons.older` puts after the version before and
  before their own release.
- Only a copy git fetched can switch, and only with no changes or commits of
  its own. What a build writes over (the widget registry, `linux/flutter`,
  `pubspec.lock`) is put back first and is not counted as a change; the
  installer's `pull_latest` does the same before `git pull`.
- A testing branch without `lib/services/app_updates.dart` is refused, as
  the panel could not come back from it; `main` is always allowed.

### Widgets are described, not wired in

A widget is a Flutter widget plus a `DashboardWidgetType`: its name, glyph,
group, default and smallest size, and its **options** — text, number, switch,
choice, colour, multi-line, a list of rows, or a secret. Nothing else in the
app needs changing to add one: the editor builds its palette and its settings
forms from those descriptions, served at `/api/schema`, and the saved
dashboard keeps each widget's options as an opaque bag. A `secret` option is
shown as a password box in the editor, so a token is not on screen for anyone
passing.

[`lib/dashboard/widgets/README.md`](lib/dashboard/widgets/README.md) walks
through adding one.

Widgets are grouped (`WidgetCategory`: Time & day, Weather & air, Photos, music
& TV, Around the house, Getting out, News & reference, Network, Home lab) for
the editor's palette, where each group folds like the other panels and
remembers whether it was open.

### Fitting any size of tile

Any widget can be made any size from its minimum up to the whole 12×8 grid, on
panels of other shapes too, so nothing is laid out in fixed pixels. Two tools
do most of the work:

- **`FitCanvas`** lays a widget out on a design canvas of a fixed height and
  scales the result to the tile, up to a limit — so a clock designed at one
  size stays in proportion at every other.
- **`bestGrid`** picks the columns and rows for *n* items in a tile of a given
  shape, so six chores or eight lights fill the space they are given.

Inside those, crowded rows give way rather than overflow: `Flexible` and
`Expanded` for what can shrink, `FittedBox(scaleDown)` for what must stay whole.
A widget that can't manage that opts out with `fitsItself: false` and is
shrunk as a whole by the tile instead.

The tests sweep every widget through every shape from 1×1 to 12×8 that its
minimum allows and fail on any overflow. The test font draws every glyph as a
square, which makes text wider than it really is — a widget that fits there has
room to spare on the panel.

### Previews are the panel's own drawing

The editor's tiles show exactly what the panel would draw, because the panel
draws them. `POST /api/render` takes a widget's settings and a size, and
`TileRenderHost` — an off-screen part of the running app — builds the real
`DashboardTile` for it, paints it to an image and returns a PNG. The editor lays
that over its tile and refreshes it every half minute and after every change.

Widgets that fetch something keep their last result in a static cache for a
few seconds, so a preview rendered in a fresh widget shows data rather than a
spinner.

### The editor's HTTP API

Served by `DashboardService` on port 8090, meant for the home network — don't
forward this port. Anything from outside the private address ranges is
refused even so, as is a `Host` that is not a home network's name (DNS
rebinding). Changes must come from the pages themselves: a request whose
`Origin` does not match its `Host` is refused, so another site open in a
phone's browser cannot post to them.

None of that stops something on the network that is not a browser, so
nothing but the pages themselves, their script and fonts, and the words is
answered without **signing in** (`EditorSignIn`). A browser asks the panel
for a code; the panel shows six digits on its own screen, as one of its
cards, for two minutes; typed in, they get the browser a random 256-bit
token in a cookie — `HttpOnly`, `SameSite=Strict`, for a year, not `Secure`
since this is plain http. config.json keeps only its SHA-256, the browser's
user agent and when, so sessions outlast a restart and a copy of the file
signs nobody in. Five wrong tries and a code stops working; a new one can be
asked for ten seconds after the last, twice as long for each code's worth of
wrong tries since anyone got in, and at most an hour apart. A 401 from any
request makes the page ask for a code over itself (`assets/dashboard/session.js`)
and send the request again once signed in. An add-on's page asked for by a
browser that is not signed in is answered with `signed_out.html`, which signs
in and comes back to it; a paired device's token, sent as a bearer token, may
read add-ons' pages too, and nothing else. A POST to one, for an add-on that
takes changes (`addChanges`), needs a signed-in browser and an `Origin` that is
this server; one with no `Origin` is refused as well.

| Request | Does |
|---|---|
| `GET /` | the editor (`assets/dashboard/editor.html`) |
| `GET /api/session` | whether this browser is signed in — no signing in needed |
| `POST /api/session/code` | puts a code up on the panel (429 and `Retry-After` when too soon) |
| `POST /api/session`, `DELETE /api/session` | `{"code": "123456"}` signs this browser in; DELETE signs it out |
| `GET /api/sessions`, `DELETE /api/sessions` | how many browsers are signed in; DELETE signs them all out |
| `GET /api/schema` | the widget types, groups, themes, fonts and sizes |
| `GET /api/lists` | the pickers' dynamic lists (Home Assistant entities, Homey devices, albums), all asked for at once |
| `GET /api/dashboard`, `PUT /api/dashboard` | the saved dashboard |
| `GET /api/preview` | the panel's live content, for the editor's chrome |
| `POST /api/render` | a PNG of one widget, drawn by the app |
| `GET /api/background.jpg` | the photo behind the dashboard now |
| `GET /api/app` | the version the panel runs, what is on offer and why it can or cannot switch; `?fresh=1` asks GitHub again |
| `POST /api/app/update`, `POST /api/app/rollback` | `{"branch": "main"}` switches to the newest of a branch; rollback goes back to what ran before |
| `GET /notes`, `/api/notes` | the phone page for posting a note, and its API |
| `GET /list`, `/api/list` | the shopping list page, and its API |
| `GET /senders`, `/api/senders` | share-inbox senders; a token is whole only in the answer that makes it |
| `GET /fonts/…` | the dashboard's fonts, for the editor |

Nothing is saved until **Save to panel** sends the whole dashboard back with
`PUT`. The editor keeps focus while typing by redrawing only the canvas, not the
form, on every keystroke.

### Pages, hours and turning

The saved dashboard has a list of widgets, each with a `page`, and an optional
list of **pages** carrying a name and a `Schedule` — from, to and days.
`Schedule.activeAt` handles windows that run past midnight (22:00–06:30), which
count as belonging to the day they start. `visiblePages` gives the pages whose
hours are on; if none are, it gives them all, since an empty panel is never
the right answer. The screen looks again every thirty seconds and goes straight
to a page whose hours have just begun. Widgets have the same `schedule`,
stored only when it is not "always".

The automatic turn is an `AnimationController` running from 0 to 1 over the
page's time. That same value fills the current page's dot, so a turn is never a
surprise; pausing is stopping the animation, and a paused dot breathes so a
held page reads as held rather than stuck. Any touch on a page restarts its
time, and the page stays put while the full music player is open.

### Several widgets in one place

A **smart slot** (`smart_slot.dart`) is one widget on the grid whose options
hold others: each an id, a type, its options and a `when`. It is the one widget
that is the app's own rather than an add-on. `SlotChooser` picks the first whose
condition is true. One higher up takes over at once; falling back to one lower
down waits out `linger` seconds, unless that one has only just started — music
stopped in one place and put on in another. What it remembers is kept by the
slot's id, apart from the widget, so a tile brought close carries on from where
it was.

`DashboardTile` draws the one chosen exactly as if it were on the grid itself,
in the slot's place and font, so the frame, the shrink and a console's lettering
are its own. The slot asks Home Assistant for its states every six seconds while
it can be seen, and only if a condition needs them: a player that is not on
screen cannot notice its own music starting. When Home Assistant stops
answering, its conditions are false.

Anything that looks through the dashboard for a kind of widget — the bins'
reminders, voice, the add-ons an update must bring — goes through
`DashboardSettings.everyWidget`, which has a slot's widgets in it, rather than
`widgets`.

### Every page at once

`PageOverview` (`lib/dashboard/page_overview.dart`) puts every page showing
now on screen as a card, to choose one from. Each page in the `PageView` sits in
a `RepaintBoundary` of its own, and the page showing is pictured from it with
`toImage`, at 0.3 of its size: two and a half seconds after it arrives, once
whatever it fetched on the way is in, and every three minutes while it stays.
The page being left is pictured afresh, at 0.6, as the overview opens, so what
shrinks into its card is the page exactly as it was. Thirteen pages come to
about 10 MB. Nothing is pictured while a page is half turned, has a tile lifted
off it, or can't be seen. A picture of a page laid out since — `pageLayout`
hashes its tiles, their places and the theme — isn't shown; the card draws
`PageMap` instead, the page's tiles at their places on the grid, named. A
picture over ten minutes old says when it was taken, so a clock in it isn't
read as the time. An unnamed page is called after its two biggest tiles
("News feed · On this day +2"), which says which page it is where "Page 4"
doesn't.

`arrangeCards` tries every number of columns and keeps whichever makes the
cards biggest, each the page's own shape so nothing of it is cut off; a short
last row is centred. Off a console, the page being looked at shrinks from the
whole grid into its card while the others arrive round it, nearest first. A
card touched grows back out over its page — which the `PageView` has already
jumped to underneath — and gives way to it at the very end, so anything that
changed meanwhile isn't a jump. On LCARS nothing glides: the cards come up one
at a time, each a panel's elbow in a colour of its own with the page's name and
number on the bar, and the one chosen is lit, then shown.

The pages don't turn while it is up. It opens from the top bar's Dashboard
button, touched while on the dashboard (`ModuleBar.onAgain`) — a button of its
own crowded the greeting out of a bar with thirteen pages in it — or, with the
top bar off, from an All pages button beside the floating dots. Two fingers
drawn together on the dashboard open it too, seen by a `Listener` that takes
nothing from the tiles. Back, a touch between the cards, two fingers spread, or
the same button again put it away; a page dot chooses that page's card.

### The photo background

`PhotoBackdrop` sits behind the grid: a pool of Immich photos (the whole
library at random, or one album) cross-fading every few minutes, under a
gradient that is darker at the top where the greeting sits. A random pool is
topped up before it runs out rather than repeated. Its current photo is what
`/api/background.jpg` serves, so the editor shows the same one.

### Music on the dashboard

The full-screen player, `NowPlayingOverlay`, is reused: a
`NowPlayingOverlayController` handed to the tiles through an `InheritedWidget`
(`NowPlayingOpener`) lets a Now playing tile or the top bar's controls open it
from wherever they are — it grows out of whatever was tapped and shrinks back
into it.

### Themes

A theme is data: background, tile surface and edge, text, accent, corner
radius, gap, font and shadow, all in one JSON shape that the built-ins share
([`deploy/theme-template.json`](deploy/theme-template.json)). Three settings
give the glass look:

- **`glow`** — a radial glow from the top left, where the home screen has its
  own. The editor works the gradient's stops out as Flutter would, since
  Flutter blends a faint colour into an opaque one without premultiplying and
  CSS does not, and the two otherwise disagree about how far the glow reaches.
- **`glowEnd`** — a second glow from the bottom right. A decoration holds one
  gradient, so it is a layer of its own over the first, fading to its own
  colour at no opacity so the first shows through.
- **`sheen`** — the top of each tile a little lighter, gone by the middle:
  light catching a pane of glass.

Aurora and Abyss use all three. Glossy themes (Obsidian, Sorbet) use solid
or near-solid tiles with a strong sheen and no glow; flat ones (Espresso,
Swiss, Terminal) have no sheen, no shadow and often no edge. Some set a font:
Synthwave's Chakra Petch, Share Tech Mono for both Terminals, Espresso's Lora.

A test (`test/theme_contrast_test.dart`) works out each theme's real tile
colour — the surface over the background, over each glow and under the
sheen — and holds body text to a WCAG contrast of 7, secondary text to 3.5 and
the accent to 3, so a theme cannot look good and read badly. The toolbar's
notifications switch takes the theme's accent, with a deeper shade of it for
the knob.

### One theme for the whole kiosk

The theme chosen for the dashboard dresses every screen. `KioskLook`
(`lib/look.dart`), above the app, carries it to every screen and overlay as
`context.look`; `buildTheme(look)` makes Material's own parts — dialogs, menus,
switches, sliders, cards — from it; and the shared parts in `glass.dart`
(`Glass`, `ScreenHeader`, `GlassSection`, `ChoicePill`, `ModernScaffold`) draw
their fills, edges, text and background from it. On Glass all of that comes
out as the kiosk always looked.

Colours are chosen by role, not value: `textPrimary`, `textSecondary`, `wash(a)`
(a faint layer of the text colour, for hairlines and tracks — white on a dark
theme, near-black on a light one), `onAccent` (whichever of black and white
reads on the accent) and `legible(c)`, which deepens a colour chosen for dark
screens — a weather icon's pale yellow — until it reads on a light one, hue
kept. Photos and video stay on black, and words laid over a photo stay white
over their own shadow, whatever the theme.

### Emoji

Flutter on the Pi does not fall back to the system's emoji font by itself, so
`fontFallback` in `lib/theme.dart` names Noto Color Emoji. Naming any fallback
also replaces Flutter's own list of Linux default fonts, and text with no font
of its own then draws no letters at all — so those defaults are named too, in
Flutter's order, with the emoji font straight after the one in use. The
dashboard's tiles set a fresh text style rather than a merged one, so they name
it again. Anything the app must always show — stars, ticks — is drawn with
Material icons instead, so it works on a Pi without the font.

### The speed tests

Both speeds share **one dial**, because the pair is the interesting thing — a
line is "200 down, 20 up", and reading that off two gauges makes you do the
comparison yourself.

The scale is **logarithmic**, one power of ten per equal sweep. A linear dial
calibrated for a gigabit line squashes everything under about 50 Mbps into the
first few degrees, so 20 Mbps and 2 Mbps look identical — which is exactly when
you are looking at it.

The internet test runs Ookla's CLI (see [INSTALL.md](INSTALL.md#speed-test)).
It reads Ookla's `--format=jsonl` stream — one JSON object per line as the test
runs, which is what makes a live display possible. Ookla's `--format=json`
prints nothing at all until the test has finished, and Debian's `speedtest-cli`
is a different program with different output.

Bandwidth arrives as **bytes per second** and is converted to megabits here.
Getting that wrong is the classic way to report a line as an eighth of its real
speed.

The **LAN speed test** measures against a self-hosted OpenSpeedTest server.
It is **measured directly rather than by opening OpenSpeedTest's own page.** The page
would work, but on a Pi with no hardware acceleration it would measure
*Chromium's* throughput and report the browser's limits as the network's. The
widget reads the same `/downloading` and `/upload` endpoints itself.

Two details that matter for the numbers being true. It uses **four parallel
connections**, because a single TCP stream is limited by window size and
round-trip time long before a 2.5 Gb link is busy. And each phase runs for
**six seconds**: a single 30 MiB fetch completes in about a third of a second
on a fast LAN, which measures TCP slow start rather than the rate.

### Omarchy hotkeys

All 224 shortcuts from [omarchy.org/manual/hotkeys](https://omarchy.org/manual/hotkeys/),
as a cheat sheet sized for a page of its own — drop it in at 12×8 and give it
a dashboard page to itself.

They will not all fit on a screen at a size anybody can read from across a
room, so it does not try. It shows one of twenty sections at a time, and there
are three ways to move:

- **Tap a section tab.** The strip scrolls, and it follows the selection, so
  the highlight is never off the side where you cannot see which one you are
  on.
- **Tap the sheet** to turn the page; past the last page of a section it moves
  to the next one. The whole sheet is the target, not the rows — most of a
  short section is empty space.
- **A timer**, off by default. Under three seconds is treated as three, for the
  same reason the dashboard's own page timer has a floor.

Combinations are drawn as keycaps, split on the manual's own notation: ` + `
between the keys of one combination, ` or ` between alternatives, so
`Super + W or Super + Q` reads as two ways of doing the same thing rather than
a four-key chord. Anything else — `1/2/3/4`, `Print Screen`, `CapsLock M S` —
is left exactly as written and goes on one cap, because that is the manual's
own shorthand and rewriting it would invent notation you have never seen on
the page you are trying to memorise.

Columns, rows and page count are all worked out from the tile, so **larger
text means more pages rather than smaller rows**. Three sizes; the largest is
meant to be read from a sofa. On a tile too small for the page dots to mean
anything they become a `3 / 12` counter instead.

The list is **baked into the build**, not fetched. This is a cheat sheet on a
wall: it has to be right when the network is not, and scraping a documentation
page would put the panel one redesign away from showing nothing. The cost is
that it goes stale quietly, so `omarchyHotkeysFetched` in
`lib/dashboard/widgets/omarchy_hotkeys.dart` records when it was taken. Re-read
the manual and update that file when Omarchy changes.

> The **Quick emojis** section is transcribed verbatim, and one of its entries
> is crude. Pin the widget to a different section, or edit
> `omarchy_hotkeys.dart`, if the panel is somewhere that matters.

---

## Music

### Bluetooth (AVRCP)

The now-playing panel reads Bluetooth **AVRCP**, so it works with whatever app
your phone is using — no accounts or API keys.

With **Play the audio on this device** off, the Pi stops acting as an audio
sink but the panel keeps showing the track and the controls keep working. That
works because AVRCP's control channel is independent of the A2DP audio
stream, so `org.bluez.MediaPlayer1` survives with the audio profile switched
off. The setting is re-applied whenever the phone reconnects, since PipeWire
turns the audio profile back on by itself.

With the setting on, PipeWire routes the incoming stream to whatever output is
active. Check the link with:

```bash
pw-link -l | grep bluez
```

(`pactl` may not be installed on Raspberry Pi OS; `pw-link` and `wpctl` are the
PipeWire tools that are.)

Two things that look like faults but aren't: those links only exist while audio
is **actively streaming**, so a paused track shows none; and `wpctl inspect` can
report a stale `bluez5.profile`. Neither is a reliable way to tell whether audio
routing is enabled — the setting itself is the source of truth.

The volume slider sets **AVRCP absolute volume**, i.e. the level the phone is
sending — the same control as the phone's own volume buttons. It is not a local
mixer level for the Pi's output.

Album artwork isn't part of AVRCP, so it's looked up from the free
[iTunes Search API](https://performance-partners.apple.com/search-api) using the
artist and track name. Searching by track is markedly more reliable than by
album, because AVRCP album strings often carry suffixes like
`(Deluxe Version) [Explicit]`.

### The visualiser

The expanded player draws a spectrum (or a waveform) between the scrubber and
the transport controls. **Settings → Music → Visualiser** switches between
bars, waveform and off.

**Touch it to change style** — bars, waveform, off, and round again. The choice
is written to the config as you tap, so whatever it was left showing is what
comes back after a restart. Off leaves a slim strip with a faint equaliser mark
rather than vanishing, because a control that disappears when you switch it off
is a control you cannot switch on again.

Colour maps pitch: the sweep runs violet through blue, cyan and green to amber
and pink across the bars, bass on the left, and each bar brightens towards its
own tip so a peak reads as a peak rather than a longer block of flat colour.
The waveform uses the same stops laid across the width, so changing style
changes the shape rather than the whole look of the player.

The waveform is an envelope — the peak of each slice, not the mean, since
averaging a waveform mostly averages it away — and it is scaled to fill the
band on the same terms as the bars. Drawing raw sample values would give a
sliver: measured off this panel during ordinary playback, the median frame
peaks at 0.05 of full scale, which in a 112px band is about six pixels. Scaled,
the same music sits around 0.90.

It shows what is genuinely coming out of this device's speaker. `pw-record`
captures the default sink's **monitor**, the mix on its way out, so it hears the
phone over Bluetooth, librespot, and the spoken notifications, at the level they
are actually playing at:

```bash
PIPEWIRE_PROPS='{ stream.capture.sink=true }' pw-record --channels=1 \
  --rate=16000 --format=s16 --latency=20ms -
```

`stream.capture.sink` is the whole trick. Without it `pw-record` opens the
default *source*, which on this Pi is the USB speaker's microphone, and the bars
would dance to the room instead of the music. With no `--target` it follows
whatever the default sink is at the time, so changing output does not need the
capture restarting.

**It is silent when the audio is not on this device.** With "play the audio on
this device" off, or with Spotify handed to another speaker, the music never
passes through this sink and there is nothing here to draw. That is the
mechanism, not a fault.

Nothing runs unless something is looking at it. The capture process, the FFT and
the repainting only exist while the player is expanded *and* the track is
playing: collapsing it, pausing, paging away or setting the visualiser to off
all stop the subprocess outright. A silence stops the repainting too — the bars
settle to their floor and then nothing is pushed at the screen until sound
returns.

The bar heights follow the music rather than a fixed scale, so turning the
speaker down makes the bars smaller without emptying them. The window rises
quickly to meet a loud entry and falls back slowly, and it does not move at all
during a silence — letting it drift down through the gap between tracks is how a
visualiser ends up screaming at the first note of the next one. Its range was
measured off this panel rather than guessed: five seconds of ordinary music put
the median band about 17 dB below the peaks, which is why `rangeDb` is 34.

### Lyrics

With **Lyrics** on (the button in the full player's header, or Settings →
Music), the player looks up the song's words on [LRCLIB](https://lrclib.net)
and, when it has some, gives them the middle of the screen: the cover and
the song move to a column on the left, the words take the rest.

**Finding them** (`lib/services/lyrics.dart`). First `GET /api/get` with the
artist, title, album and length in whole seconds — LRCLIB's exact match.
Failing that, `GET /api/search` by the title as a lyrics site files it (no
"- Remastered 2011", no "(feat. …)") and the first of several artists, and
the best of what comes back: same artist, same name (`sameName`, shared with
the artwork lookup), no more than four seconds longer or shorter — a live
take or a radio edit has its words at other times — and timed words before
plain ones before an instrumental. The answer is kept for the last forty
songs, a "none" included, so going back to a song or opening the player
again asks nothing. A network that was down is not kept as a "none".

**Parsing.** LRC lines can carry several times (a chorus sung twice), an
`[offset:]`, and tags that are not words. A line with no words is a break;
runs of them are one, none is kept at the end, and one is put in front when
the singing doesn't start for four seconds, so the intro has something to
show. Plain words have no times: they scroll with the song, as far down the
words as the song is through.

**Following the song** (`lib/widgets/lyrics_view.dart`). Both sources report
the position about once a second; between reports the view counts on from
the last one, and checks ten times a second which line is due — 250 ms
early, enough to have read it as it is sung. It rebuilds only when the line
changes or a break fills a step. A report landing a moment behind the count
doesn't light the previous line again; only a real move back, a seek, does.
The line being sung is brought to 36% of the way down with
`Scrollable.ensureVisible`; drag the words and they stay where they were
put until four seconds after letting go. With Spotify a line is a button
that seeks there; AVRCP can't seek, so a touch there closes the player like
anywhere else.

**Looks.** Off a console, the words are large and bold, the line being sung
full strength and the rest dimmed and a touch smaller, fading out at the top
and bottom of the view; a break is three dots that light as it passes. On a
console nothing glides: the words step up a line at a time, each line's time
is on a block down the side (lit for the line being sung, unlit once sung, a
colour to a verse), and a break is a row of segments counting across.

While the next song's words are looked for, the player keeps the layout it
had, so a run of songs with words doesn't flick to the plain player and back
between each. An instrumental shows the plain player with "Instrumental"
under the album.

### Spotify

The Web API control uses OAuth Authorization Code with PKCE, so no client secret
is stored. Rate limiting honours Spotify's `Retry-After` per endpoint rather
than retrying through 429s.

> Spotify replaced several library/playlist endpoints in February 2026 (the old
> per-type `/me/tracks` and `/playlists/{id}/tracks` now 403 silently); this
> integration uses the current `/me/library` and `/playlists/{id}/items`.

**On transferring playback away from the kiosk:** stock librespot restarts the
track from the beginning when you move playback from "Kiosk" to another device,
if you're playing from a large context like Liked Songs — an
[upstream bug](https://github.com/librespot-org/librespot/issues/1459) open
since January 2025. [`patches/`](patches/) carries a fix, with the cause and how
to build it.

**On audio quality:** the unit passes `--bitrate 320`, the highest Ogg Vorbis
quality Connect carries (the default is 160 without it). True lossless isn't
reachable on any Connect device — Spotify's Lossless tier only streams inside
its own apps, over a different pipeline entirely.

#### The DJ, and podcasts

While Spotify's DJ, X, is talking between tracks, the Web API says it is
playing but names no track — `item` is null and the context is the DJ's
playlist. The kiosk used to read that as "nothing playing", so the full-screen
player folded itself away every time the DJ spoke. It now shows **DJ X ·
Talking between tracks** instead, keeps the last track's artwork behind it,
and hides the scrubber, since there is no track to scrub.

Anything else that is playing but unnamed shows as **Playing on Spotify** and
keeps the player up the same way. That is the fallback if Spotify ever changes
the DJ playlist's id: the label goes generic, but the player stays.

Podcasts had the same problem for a different reason: the API leaves episodes
out unless asked. The poll now asks, so an episode shows its title and show.
It cannot be liked from the panel, since liking works on tracks.

And the player no longer hides on the first empty reply. Spotify answers with
nothing for a poll or two at some handovers; the panel now waits twelve seconds
of genuinely nothing before folding away.

---

## Photos

### The photo browser

Until 2.0 the kiosk opened on the albums. Since, it opens on the dashboard —
whose top bar is the kiosk's: the greeting, the music, the Locked Folder,
Settings — and the albums are an add-on, **Photo albums**
(`immich_albums`, in the catalogue), so a panel without Immich is simply a
dashboard. Nothing asks for Immich before the dashboard shows; the
connection is made in Settings, or from the tile.

The tile is the browser at the tile's size: covers that open onto their
album, Find photos, a tick button to pick several albums for one slideshow
(not a hold, which on the dashboard brings a tile close), and the whole
browser, full screen, a touch away. The top bar's **Photos** button — shown
only when there is an albums tile — "show the photos" by voice and the TV
remote app's Photos turn to its page and bring it close
(`DashboardScreen.showPhotos`). A panel updated from 1.x that was connected
to Immich is given the tile once, on a page of its own after the others
(`lib/dashboard/photos_tile.dart`; `scripts/addons.py ensure` fetches the
add-on for it).

Albums are cards with the cover edge to edge and the name over a shadow at
the foot, sortable by **Recent**, **A–Z** or **Most items**. **Empty albums
are hidden** — a grey tile that opens onto "This album is empty" is not worth
a place on a wall of photographs — and the counts only count what is shown.

Inside an album there is a large header with the counts and the years it
covers, a Slideshow button, and a photo wall with thin gaps. Headings follow
the photos rather than the calendar: a month with a row's worth keeps its own
heading, and runs of thin months share one — "May – July 2026", "2016 – 2025".
Grouping strictly by month made the Family album a heading over every lone
picture: 36 months, 19 of them holding fewer than four photos. A full month is
never folded into a range, and undated photos are never given a date by one.

Dates come from Immich's `localDateTime`, which is the camera's wall-clock time
written with a "Z" it does not mean — so it is read as-is, never converted to
the Pi's time zone, or a photo from late on the last of a month would move to
the next one.

### Caching

Images and API responses are cached under `~/.cache/homecanvas` —
deliberately **not** in `/tmp`, which on Raspberry Pi OS is a RAM-backed tmpfs.
The cache holds up to 20,000 files for a year, so restarts are near-instant.
Clear it any time from **Settings → Photos → Storage**.

---

## The news, the forecast and the TV

### Reading the news

Tapping a headline shows the feed's own summary first; **Read the page** opens
the article in Firefox's **reader view** — the text and pictures only, with no
adverts, no cookie banner and no autoplaying video. On a panel with nobody in
front of it most of the time, that last part matters: a consent dialog nobody
answers leaves the page unusable.

It is asked for by address, `about:reader?url=…`, on Firefox's command line.
That was checked on the panel's own Firefox 153 rather than assumed, because
Firefox refuses most `about:` pages from outside and this one could as easily
have been on that list.

**The text is sized to fill the screen.** Firefox measures the reader's column
in *ems* — its width slider runs from 20em to 60em — so the same setting is a
narrow strip at small text and wider than the window at large text. The kiosk
works it out from the window instead: at whatever size you pick, it chooses
the widest column that fits beside the reader's toolbar. On this panel's
1872px article window:

| Reader text size | Font | Column |
|---|---|---|
| Medium | 32px | 50em — 1600px |
| Large (default) | 40px | 40em — 1600px |
| Very large | 56px | 30em — 1680px |

The mapping from Firefox's settings to pixels was read out of Firefox 153's own
`AboutReader.sys.mjs`, not guessed: steps 1–9 are `10 + 2n` px, and 10–15 jump
through 32, 40, 56, 72, 96 and 128. If a future Firefox changes that, the
column will be the wrong width until `KioskBrowser.readerFontPx` is updated to
match.

The size, width and colours are rewritten into the viewer's profile on every
launch, so changing them on the panel with the reader's own **Aa** lasts until
the article is closed. The widget's settings are the ones that stick: **Open
articles in reader view**, **Reader text size** and **Reader colours**.

**Video and live pages open normally.** Reader view has nothing to extract from
them, and what it shows instead is "Failed to load article from page" — with no
link back to the original. So links whose path says `/videos/`, `/live/`,
`/av/`, `/watch` and the like, and anything on YouTube, skip it. The check is
the address alone, deliberately: fetching every page first to ask would add a
second or so to every tap. It will occasionally be wrong in the other
direction — an article with nothing Firefox can extract — and then the reader's
own **×**, top left, goes to the original page.

Chromium, the fallback browser, has no reader view that can be opened by
address, so with Chromium articles always open as the site serves them.

### Reading an article aloud

**Read aloud** on a headline hands the item to `ArticleReader`, which fetches
the page and takes the article out of it with `ArticleText`:

1. **The page's own description of itself.** Most news sites embed the whole
   article as `articleBody` in JSON-LD for search engines — exactly the text,
   nothing to strip. Looked for through `@graph` and lists too.
2. **The page.** Scripts, navigation, headers, footers, asides, forms and
   figures are cut, then anything whose class or id says share, related,
   newsletter, promo, advert, comment and the like. The block holding the
   most paragraph text — `<article>` when there is one — is kept, and its
   paragraphs, subheadings, quotes and prose list items read in order. It
   stops at a heading that starts the other stories ("Related topics", "More
   on this story", "Most read"), and drops sign-up pitches and "Published
   9 May" lines wherever they fall.

Under 300 characters is taken as a teaser or a video page, and the feed's
summary is read instead. Checked against live WIRED, Verge and BBC articles.

The text is spoken in pieces of up to about 420 characters — whole
paragraphs where they fit, runs of whole sentences where they don't — so the
first words come quickly and a stop is heard at once. Each piece is
synthesised while the one before is said, which on this Pi (piper's
real-time factor is about 0.16) keeps the voice running without gaps. Text
goes to piper on its standard input, never as an argument.

**The author, and their voice.** The byline comes from the article's own
JSON-LD record (`author`, then `creator` — a string, a Person, or a list,
joined as a byline says them), or else the page's `author` meta tag,
`article:author` (unless it is a profile link) or `rel="author"`. It is read
before the page is cleaned, since that removes bylines as furniture. Each
author gets one of the installed voices — the main `voice.onnx` and anything
in `~/.local/share/piper/voices/`, in a fixed order — chosen by FNV-1a over
the name in lower case with any "By" removed: the same voice for the same
writer on every run, which `String.hashCode` does not promise. The choice is
deliberately arbitrary: a name says nothing reliable about a person, so the
voice is not meant to say anything about them either. Piper is only ever
given a voice from that list.

Reading pauses whatever is playing, Spotify or the phone, and carries it on
afterwards — only if it was playing, and only once, even when one article is
started while another is being read. The `ReadingBar` sits over every screen
in the app's builder, in the theme's glass, since a reading outlives the
page it started on.

### Keeping adverts out of the news

Some feeds are more shopping than news. On the day this was added, 25 of
WIRED's 50 items were coupon posts — "Peacock Promo Codes: 40% Off", "Motley
Fool Promo Code: $200 Off" — and four of the seven headlines on the tile were
selling something. The news widget now drops them, on any one of three signals:

- **the headline** — promo codes, coupons, vouchers, discount codes, "40% off",
  "$20 off", sponsored, paid post, partner content, a leading `[Ad]`, and named
  sales ("Black Friday deals");
- **the address** — `/story/peacock-promo-code/`, `/sponsored/`, `/deals/`;
- **the publisher's own category** — WIRED files its coupon posts under
  "Gear / Deals"; "Sponsored" and "Coupons" are caught the same way.

Filtered before the feeds are blended and counted, so a tile of seven stays a
tile of seven real headlines rather than three and some gaps.

What it deliberately leaves alone:

- **"deal" on its own** — a trade deal, a pay deal and a transfer deal are news;
- **a price on its own** — "Apple's $250 Million Siri Settlement" is a story,
  "$250 off" is not;
- **reviews and buying guides** — "The Best Linux Laptops (2026)" is editorial
  even when it earns commission. If those are not wanted either, they are a
  category away (`Buying Guides`), but that is a different decision.

Checked against the live feeds before it shipped: all 25 WIRED coupon posts
hidden, and nothing from the BBC or The Verge. **Hide promo codes, coupons and
sponsored posts** in the widget's settings turns it off.

### Topics, a town's own news, and a story told once

Each feed on the News tile can be given a **Topic**. With the tile set to tabs,
feeds that share one share a tab, blended into one list as the tile already
blends feeds, so "Tech", "AI", "UK" and "Colchester" can each be six papers
deep. A feed with no topic keeps a tab of its own, so a tile set up before
topics existed is unchanged. Topics are matched without regard to case
(`lib/services/news_mix.dart`, `newsTabs`).

**Only headlines mentioning** narrows a feed to some words or places. It exists
because a town's paper is mostly not about the town: of the Daily Gazette's 50
items one afternoon, 15 were about Colchester and the rest were the group's
county wire (the M25, Harlow, Stansted). The words are looked for as whole
words in the headline, its summary and its address, since a local story is
often "Man jailed after break-in" with the village only in the page's name
(`…/26685825.tiptree-man-…`). `colchesterPlaces` lists the town and the
places round it.

**The same story from several feeds is told once**, under the best-ranked
telling, with "also The Guardian UK, BBC News UK" on its time line. Touching it
lists the other outlets' headlines, each a touch from its page (`sameStories`).
Headlines are compared on their words without the little ones, each weighted
by how rare it is among the headlines being blended: "Essex" in a county's
news or "AI" in AI news says nothing about which story it is, while "abattoir"
says a lot. Two headlines are one story when they share at least three words
making up half the weight of the shorter. Only across feeds: one outlet is
never "also" itself, and a paper's two pieces on one crash stay two.

The threshold was set against the live feeds on 3 November 2026. At 0.5, 21
feeds in four topics merged 16 stories, every one a real match ("Virgin Media O2 to
cut thousands of jobs" from Sky, the Guardian and the Independent). At 0.4 it
also merged an Apple-in-China story with a different iOS release, and "new UK
law changes" with an immigration piece.

The editor offers **ready-made sets** beside "Add a feed", one for each topic,
from feeds checked that day. `WidgetOption.presets` is generic: any list
option can declare sets of rows, and the editor adds a set less any row it
already has.

### The full forecast

Tap the weather widget for the whole picture, over the dashboard:

- **Now** — the reading, with feels-like, humidity, wind, chance of rain, the
  UV index in the Met Office's words, and sunrise and sunset.
- **The next 24 hours** — the sky and a temperature curve an hour at a time,
  with the chance of rain wherever it is worth an umbrella (20% or more).
  "Now" shows the same reading as the headline rather than Open-Meteo's
  forecast for the top of the hour, which by twenty past can be a couple of
  degrees out and reads as a mistake beside the big number.
- **The week** — each day's low-to-high as a bar on one shared scale, so a
  warm day sits visibly to the right of a cold one, with a dot on today's for
  the current temperature.

Close it with the **×**, a tap outside it, or a swipe down; it closes itself
after two minutes so the dashboard is not left behind it. **Tap for the full
forecast** in the widget's settings turns it off.

The hourly data is one extra field on the request the widget already makes —
`forecast_hours=25`, so "the next day" still reaches the same hour tomorrow.

### Your day

Touch the greeting at the top of the dashboard or the photos, or say "what's
my day" (also "what's on today", "good morning", "brief me"), for the day on
one screen (`showDayBrief`, `lib/dashboard/widgets/day_brief_sheet.dart`):

- **The weather** — now, high and low, when rain is likely for the rest of
  the day (from the first hour at 50% or more to the first below), sunset,
  and the next eight hours.
- **Today** — every timed thing in order with a line at *now*: what is over
  dimmed, the next thing lit. All-day things come first.
- **Tomorrow** — the same, with its forecast on the panel's bar.

Nothing new is fetched for it. `gatherDayBrief` reads what the panel already
holds: the calendar tiles' feeds (`DashboardCalendarWidget.feedsOf`, through
`FeedService`'s cache), reminders, parcels with a day (and any out for
delivery), running timers, each bins tile's next collection ("Bins out
tonight" the day before), and the weather. `DayBrief.gather`
(`lib/dashboard/day_brief.dart`) puts it in order and is pure, so a day can be
tested at any moment.

**Read it to me** says it in a few sentences — the greeting, the weather,
what is still to come today, and tomorrow's first four — through the news
reader's voice (`ArticleReader.say`): the music is paused while it reads and
carries on after, and the reading bar shows it with pause and stop. Asked
for by voice, it opens and reads at once. It closes after three minutes, or
when the reading ends if that is later.

On a console the sheet is there at once and its rows light in steps; on the
other looks it fades in over a blurred panel. With the dashboard's top bar
crowded — music playing and a dozen pages — a console's greeting says only
"Morning" (`LcarsTextBar.short`) rather than "Good …".

### Switching TV inputs

The remote has an **Input** button beside what the television is showing. It
opens every input the set reports, each with what is plugged into it:

- a **green** dot — something connected and on, named where the television
  knows it (over HDMI-CEC);
- **amber** — a device the television remembers but cannot see, usually
  something switched off at the wall;
- **grey** — nothing connected.

The one showing now is highlighted. Pick one and the television switches and
the pop-up closes; left alone, it closes itself after 45 seconds.

It uses the list the television sent when the remote connected, and does
**not** ask again just because the pop-up opened. Asking makes the set run its
pairing check, which flashes a code over whatever is being watched. If there
is no list yet, the pop-up offers to ask once, and says up front that a code
may flash.

The **Show a row of inputs** setting still exists for a tile with room to
spare; the button works on any size of tile.

### The VIDAA client certificate

It needs a client certificate and matching private key at
`assets/certs/vidaa_client.pem` and `assets/certs/vidaa_client.key`. The
television will only accept **the manufacturer's own** client certificate, so
this is not a credential you can generate or rotate — it is the same key on
every VIDAA set, extracted from Hisense's own app.

**The key is not in this repository.** `assets/certs/*.key` is git-ignored:
even a key that isn't secret in any real sense shouldn't be published from
here, and keeping it out means the repo doesn't have to be rewritten again if
that judgement changes. Put your own copy at that path before building.
Without it the widget reports "TV client certificate not set up" rather than
failing later with a TLS handshake error that names the wrong thing.

> Because it can't be rotated, treat it as what it is: a shared manufacturer
> key that grants control of a television on your own network, and nothing
> more. It is not a secret of yours, and losing it costs you nothing that
> keeping it would have protected.

---

## Sharing and encryption

What a phone shares is taken in by the **Phone sharing** add-on (in the
add-ons catalogue), on the app's port for paired devices (`PanelLink`); the
cards it comes up on, and the sealing, are the app's.

There's no relay: the kiosk runs its own small HTTP listener. Getting that
listener reachable from wherever the app is — same Wi-Fi, or the whole internet
— is your own networking concern: a port forward, a reverse proxy, whatever you
already run. The kiosk only needs to know which local port to bind.

### End-to-end encryption

Shares reaching the kiosk from outside pass through whatever proxy you put in
front of it, which terminates TLS and can therefore read every message. TLS
protects the wire and nothing else, so the payload is sealed as well.

The panel holds a long-lived X25519 identity key and publishes the public half
at `GET /pubkey`. To send, the phone generates a **fresh key pair for that one
message**, does X25519 against the panel's key, and derives a one-message key
with HKDF-SHA256. The body is ChaCha20-Poly1305 in 64 KiB chunks, each binding
its index and a final-flag into the AAD, so chunks can't be reordered, dropped,
repeated, or the message truncated.

A new key per message is a stronger reading of "rotate often" than any schedule:
there's no long-lived message key to capture, and taking the panel's identity key
later decrypts nothing sent before it. The identity key rotates weekly on top of
that, keeping the previous one for a further period so a phone that cached the
old key mid-rotation isn't rejected.

**What it deliberately does not do.** It doesn't prove *who* sent a message —
anyone with the public key can seal one, and authorship still rests on the bearer
token. Nor does it protect content from anyone with a shell on the Pi, since the
identity key is a file there. The threat addressed is the path in between, not
the endpoints.

Set `requireEncryption` in `config.json` to reject anything unsealed with a 412,
once every phone is on a version that encrypts.

### Links the other way

**Send to…** on a post, a news story or an open page sends its link to a phone
or a computer. The panel can't reach either, so they ask it: `GET /outbox` on
the same port, with a sender's bearer token, held open for up to 50 seconds
and answered the moment a link is sent. The companion app does this from a
foreground service once "Receive links from the panel" is on; on a computer,
the helper in `companion_pc/` does it and opens each link in the browser.
Computers are the **PC control** add-on's (in the add-ons catalogue): sending
to one, switching it off and waking it. The app keeps what the add-on is made
from, `DeviceChannel` and `ComputerPower`.
What both ends of this must agree on is `packages/homecanvas_link`.

Each device makes its own X25519 key and sends the public half with every
request (`X-Device-Key`, with `X-Device-Name` and `X-Device-Kind` for the
picker). A link is sealed to that key as it is queued — a fresh key pair per
link, HKDF-SHA256 with `homecanvas/link/v1` in the info, ChaCha20-Poly1305 —
so the panel only ever stores and sends it in a form the one device can open,
and nothing in between can read it. The label keeps a link from ever being
taken for a share, or a share for a link. A device's key id is shown on it and
in Settings → Share Inbox, to compare.

`?after=` is the newest link id the device has handled: the panel drops what
it has and sends what it hasn't, so a reply lost on the way is sent again.
What waits goes after a week (`~/.config/homecanvas/outbox.json`); a device
not heard from in a month is no longer offered, nor one whose sender has been
removed. The format is in `lib/services/link_outbox.dart`.

### Parcels

A share whose JSON body is `{"type": "parcel", "content": "<link or number>",
"label": "<what it is>"}` goes on the Parcels tile; so does any `link` or
`text` share that turns out to be a tracking link or number, rather than
popping up as a link or going on the Notes board. `ParcelRef.find` in
`lib/services/parcel_carriers.dart` decides: a link to Royal Mail, Parcelforce,
DPD, Evri, Yodel, DHL, UPS, FedEx, InPost or an Amazon delivery page; a number
in a carrier's own shape (`AB123456789GB`, `1Z…`, Evri's `H…`, `TBA…`); or a
run of digits beside a carrier's name in a few words about a delivery. A
`parcel` share that holds no number at all is refused with a 400.

Without a tracking service a parcel is its name, its carrier and that
carrier's own page, opened on the panel. With one set on the tile —
[17TRACK](https://api.17track.net) or [Ship24](https://docs.ship24.com), each
with the household's own key — `ParcelsService` looks every undelivered parcel
up half-hourly: 17TRACK's number registered once (its quota), Ship24's tracker
made once (its plan's count), then read for nothing. Neither carrier's site is
scraped; their tracking pages are for people. A refused key stops the round
and is not tried again for six hours unless it changes or someone presses
Check now. A parcel seen to go out for delivery, come, wait to be collected, be
missed or go wrong puts up a card (the share card, with its chime, Do Not
Disturb permitting) that opens the parcel. Delivered parcels go after the
tile's "keep" setting; one never delivered stops being looked up after 45 days.

**When it is coming.** A parcel's day and window (`Parcel.expected`, and
`expectedTo` for the end) come from three places, the service's first:

- *What was shared.* `findDeliveryWindow` (`lib/services/parcel_when.dart`)
  reads the words a parcel was shared with — the email or text the link came
  in. Only lines about the delivery count (an email also has the day it was
  ordered and sent), unless the whole share is a line or two. It reads a date
  ("Wednesday 4th November", `03/11/2026`, ISO), a word for the day ("today",
  "tomorrow", "Thursday"), and a window: "between 10:15 and 11:15", "9am-1pm",
  "1-3pm", or an end alone ("by 10pm"). Dates are day first; one more than a
  week gone is next year's.
- *Somebody saying.* When? (on the frame's foot and on the sheet) is a day of
  the coming week and a part of it — morning 8–12, afternoon 12–17, evening
  17–21 — or the carrier's slot to the quarter hour, an hour, two or four
  long. Not known clears it.
- *The service.* A day from 17TRACK or Ship24 replaces one said
  (`Parcel.dueSaid`); the service saying nothing leaves it be.

When a parcel's window opens — or at 08:00 on a day with no time to it — the
panel says so once, on the share card: "Trainers: Due now, until 11:15". The
service's clock ticks every minute for this; parcels are still looked up
half-hourly. A window
already open as it is said, or gone by unseen, is not announced; nor is a
parcel already here. What was last announced is kept in `toldDue`, so a
restart does not say it again. On a page-sized tile the list's column ends in
*the week ahead*: a row a day for seven days (today lit, an overdue parcel
kept on it), then Later and No day yet, each parcel a touch away.

A Parcels tile given a page to itself (at least 1000 wide, 460 high and
wider than tall) lays out as a list beside a frame. Touching a parcel shows
its carrier's page *in* the frame, with Back, Reload and Close page along its
top and the parcel's own buttons along its foot. Flutter has no web view on
Linux, and Firefox cannot be built into another program, so that page is a
real Firefox window (`SideBrowser`, `lib/services/side_browser.dart`) with no
toolbars of its own, laid exactly over the hole the frame leaves for it:

- **Placing it.** Wayland gives a program no say in where its windows go, so
  `SideBrowser` writes a labwc window rule for app_id `homecanvas-side` —
  `MoveTo` and `ResizeTo` for the hole, and `ToggleAlwaysOnTop` — into
  `~/.config/labwc/rc.xml` between `<!-- homecanvas-side -->` markers, and
  sends labwc a SIGHUP. It is rewritten only when the hole moves; the file as
  it was first is kept as `rc.xml.before-homecanvas-side`. Without a user
  `rc.xml` it is created only if labwc runs with `-m` (merging the system's),
  as Raspberry Pi OS starts it.
- **On Hyprland** (`HyprlandWindow`) the same is asked with `hyprctl eval`:
  a window rule for app_id `homecanvas-tile` as it opens, then move, resize
  and raise as the hole moves, without restarting Firefox. Nothing is written
  to its configuration. It floats on the kiosk's workspace rather than being
  pinned, which would put it over every other one, and is hidden by moving it
  to a special workspace, as Hyprland does not minimise. It needs Hyprland's
  Lua configuration.
- **Steering it.** Firefox is started with `--remote-debugging-port 0` and the
  tile's buttons reach it through WebDriver BiDi (`BidiClient`): `navigate`
  for another parcel in the same window, `traverseHistory` for Back,
  `reload`.
- **Keeping up with the tile.** Every 300 ms while it is up, the tile checks
  its hole is on screen, at its own size and not covered — by asking the
  kiosk's own hit testing at the middle and near the corners, which catches a
  dialog, the page overview or a share card alike. If not, the window is
  minimised (`wlrctl toplevel minimize`), and focused back when it is. If the
  hole moves, the rule is rewritten and Firefox restarted there.
- **Closing it.** Only by being closed: Close page, or leaving the tile —
  another dashboard page, another screen — or anything else opening a browser
  window. It has no timeout of its own: touches on the page never reach the
  kiosk, so a timer would close it in the middle of being read.

Every Firefox window the kiosk opens asks sites for their dark look
(`layout.css.prefers-color-scheme.content-override` = 0), so a site that
follows the system's setting shows dark; one with only a switch of its own,
as DPD's, stays as it is. Without labwc or Firefox the frame shows the
parcel's story, and its page opens in a window of its own as before.

### Android apps, and the way back from them

Android apps come from [Waydroid](https://waydro.id) as windows of their own
(app_id `waydroid.<package>`), opened by the Android apps add-on. They cover
the kiosk, which cannot draw over them. `GuestScreen`
(`lib/services/guest_screen.dart`) puts one in front and keeps a **Dashboard**
button above it, half way down the right edge:

- **The button** is `deploy/dashboard_button.py`, a layer-shell surface on the
  overlay layer, which stays above full-screen windows. It prints a line when
  touched and the kiosk does the rest. It ends when its input closes, so never
  outlives the kiosk. Needs GTK 3 and gtk-layer-shell with their Python
  bindings (Raspberry Pi OS: `python3-gi gir1.2-gtk-3.0
  gir1.2-gtklayershell-0.1`; Arch: `python-gobject gtk3 gtk-layer-shell`).
  Without them there is no button, and the log says why.
- **When it shows**: from an app being put in front until the dashboard is
  back, whichever way that came about. On Hyprland it also returns when an
  Android app does. Touching it leaves Android running.
- **On Hyprland** Android apps are sent, full screen, to a workspace called
  `android`. A new window on the kiosk's own takes it out of full screen.
  Android stopping goes back to the kiosk if that workspace is on screen.
- **Elsewhere** windows are found and focused with `wlrctl`.

### Reading notes aloud

Text only. A photo has nothing to read, and a link spoken aloud is a stream of
letters nobody can follow — the chime already says something arrived and the
screen says what it was. A URL inside a note becomes "a link", and anything
past 600 characters is cut short with "and there is more on screen" rather
than trapping you in a recital.

Speech has its own volume, defaulting to **45%** — deliberately below the
chime and the music. A voice at the same level as music is startling in a
quiet room: it arrives unannounced rather than being something you chose to
play. Do Not Disturb silences it along with the chime.

It uses [piper](https://github.com/rhasspy/piper), a neural text-to-speech
engine that runs locally — measured on this Pi 5 at a real-time factor of
about 0.16, so a sentence is synthesised in roughly a sixth of the time it
takes to say. Local rather than a cloud voice for the same reason as
everything else here: a note somebody shares to this panel is private, and
reading it out should not mean sending it anywhere.

Text is handed to piper on its standard input, never as a command-line
argument, so nothing in a note can become part of a command.

### Recipes

A link shared from the phone is looked at as its card appears
(`Kitchen.recipeAt`, `lib/services/kitchen.dart`): the page is fetched once,
with a browser's user agent, and searched for schema.org `Recipe` data in a
JSON-LD script — on its own, in a list, or in an `@graph` among the page's
other things (`Recipe.fromHtml`, `lib/services/recipe.dart`). Nearly every
recipe site publishes one for search engines. When there is one the card
says *Recipe shared* and the dish, and a touch opens `CookScreen`
(`lib/screens/cook_screen.dart`) instead of the browser. A site that turns
the panel's request away opens as a link, as before.

What is read, and how:

- **The method** may be one string with a line to a step, "1. … 2. …" run
  together, a list of strings, or `HowToStep`s in named `HowToSection`s. A
  short version given before the full one ("Abbreviated Recipe") is dropped;
  a step that starts with its own title, "Brown the chicken - Heat…", has it
  taken off as a heading.
- **Ingredients** are tidied of what recipe plugins leave in them — "(Note
  1)", doubled brackets, "(, sliced)" — and read for an amount, a measure
  and a name (`Ingredient.parse`): "2 1/2 cups", "½ tsp", "2-3", "400g /
  14oz", "For the drizzle: 175g sugar". Scaled, grams and millilitres round
  as a cook would (455g, not 454.5), spoons and cups come out in the
  fractions they come in (1½, ¾), "1 egg" becomes "2 eggs", and amounts in
  brackets follow unless they are *each*.
- **Amounts in the method** with a measure — "100g", "2 tbsp" — are scaled
  and marked; counts ("2 eggs"), lengths ("a 20cm tin") and temperatures
  are not (`stepPieces`).
- **Times** in a step — "5-6 minutes", "1½ hours", "half an hour", "1 hour
  20 minutes" — become touchable chips (`StepTime.find`). A range starts at
  its shorter end. Each is named for the cooking word before it in its
  sentence, so the timer is *Simmer* or *Bake*, and it is an ordinary
  kitchen timer (`TimerService`): it carries on, and rings and speaks, after
  the recipe is closed.
- **The ingredients a step uses** are those with a word of their name in it,
  plural or not; words that only say what kind ("baking", "dry") do not
  count on their own.

While a `CookScreen` is the top route it sets `Kitchen.listening`, which
`runVoiceCommand` asks before `VoiceCommands`. `CookCommands.parse`
(`lib/services/cook_voice.dart`, pure) answers for anything about the
cooking and null for anything else, which then goes on as usual. Steps and
answers are spoken through a `PiperSpeechOutput` of the kitchen's own, a
sentence or two at a time so the first words come quickly, at the speech
volume and not at all under Do Not Disturb; a new step cuts the last one
off. The screen is counted as in use every 50 seconds while a recipe is
open.

Every recipe opened is kept in `~/.config/homecanvas/recipes.json` (mode
600, the latest first, at most 60) with the step it was left at and for how
many: opened again within 18 hours, it comes back there. Saved, a recipe
needs neither the site nor the network. The Meal plan tile opens tonight's
dinner when a kept recipe has every word of its name, and the recipe book
otherwise; `POST /cook?url=` on the control endpoint opens any page's
recipe.

---

## The camera

The picture comes over **RTSP (H.264)**, not MJPEG, which costs an absurd
180 Mbit/s by comparison. RTSP also carries the sensor's rotation, so the image
arrives the right way up whichever way the phone is lying — this is why the
earlier android-ip-camera approach could not be made to work.

Worth knowing if you change this code:

- The Pi 5 has **no hardware H.264 decoder**, so this is software decode.
  `hwdec=no` is set explicitly, because
  `VideoControllerConfiguration(enableHardwareAcceleration: false)` does not
  reach libmpv.
- **libmpv tolerates exactly one `Player`.** A second never opens, and
  dispose-then-recreate hangs. Full screen borrows the overlay's player rather
  than making its own.
- `VideoController.platform.future` must be awaited before `player.open()`.
- Retry only on a real player error or completion event. Judging liveness by
  `player.stream.width` looks reasonable and is wrong — the width never arrives
  for a stream that is working fine, so the retry loop tears down a good stream.

---

## The screen

### Touch wakes it

**Touch wakes it, which is why "off" dims rather than powers down.** Cutting the
DSI output also cuts power to the touch controller, so the panel stops reporting
touches and nothing in software can wake it. Measured on this display: 13 touch
events with the output on, none at all with it off.

So `/screen/off` sets the backlight to zero and leaves the output powered, and
`screen_control.py` watches the touchscreen to turn it back up.
`/screen/off?deep=1` still powers the output right down, for when the saving
matters more than waking it by hand.

Devices to watch come from `/proc/bus/input/devices` — anything with a `mouse`
handler. Keyboard-style devices are deliberately excluded: the paired phone's
AVRCP media keys appear as one, and a track change shouldn't wake the screen.
Reading the touchscreen needs membership of the `input` group.

Power changes and wakes are recorded in
`~/.cache/homecanvas/screen_control.log`, which is the quickest way to tell
whether a touch was seen at all.

### Touching it awake

"Off" is the backlight at zero, not the panel powered down — cut the DSI output
and the touch controller loses power with it, and nothing but Alexa can bring
the screen back. So the panel keeps reporting touches while it is dark, which
used to mean the touch that woke it also landed on whatever was underneath: the
TV remote's power button, a headline, a link.

Now `screen_control.py` takes the touchscreen for itself while the screen is
off (Linux's `EVIOCGRAB`), so touches reach it and nothing else. The first one
wakes the screen, and the device is held until that finger lifts, so the whole
touch is swallowed. The next touch is an ordinary one. It is done below the
compositor, so it covers every window — the kiosk, the TV remote app and any
browser open on top.

Two things it is careful about:

- **It never grabs mid-touch.** A grab taken while a finger is down would hide
  the lift from the compositor, leaving the app holding a touch that never
  ends. It waits for the panel to be still first.
- **It does not hold on for ever** if a lift is never reported: three seconds
  with no input at all and the device is given back.

The logic is tested on its own, without a panel:

```bash
python3 -m unittest deploy/test_screen_control.py
```

### Indoor sensor, and Bluetooth

**The kiosk doesn't scan for it.** Home Assistant already watches the same sensor
full-time via `govee_ble`, so the kiosk reads the value from its REST API
instead. Two things scanning the same air gained nothing, and BLE scanning on the
Pi's built-in radio makes Bluetooth audio stutter, because that radio shares one
antenna with A2DP.

The 24-hour chart comes from Home Assistant's history API, thinned to roughly one
point per ten minutes so the chart doesn't try to draw thousands of segments.

**If you want Bluetooth audio and BLE sensing at once, use two radios.** A USB
BLE dongle removes the contention entirely: leave the built-in `hci0` for audio
and give Home Assistant the dongle. Disable the Bluetooth config entry for the
built-in adapter, or it will scan on both. BlueZ only powers extra controllers at
boot when `AutoEnable=true` is set in `/etc/bluetooth/main.conf`.

### The rename

The project was ImmichKioskPi until September 2026. `AppPaths`
(`lib/app_paths.dart`) moves `~/.config/immich_kiosk_pi` and
`~/.cache/immich_kiosk_pi` to their new names before anything reads them,
leaving a link behind. If the new folder is already there (the screen
controller can write its log a moment first), whatever it lacks is moved
across instead and nothing is overwritten. Two values keep the old name on
purpose: the share encryption's HKDF label, which phones already running the
companion app compute too, and the image cache's index key, so the cache
moves rather than starting again.

### Burn-in

The weather and now-playing panels are the only things that stay put on an
always-on display, so they drift continuously within a 24px radius, tracing a
slow Lissajous path (17- and 23-minute periods on the two axes, recomputed every
20 seconds — about two pixels a step, below the threshold of notice).

The panels' margin is deliberately larger than the drift amplitude: a panel
clamped against a screen edge would sit still there, which is the problem this is
meant to solve. See `lib/widgets/burn_in_drift.dart`.

---

## One look throughout

Every screen shares one set of parts, in `lib/widgets/glass.dart`, so they
cannot drift apart:

- **`ScreenHeader`** — the top bar: a round glass back button, a large title
  and the line under it, and the screen's controls gathered into one frosted
  pill on the right (or a single white pill button, such as Slideshow).
- **`ModernScaffold`** — the near-black background with a soft glow of the
  accent from the top left, and the safe area.
- **`GlassSection`** — a titled group of rows on a glass card, as in Settings.

The albums, Settings, the Locked Folder, PIN entry, About and the Immich
connection all use them.

**The dashboard** matches through its **Glass** theme — the same background,
glow and accent (the accent is taken from the app's own colour scheme, and a
test fails if the two ever differ) — and the same top bar, drawn in whichever
theme is chosen so it still reads under a light one such as Paper. The top bar
has a switch in the editor; off, the widgets get the whole panel and a floating
glass back button returns. A theme can carry a `glow` colour of its own in its
JSON to get the same effect.

### The control bar, from the TV remote too

The pill at the top right of the photos and the dashboard — Photos, Dashboard,
TV remote, then Locked Folder, camera, the notifications switch, Refresh and
Settings — is one widget, `ModuleBar`, with the screen you are on lit.

The TV remote app carries the same bar. It is a separate program, so its
buttons cannot reach into the kiosk directly; the kiosk listens for them on a
small control endpoint instead, **on the loopback address only**:

| Request | Does |
|---|---|
| `GET /state` | which buttons would work: dashboard on, Locked Folder available, camera set up, notifications muted |
| `POST /open/photos`, `/open/dashboard`, `/open/settings`, `/open/locked-folder` | opens that place, as the kiosk's own button would |
| `POST /camera` | shows or hides the camera |
| `POST /dnd?muted=true` | sets the notifications switch |
| `POST /cook?url=https://…` | opens the recipe on that page to cook from — see [Recipes](#recipes) |

on `127.0.0.1:8766`, one up from `screen_control.py`'s 8765. Nothing on the
network can reach it — a request to the Pi's own LAN address is refused — and
it only opens what the kiosk's buttons open; the Locked Folder still asks for
its PIN. The remote asks for `/state` every few seconds and shows only what
the kiosk says would work; while the kiosk is not running it shows only its
own buttons. After a command it brings the kiosk's window forward.

---

## Talking to other things

### Immich

Optional, for the photos, the albums and the widgets that show them. Immich
v3 REST API, authenticated with the `x-api-key` header:

| Purpose | Endpoint |
|---|---|
| Album list | `GET /api/albums` |
| Album contents | `POST /api/search/metadata` with `albumIds` |
| Thumbnail / preview | `GET /api/assets/{id}/thumbnail?size=thumbnail\|preview` |
| Full image | `GET /api/assets/{id}/original` |
| Video stream | `GET /api/assets/{id}/video/playback` |
| Random photos | `POST /api/search/random` |
| On this day | `GET /api/memories?for=YYYY-MM-DD` — a date only; a full timestamp is refused |
| Library in numbers | `GET /api/server/statistics` |
| Server version | `GET /api/server/version` |
| People and birthdays | `GET /api/people`, `GET /api/people/{id}/thumbnail` |

The Locked Folder additionally uses `POST /api/auth/login`,
`POST /api/auth/session/unlock`, then `POST /api/search/metadata` with
`visibility: locked`, and `POST /api/auth/session/lock` on exit — these need a
session token rather than an API key.

### Everything else

| Service | Used by | Notes |
|---|---|---|
| [Open-Meteo](https://open-meteo.com) | Weather, Air & pollen, Rain soon | No key. Rain soon uses the 15-minute forecast. |
| [Carbon Intensity API](https://carbonintensity.org.uk) | Grid carbon | National Grid ESO. The region comes from the postcode's outward code — only that half is sent. |
| [Realtime Trains](https://api-portal.rtt.io) | Train departures | The current API at `data.rtt.io`. A token may be a long-life access token or a refresh token, swapped for an access token as needed. |
| [Govee](https://developer.govee.com) | Lights | On the LAN: discovery by multicast to 239.255.255.250:4001, replies on 4002, commands to 4003. Otherwise the cloud API with a key. |
| [Wikimedia](https://api.wikimedia.org) | In history | Wikipedia's "on this day" feed. |
| [gov.uk](https://www.gov.uk/bank-holidays.json) | Countdowns | Bank holidays for each UK nation. |
| [GitHub](https://docs.github.com/rest/releases) | Updates | Immich's latest release, compared with your server's version. |
| [Glances](https://github.com/nicolargo/glances) | Servers | The v4 web API (`/api/4/…`), with v3 as a fallback; the `smart` plugin for disk health. |
| UniFi Network | the Network widgets | The console's integration API with an `X-API-KEY`. |
| Home Assistant | Home Assistant, Updates, the indoor sensor | REST API with a long-lived token. |
| Art Matrix | Voice, routines | On the LAN, no auth: `POST /display?on=1` or `on=0`, and `POST /display?brightness=N&on=1` (1–100, kept by the display), each answered with `{"on": …, "brightness": …}`; `POST /sound?mute=1` or `mute=0` (back to the volume it had), answered with `{"muted": …, "volume": …}`. Done only when the answer says what was asked, read as JSON whatever its content type; a 4xx is refused, which is what firmware from before `/sound` gives it (404). The name (`arty.local`, by mDNS) is looked up each time, IPv4 only, and used only if every address is on the home network; the request goes to the address found. 3 s to connect, 5 s for the answer. |
| iTunes Search API | Bluetooth artwork | By artist and track, which matches far more reliably than album. |
| [LRCLIB](https://lrclib.net) | Lyrics in the full player | `/api/get` by artist, title, album and length, then `/api/search`. No key. |

**Disk health** is derived from Glances' SMART attributes: *failing* if any
normalised value is at or below its threshold or the drive reports a failure;
*warning* for reallocated, pending or uncorrectable sectors. Glances sends the
values as padded strings (`"074"`), so they are parsed rather than trusted as
numbers.

**Certificates** are read with a TLS handshake and nothing more; an untrusted
certificate is read and reported as untrusted, never used.

---

## Development

Built on the Pi (it's an arm64 Linux target), but the source can live elsewhere
and sync over:

```bash
scripts/sync.sh        # copy source to the Pi
scripts/run.sh         # sync, build release, restart the kiosk
scripts/run.sh debug   # sync, then flutter run with hot reload
scripts/shot.sh        # screenshot the Pi's display to a PNG
```

Everything is configured through `scripts/local.env`, or by overriding `PI_HOST`
/ `PI_DIR` as environment variables.

The window is fullscreen and borderless by default. Set
`HOMECANVAS_WINDOWED=1` to run it in a normal window while debugging.

**Tests.** `flutter test` runs the lot, including the size sweeps; the screen
service's own tests are `python3 -m unittest deploy/test_screen_control.py`.

### Debug launch hooks

Environment variables that boot straight into one screen — handy for capturing
screenshots or testing a screen in isolation. Inert unless set.

| Variable | Opens |
|---|---|
| `HOMECANVAS_TEST_GALLERY=<albumId>` | the photo viewer (`HOMECANVAS_TEST_GALLERY_INDEX` picks the photo) |
| `HOMECANVAS_TEST_SLIDESHOW=<albumId>` | the slideshow |
| `HOMECANVAS_TEST_VIDEO=<assetId>` | the video player |
| `HOMECANVAS_TEST_LOCKED=<pin>` | the Locked Folder, unlocked |
| `HOMECANVAS_TEST_LOCKED_VIDEO=<pin>` | the first locked video |
| `HOMECANVAS_TEST_ABOUT=1` | the About screen |
| `HOMECANVAS_TEST_SETTINGS=1` | the Settings screen |
| `HOMECANVAS_TEST_NOWPLAYING=1` | the now-playing panel on a blank background |
| `HOMECANVAS_TEST_DASHBOARD=<page>` | the dashboard, opened at that page |
| `HOMECANVAS_TEST_POPUP=forecast` or `inputs` | with the above, opens the full forecast or the TV inputs over the dashboard |
| `HOMECANVAS_TEST_OVERVIEW=1` or `tour` | with the dashboard, every page at once a few seconds in; `tour` first visits each page for long enough to picture it |
| `HOMECANVAS_TEST_PLAYER=small` or `full` | the player shrunk, or the full player opened as soon as music is playing |
| `HOMECANVAS_TEST_TRACK=artist\|title\|album\|seconds\|from` | a phone that isn't there playing that song, from `from` seconds in — with `HOMECANVAS_TEST_PLAYER=full`, the full player and its lyrics on any machine. Several songs, split by `;`, play in turn |
| `HOMECANVAS_TEST_THEME=<id>` | the whole kiosk in that theme, without saving it |
| `HOMECANVAS_TEST_WEATHER=expanded` | with the slideshow, the weather panel opened |

They are read at start-up, so with the service running they are set with
`systemctl --user set-environment`, followed by a restart — and cleared
afterwards with `unset-environment`.

### Project layout

```
lib/
  main.dart                    # app entry, providers, root routing
  theme.dart                   # dark, touch-first theme; the emoji fallback
  config/app_config.dart       # settings model
  models/immich_models.dart    # Album, Asset
  dashboard/
    widget_registry.dart       # DashboardWidgetType, options, groups
    dashboard_model.dart       # the saved dashboard: widgets, pages, look
    schedule.dart              # hours for pages and widgets
    smart_slot.dart            # several widgets in one place, and which shows
    page_overview.dart         # every page at once, to choose from
    tile_renderer.dart         # draws a widget off-screen for the editor
    photo_backdrop.dart        # photos behind the dashboard
    widgets/                   # one file per widget, plus fit helpers
  services/
    config_service.dart        # reads/writes config.json
    immich_service.dart        # Immich REST client + response caching
    dashboard_service.dart     # the editor's web server
    now_playing_service.dart   # BlueZ AVRCP over D-Bus + artwork lookup
    lyrics.dart                # LRCLIB lookup, LRC parsing
    spotify_service.dart       # Web API control, OAuth PKCE
    share_inbox_service.dart   # the HTTP listener for shares
    sealed_share.dart          # X25519 + ChaCha20-Poly1305, key rotation
    tv_service.dart            # Hisense VIDAA over MQTT
    art_matrix_service.dart    # the Art Matrix LED display and its sound, over HTTP
    …                          # and one service per outside source:
                               # weather, trains, carbon, Govee, UniFi,
                               # Glances, Home Assistant, notes, chores…
  screens/                     # home, album, gallery, video, slideshow,
                               # dashboard, settings, about, viewers
  widgets/                     # the glass parts, overlays, module bar
assets/dashboard/              # editor.html, notes.html, list.html
deploy/                        # systemd units, labwc config, screen control
companion_app/                 # the Android share app
test/                          # widget, logic and size-sweep tests
```

---

## Known gaps

Things known to be missing, not yet fixed:

- **Night hours for the screen.** The backlight stays at full brightness
  whenever the dashboard is up, which is likely the biggest power draw left.
- **UniFi certificate check.** With self-signed certificates allowed, any
  certificate from the configured host is accepted, so someone on the
  network could read the API key. The safe fix is to check it against the
  console's `ui.direct` name.
- **Home Assistant fetch.** It downloads every entity's state, not just the
  ones the tiles show.
- **Share uploads** have no size limit, and there's no cap on how many can
  wait unopened.

---

## Third-party libraries

The same list is on the device under **Settings → System → About**, so attribution travels
with the app rather than living only here.

Built with [Flutter](https://flutter.dev) (BSD-3-Clause,
[source](https://github.com/flutter/flutter)).

### Dart packages

| Package | Used for | Licence |
|---|---|---|
| [provider](https://pub.dev/packages/provider) · [src](https://github.com/rrousselGit/provider) | State management / dependency injection | MIT |
| [dio](https://pub.dev/packages/dio) · [src](https://github.com/cfug/dio) | HTTP client for the Immich and weather APIs | MIT |
| [cached_network_image](https://pub.dev/packages/cached_network_image) · [src](https://github.com/Baseflow/flutter_cached_network_image) | Images with auth headers and caching | MIT |
| [flutter_cache_manager](https://pub.dev/packages/flutter_cache_manager) · [src](https://github.com/Baseflow/flutter_cache_manager) | On-disk cache, relocated to the NVMe | MIT |
| [file](https://pub.dev/packages/file) · [src](https://github.com/google/file.dart) | Filesystem abstraction for the custom cache | MIT |
| [media_kit](https://pub.dev/packages/media_kit) · [src](https://github.com/media-kit/media-kit) | Video playback and speed control | MIT |
| [media_kit_video](https://pub.dev/packages/media_kit_video) | Video render surface | MIT |
| [media_kit_libs_video](https://pub.dev/packages/media_kit_libs_video) | Native video dependencies | MIT |
| [dbus](https://pub.dev/packages/dbus) · [src](https://github.com/canonical/dbus.dart) | Talks to BlueZ for phone media metadata | MPL-2.0 |
| [cryptography](https://pub.dev/packages/cryptography) | X25519, HKDF and ChaCha20-Poly1305 for encrypted shares | Apache-2.0 |
| [crypto](https://pub.dev/packages/crypto) · [src](https://github.com/dart-lang/tools) | SHA-256 for the Spotify OAuth PKCE code challenge and key ids | BSD-3-Clause |
| [path](https://pub.dev/packages/path) · [src](https://github.com/dart-lang/path) | Path joining for cache locations | BSD-3-Clause |
| [xml](https://pub.dev/packages/xml) · [src](https://github.com/renggli/dart-xml) | Reads RSS and Atom news feeds | MIT |
| [html](https://pub.dev/packages/html) · [src](https://github.com/dart-lang/tools) | Takes an article out of its page, to read it aloud | MIT |
| [mqtt_client](https://pub.dev/packages/mqtt_client) · [src](https://github.com/shamblett/mqtt_client) | Talks to Hisense VIDAA televisions | MIT |
| [flutter_lints](https://pub.dev/packages/flutter_lints) (dev) | Lint rules | BSD-3-Clause |

### System libraries

| Library | Used for | Licence |
|---|---|---|
| [mpv / libmpv](https://mpv.io) · [source](https://github.com/mpv-player/mpv) | Video decoding behind media_kit | LGPL-2.1+ ([details](https://github.com/mpv-player/mpv/blob/master/Copyright)) |
| [BlueZ](http://www.bluez.org) · [source](https://github.com/bluez/bluez) | Bluetooth stack — AVRCP metadata and control | GPL-2.0+ / LGPL-2.1+ |
| [librespot](https://github.com/librespot-org/librespot) | Spotify Connect device ("Kiosk") | MIT |
| [Firefox](https://www.mozilla.org/firefox/) | Shared links and articles, and the Spotify login | MPL-2.0 |
| [labwc](https://labwc.github.io) | The Wayland compositor the kiosk runs under | GPL-2.0 |
| [wlrctl](https://git.sr.ht/~brocellous/wlrctl) | Focusing windows for the TV Remote button | MIT |
| [GTK 3](https://www.gtk.org) | Flutter's Linux embedder window | LGPL-2.1+ |
| [gtk-layer-shell](https://github.com/wmww/gtk-layer-shell) | The Dashboard button over Android apps | LGPL-3.0+ / MIT |
| [tinyasr](https://github.com/dkaraush/tinyasr) | Hears what is said to voice control; its library is in `deploy/tinyasr` | Apache-2.0 |

### Fonts

The dashboard's twenty-one fonts are all under the
[SIL Open Font Licence 1.1](https://scripts.sil.org/OFL), listed with their
designers on the About screen.

### Services

| Service | Used for | Terms |
|---|---|---|
| [Immich](https://immich.app) · [src](https://github.com/immich-app/immich) | Your own photo server, for the photos and albums, if you connect one | AGPL-3.0 |
| [Open-Meteo](https://open-meteo.com) | Weather forecast — no API key required | Free for non-commercial use, [CC BY 4.0](https://open-meteo.com/en/license) |
| [iTunes Search API](https://performance-partners.apple.com/search-api) | Album artwork lookup | Free, no key · Apple terms |
| [LRCLIB](https://lrclib.net) · [src](https://github.com/tranxuanthang/lrclib) | Song lyrics, timed to the line | Free, no key |
| [Spotify Web API](https://developer.spotify.com/documentation/web-api) | Playback control, liked songs and playlists | Requires your own free Developer app + Premium |
| [BBC News](https://www.bbc.co.uk/news) | The headlines, asked for by voice with no News tile set up | Free feed, BBC terms |
| [postcodes.io](https://postcodes.io) · [src](https://github.com/ideal-postcodes/postcodes.io) | UK postcode → coordinates | MIT, data under [OGL](https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/) |
| [IP Webcam](https://play.google.com/store/apps/details?id=com.pas.webcam) | The phone-as-camera stream and its control API | Free / paid app, third-party |
| [Carbon Intensity API](https://carbonintensity.org.uk) | Grid carbon | Free, CC BY 4.0 |
| [Realtime Trains](https://www.realtimetrains.co.uk) | Train departures | Free token; RTT's terms |
| [Wikimedia](https://api.wikimedia.org) | On this day in history | CC BY-SA |
| [Glances](https://github.com/nicolargo/glances) | Servers | LGPL-3.0, runs on your own machines |
| [piper](https://github.com/rhasspy/piper) | Reading aloud | MIT, runs on the Pi |

---

## Credits and sources

Almost all of the code here was written for this project, but these parts come
from, or are adapted from, elsewhere:

- **Flutter project scaffolding** — `linux/runner/*`, `.metadata`,
  `analysis_options.yaml` and the initial `main.dart` were generated by
  `flutter create` and then modified (notably `my_application.cc`, changed to
  start fullscreen and borderless). Flutter SDK, BSD-3-Clause.
- **`_NvmeFileSystem`** in `lib/services/media_cache.dart` is modelled on
  [`IOFileSystem`](https://github.com/Baseflow/flutter_cache_manager/blob/develop/lib/src/storage/file_system/file_system_io.dart)
  from flutter_cache_manager (MIT), changed to store files under a fixed
  directory instead of the system temp directory.
- **Weather code descriptions and icon mapping** in
  `lib/services/weather_service.dart` and `lib/widgets/weather_overlay.dart`
  follow the WMO weather-code table as published in the
  [Open-Meteo API docs](https://open-meteo.com/en/docs).
- **Immich API usage** was derived from the
  [Immich API documentation](https://immich.app/docs/api) together with probing a
  live v3 server — in particular that album contents come from
  `POST /api/search/metadata`, and that the Locked Folder needs a session token
  rather than an API key.
- **Bluetooth now-playing** uses BlueZ's AVRCP support over D-Bus
  ([`org.bluez.MediaPlayer1`](https://github.com/bluez/bluez/blob/master/doc/org.bluez.MediaPlayer.rst))
  for metadata and transport control. Album art is not part of AVRCP, so it is
  resolved separately from the iTunes Search API by artist + track title.
- **The sealed-share format** follows the standard sealed-box construction
  (ephemeral X25519 → HKDF → AEAD) as described in the
  [libsodium documentation](https://doc.libsodium.org/public-key_cryptography/sealed_boxes),
  implemented here over the `cryptography` package rather than copied.
- **Material Design icons** ship with Flutter (Apache-2.0).

No code was copied from Stack Overflow, blog posts or other projects.

---

## Licence

[MIT](LICENSE) — do what you like with it, no warranty.
