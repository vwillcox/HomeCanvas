# HomeCanvas

> **This is the `testing` branch, test build 2.2.0-h:** see
> [what's changed](WHATS-CHANGED.md). It's unstable; for the stable
> version, use [`main`](https://github.com/vwillcox/HomeCanvas).

**Turn a Raspberry Pi and a touchscreen into a wall or desktop display for
your home:** a dashboard you arrange from your phone, a speaker for Spotify
and, if you use [Immich](https://immich.app), a photo frame for your own
library.

Website: [gethomecanvas.com](https://gethomecanvas.com)

| Dashboard | Photo frame |
|---|---|
| ![The dashboard: clock, weather, TV remote, now playing and the news](docs/screenshots/dashboard.jpg) | ![The slideshow, with the weather and what's playing in the corners](docs/screenshots/slideshow.jpg) |

Install on the Pi with one command. It walks you through the rest:

```bash
curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/main/install.sh | bash
```

Private by design: no account and no cloud of ours, and your photos, if you
show them, stay on your own Immich server. ([What it does talk to](#privacy).)
An open-source, self-hosted alternative to DAKboard, Skylight and other smart
photo frames.

---

It boots straight into a fullscreen kiosk (no desktop, no mouse, no keyboard)
and opens on a dashboard of nearly forty widgets that you arrange from a
browser: clock, weather, calendar, news, trains, bins, chores, your network
and your servers. It doubles as a speaker (Bluetooth or Spotify Connect) and
takes photos and notes shared from a phone. Connect an Immich server and it
browses your albums too: pinch to zoom photos, play videos, run a slideshow.
It comes in [fourteen languages](#features), from Welsh and Irish to Polish
and Swedish.

Built with Flutter as a native Linux app, so it stays smooth on a Pi.

| | |
|---|---|
| **[Wiki](https://github.com/vwillcox/HomeCanvas/wiki)** | Start here: installing, what hardware you need, using it, every widget, the FAQ and troubleshooting. Questions go in [Discussions](https://github.com/vwillcox/HomeCanvas/discussions). |
| **[INSTALL.md](INSTALL.md)** | Setting it up: the hardware, the install, and every optional feature — Spotify, Bluetooth, the camera, the share inbox, the dashboard's widgets, turning the screen off with Alexa. Troubleshooting too. |
| **[VOICE.md](VOICE.md)** | Voice control: "hey canvas", heard and understood on the Pi — installing it, every command, and asking Home Assistant. |
| **[THEMES.md](THEMES.md)** | The seventeen themes, each shown on the real panel, and how to make your own. |
| **[TECHNICAL.md](TECHNICAL.md)** | How it works: the dashboard's widget registry and editor, the encryption, the visualiser, the APIs it talks to, the project layout, debug hooks and the libraries it is built on. |

---

## Screenshots

### The dashboard

![The dashboard: clock, weather, TV remote, now playing and the news](docs/screenshots/dashboard.jpg)

A 12×8 grid of widgets in pages that turn themselves — or hold, with the pause
beside the page dots. Play and pause are in the top bar on every page whenever
something is playing. Pages can have hours of their own: a morning page from
six till nine, a night page after ten.

![The weather tile brought close: it fills the screen over the blurred dashboard](docs/screenshots/dashboard-closer.jpg)

Hold any tile to bring it close. It lifts out of the grid and fills the
screen, larger and with room for more — a dozen headlines rather than five —
so it reads from across the room. Without getting up: *"hey canvas, bring
the news closer"*. Back, or a tap on the dashboard around it, puts it back in
its place; left alone, it goes back by itself.

| All pages | All pages, LCARS |
|---|---|
| ![Every page of the dashboard at once, each a picture of how it last looked, with its name underneath](docs/screenshots/dashboard-all-pages.jpg) | ![The same on the LCARS console: each page in a panel of its own colour, its name and number on the bar](docs/screenshots/dashboard-all-pages-lcars.jpg) |

Pinch the dashboard, or touch Dashboard in the top bar — already lit, since
you're on it — and it steps back to show every page at once: the page you were
on shrinks into its place among the others, each a picture of how it looked
when it last came round, named — or, for a page you never named, called after
what's on it. Touch one and it grows back out to fill the screen. From the
sofa: *"hey canvas, show me all the pages"*.

| Home lab | Network |
|---|---|
| ![Servers, services, notes, sun and moon, certificates, updates and a memory](docs/screenshots/dashboard-homelab.jpg) | ![UniFi network health, clients, devices, throughput and speed tests](docs/screenshots/dashboard-network.jpg) |
| This Pi and the NAS with disk health from SMART, services, certificates, updates, notes and a memory from this day. | UniFi health, who's on the network, the router and switches, and two speed tests: to the internet, and across your own wiring. |

| Around the house | Calendar and photos |
|---|---|
| ![Grid carbon, on this day in history, train departures and chores](docs/screenshots/dashboard-around-the-house.jpg) | ![A month calendar beside a photo](docs/screenshots/dashboard-calendar.jpg) |
| How clean the electricity is, the next trains, a chores chart with stars, and something from history. | Your calendars and a photo from Immich. |

| The full forecast | Switching TV inputs |
|---|---|
| ![The full forecast](docs/screenshots/forecast.jpg) | ![The TV inputs](docs/screenshots/tv-inputs.jpg) |
| Tap the weather: now, the next 24 hours as a curve, and the week on one scale. | The TV remote's Input button: every input, and what is plugged into each. |

![The Omarchy hotkeys cheat sheet](docs/screenshots/dashboard-omarchy.jpg)

A page of its own for the Omarchy keyboard shortcuts.

### Photos

With an Immich server connected:

| The albums | An album |
|---|---|
| ![The albums: covers in a grid](docs/screenshots/home.jpg) | ![An album's photo wall](docs/screenshots/album.jpg) |
| The Photo albums add-on — a tile on the dashboard, or the whole browser full screen. (Pictured before 2.0, when the albums were the first screen.) | A photo wall with headings that follow the photos rather than the calendar. |

| Photo viewer | Slideshow |
|---|---|
| ![The photo viewer](docs/screenshots/photo-viewer.jpg) | ![The slideshow with the weather and now playing](docs/screenshots/slideshow.jpg) |
| Pinch, double-tap or the +/− buttons to zoom; swipe for the next. | Photo-frame mode: the weather and what's playing in the corners, drifting slowly so nothing burns in. |

![The weather panel expanded over the slideshow](docs/screenshots/weather.jpg)

Tap the weather in the corner for a fortnight's forecast.

![Slideshow animation](docs/screenshots/05-slideshow-animation.gif)

Ken Burns pan with a cross-fade between slides *(also as
[MP4](docs/screenshots/05-slideshow-animation.mp4))*.

### Now playing

![The full-screen player](docs/screenshots/now-playing.jpg)

When music is playing the player takes over the screen, with the album art
blurred behind, a visualiser of what is actually coming out of the speaker, and
controls sized for a thumb — like, shuffle, repeat and add-to-playlist included.
Shrink it and it tucks into the dashboard's top bar, or into the Now playing
tile.

| Sing along | On a console |
|---|---|
| ![The player with the song's words beside the cover, the line being sung lit](docs/screenshots/now-playing-lyrics.jpg) | ![The same in LCARS: each line's time on a block down the side](docs/screenshots/now-playing-lyrics-lcars.jpg) |

And it sings along. The song's words sit beside the cover, the line being
sung lit and held at the same height as the song goes on — big enough to
read from across the room. Through an intro or a solo the break fills as it
passes, so the next line never catches you out. Touch a line and the song
goes there (with Spotify); drag to read ahead. In LCARS each line's time is
on a block down the side, a colour to a verse, lit as it is sung. The words
come from [LRCLIB](https://lrclib.net), free and open; an instrumental says
so, and the Lyrics button on the player turns them off.

### Cooking

| A step at a time | On a console |
|---|---|
| ![A recipe open to cook from: the ingredients scaled for 24, the flour lit, and the step in large type with a bake timer counting down inside it](docs/screenshots/cook.jpg) | ![The same in LCARS: a block down the side for each step, the step being cooked lit](docs/screenshots/cook-lcars.jpg) |

Share a recipe from your phone and the panel opens it to cook from — the
method a step at a time, in type you can read from the hob, and none of the
life story above it. The ingredients the step uses are lit in the list beside
it; touch each one as it comes out of the cupboard. Every time in a step is a
timer to touch: *"bake for 30–35 minutes"* starts a Bake timer that counts
down right there in the sentence. Cooking for more, or fewer? Change the
number and every amount follows, the ones in the method too.

And with your hands in the dough: *"hey canvas, next"*, *"go back"*, *"how
much flour?"*, *"start the timer"*, *"make it for six"*. Everything you cook
is kept, so *"let's cook the traybake"* finds it again next week — or touch
tonight's dinner on the Meal plan tile. It reads the recipe the page
publishes for search engines, which nearly every recipe site and blog does;
a page without one opens as a link.

### Themes

[![The themes](docs/screenshots/themes/all.jpg)](THEMES.md)

Seventeen themes, dark and light, glassy, glossy and flat, and one a starship's console, and each one dresses
the whole kiosk: the photo browser, the music player and Settings as well as
the dashboard. **[THEMES.md](THEMES.md)** shows each one full size.

| LCARS | The Home Assistant bridge |
|---|---|
| ![The dashboard in the LCARS theme](docs/screenshots/themes/lcars.jpg) | ![The Home Assistant bridge in LCARS](docs/screenshots/themes/lcars/bridge.jpg) |
| A starship's console: bars swept round every panel, block buttons, and frames that step into place. | The house as a console: rooms down the side, a switch for each light. |

### Arranged from a browser

![The dashboard editor in a browser](docs/screenshots/editor.jpg)

The editor runs on the panel and opens in any browser on your network, signed
in once with a code the panel shows on its own screen. The
previews are the panel's own drawing of each widget, so what you lay out is
what you get. Widgets come in folding groups, with a search box above them
that finds one by name (**/** jumps to it from anywhere in the editor, and
Enter adds the best match); drag to place and resize, reorder pages by
dragging their tabs.

Updates are there too. The Add-ons page lists every add-on with a newer
version at the top, with **Update all**, and says when a new version of
HomeCanvas is out, with **Update the panel**: the panel fetches it, builds
it and restarts, keeping your settings and add-ons, and goes back to what
it ran before if the new version doesn't build or start. **Go back to it**
undoes an update that worked. Further down, folded away, are the testing
versions, for anyone who wants to try what's coming; each says it's
unstable and asks before switching.

### Installed from the terminal

The installer runs full screen in the terminal, over SSH or on the Pi itself.
It asks everything first, shows you the list, and only then changes
anything. Run it again later to update, to change widgets and theme, or to
pick a new wake word. From 2.1.2 on, a panel the installer set up can also
update itself from the editor's Add-ons page.

| Welcome back | Choosing widgets |
|---|---|
| ![The installer offering to update, change widgets, or set up voice control](docs/screenshots/installer/welcome.png) | ![A checklist of every widget, grouped as in the editor](docs/screenshots/installer/widgets.png) |
| On an installed panel: update, change the widgets and theme, or set up voice control. | Start from a preset, then tick any of the 71 widgets. Each says what it needs. |

| A theme, previewed | Your own wake word |
|---|---|
| ![The theme list with a preview of LCARS](docs/screenshots/installer/theme.png) | ![A wake word being typed, with a check under it](docs/screenshots/installer/wake-word.png) |
| A preview of each theme's colours as you move through the list. | Checked as you type: commands, common words and very short names are caught. |

| Teaching it how you say it | How it went |
|---|---|
| ![The wizard listening, with a microphone meter and what it heard each time](docs/screenshots/installer/teaching.png) | ![The verdict: heard 4 of 5, learned two mishearings, now 5 of 5](docs/screenshots/installer/verdict.png) |
| Say it five times; both recognisers write down what they heard. | It keeps how they misheard you, then checks everyday speech doesn't set it off. |

![The list of what will happen, before anything is installed](docs/screenshots/installer/review.png)

Nothing is changed until you've seen this list and chosen **Install**.

### Settings and more

| Settings | About |
|---|---|
| ![Settings, in tabs](docs/screenshots/settings.jpg) | ![The About screen](docs/screenshots/about.jpg) |
| In seven tabs: Photos, Music, Home, Display, Volumes, Sharing and System. | Every library the app is built on, with its licence. |

![A shared link open in Firefox](docs/screenshots/10-firefox-article.jpg)

A link shared from a phone opens in Firefox with the browser's furniture hidden
and a close button the kiosk draws itself.

> Personal details in these screenshots — the server's address, device names,
> the household's notes and the album covers on the home screen — are blurred or
> pixelated. Album artwork shown is © its respective rights holder, fetched live
> to demonstrate the UI; this project claims no ownership of it.

---

## Features

**The dashboard** — widgets in groups, arranged from a browser. They are
**add-ons**: the editor's Add-ons page lists the
[catalogue](https://github.com/vwillcox/HomeCanvas-Widgets) with a picture
of each, and Download adds one to the panel. Anyone can
[send one in](https://github.com/vwillcox/HomeCanvas-Widgets/blob/main/CONTRIBUTING.md).
What the catalogue starts with:

| Group | Widgets |
|---|---|
| Time & day | Clock, Calendar, Timers, Sun & moon, Countdowns (with bank holidays) |
| Weather & air | Weather with a full forecast, Air & pollen, Rain soon |
| Photos, music & TV | Now playing, TV remote, Photo, On this day, Immich library, Birthdays |
| Around the house | Bin day, Notes, Shopping list, Parcels (Royal Mail, DPD, Evri and more, shared from your phone; the delivery slot read from the email it came in, a heads-up as the slot opens, and the week ahead at a glance; on a page of its own, each carrier's tracking page right there in the tile), Grid carbon, Lights (Govee), Home Assistant, Meal plan, Chores & rewards |
| Getting out | Train departures |
| News & reference | News feeds (a tab per topic, a town's own news, a story told once, adverts filtered out), Mastodon, Bluesky, On this day in history, Omarchy hotkeys |
| Network | UniFi health, Who's home, UniFi devices, Network clients, WAN throughput, ISP speed test, Speed test, LAN speed test |
| Home lab | Servers (with SMART disk health), Services, Certificates, Updates |

Seventeen [themes](THEMES.md) — dark and light, glassy, glossy and flat, and LCARS, dressing the whole kiosk — plus a JSON template for your own, twenty-one fonts, per-widget sizing,
pages and widgets that show only at certain hours, a smart slot that shows
the player while music is on and your photos when it isn't, and an optional background
of your own photos behind the tiles.

**Gestures** — two and three fingers anywhere on the panel. Two fingers
across set the brightness and up and down the main volume, with the level
shown as they move; a two-finger tap plays or pauses. Three fingers down
switch the screen off, up listen as if "hey canvas" had been said, and
across change the track (or the radio station). They keep out of the way of
anything that uses two fingers itself, such as a photo pinched to zoom or
the dashboard's pinch for every page, and Settings → Screen switches them
off.

**Photos & video**, if you use Immich — every album, sortable and with empty
ones hidden; a full-screen viewer with pinch-zoom, double-tap zoom and swipe; video via
libmpv with speed, scrub, zoom and volume; portrait and landscape uncropped.

**Find photos** — ask for any photo in words, by touch or out loud: *"hey
canvas, show me photos of Ellie at the beach in 2019"*. Who, where and when
narrow it down — the people Immich has named, the places it knows, years,
seasons, decades — and what is in them is found by Immich's own image search,
which looks at the photos themselves: no tags, no albums made beforehand.
*"A slideshow of the snow"* goes straight into one. Every photo found has
**More like this**, so one photo leads you through the library to the next.

**YouTube** — links shared from the phone play on the panel, full screen or
as a picture-in-picture window you can drag and resize over anything else; a
dashboard widget lists your subscriptions to pick from, and signing in brings
Premium and members-only videos. Up to 1080p60. **Floatplane** and
**Nebula** too: widgets of your creators' latest videos, played the same way
(Nebula's HEVC decoded by the Pi's hardware).

**Slideshow** — fade, slide, Ken Burns or page-turn transitions, shuffle, a
blurred backdrop behind letterboxed shots, and several albums played as one.

**Music** — pair a phone over Bluetooth and the Pi becomes its speaker, or play
Spotify on it directly as a Connect device named "Kiosk". With Premium the panel
controls the account: seek, like, add to a playlist, pick the device, see the
queue.

**Phone sharing** (an add-on) — a companion Android app (in this repo) shares
photos, GIFs, videos, links and notes to the kiosk from any app's share sheet,
from anywhere, **end-to-end encrypted** with a fresh key per message. Notes can
be read aloud by a voice that runs on the Pi, and **Send to…** on a post, a
news story or an open page puts it on your phone as a notification. New
Mastodon and Bluesky notifications pop up on the panel the same way, from the
accounts their tiles sign in to, with or without the add-on.

**PC control** (an add-on) — your computers on a tile: shut down, sleep or wake
them, by touch or voice, and **Send to…** opens a page in the browser there
([companion_pc](companion_pc/README.md)). Everything between the panel and a
paired device is sealed to that device's own key.

**Note taker** (an add-on) — press the red button, or say "hey canvas, take
notes", and the panel records a meeting through its microphone and writes
down what is said as it goes, on the Pi. When it stops it tells the voices
apart, and an AI server of your own on your network (LocalAI, Ollama, LM
Studio) writes the notes: a summary, decisions, and who is to do what by
when. The sound is never kept, and the words go nowhere else
([how to set it up](https://github.com/vwillcox/HomeCanvas-Widgets/tree/main/widgets/note_taker)).

**A phone as a camera** — an old Android phone running IP Webcam becomes a
camera in a corner window; pinch to drive the phone's own zoom.

**Private content** — opens Immich's Locked Folder with your PIN, and re-locks
when you leave.

**Your day** — touch the greeting, or say "hey canvas, what's my day?", for
the whole day on one screen: the weather and the next few hours, everything
on today in order with now marked (calendar, reminders, parcels due, timers,
the bins), and tomorrow. It reads it out, too, pausing the music while it
does.

**Voice control** — say "hey canvas, show the stocks", "next page" or "pause the
music"; anything else goes to Home Assistant. Heard and understood on the Pi;
see [VOICE.md](VOICE.md).

**Cook from it** — a recipe shared from your phone opens a step at a time,
with its times as timers to touch, its amounts scaled for however many you
are cooking for, and a voice that answers "how much flour?" with your hands
full. Kept, to cook again.

**In your language** — British English, American English, French, German,
Spanish, Italian, Dutch, European Portuguese, Polish, Swedish, Norwegian,
Danish, Welsh and Irish, all bundled in: pick one under Settings → System →
Language on the panel, or under Screen in the editor, and both change together.
Every language but British English began as an AI's translation, and the
picker says beside its name how much of it people have checked; anything a
pack lacks shows in British English. Native speakers can correct and check
them, or add a language, string by string,
[on Weblate](https://hosted.weblate.org/engage/homecanvas/) or as
[TRANSLATING.md](TRANSLATING.md) says.
Voice commands stay in British English for now.

**Built for a wall or desk** — panels drift slowly against burn-in; the
screen turns itself off when idle and wakes on touch (or by voice, through
Alexa); starts on boot and restarts if it crashes; caches aggressively on disk.

---

## How it compares

There are other good ways to put Immich on a screen, and they suit different
set-ups:

- **[ImmichFrame](https://github.com/immichFrame/ImmichFrame)** and
  **[Immich Kiosk](https://github.com/damongolding/immich-kiosk)** are
  slideshows that run in a browser or on a TV, so they work on almost any
  device. Choose them if you want a photo frame and nothing else.
- **[Picture Frame](https://github.com/MateEke/picture-frame)** is a light
  Raspberry Pi photo frame that runs even on a Pi Zero.
- **DAKboard** and **Skylight** are polished commercial wall displays, with a
  subscription and your data in their cloud.

HomeCanvas is for a touchscreen you walk up to and use: a dashboard of
nearly forty widgets you arrange from your phone, music, and — with Immich —
albums you browse, photos you zoom and video you play by hand. It's a native
app. It needs a Pi 4 or 5 (or another 64-bit Linux machine), and it's
all self-hosted.

---

## Getting started

You need a **Raspberry Pi 5** (or 4) with a touch display, running **Raspberry
Pi OS** (trixie). An **Immich server** is optional: connect one for your
photos, now or later. On the Pi, open a terminal and run:

```bash
curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/main/install.sh | bash
```

The [installer](#installed-from-the-terminal) opens full screen in the
terminal and asks everything first: your Immich server if you have one, the
widgets you want, a theme, voice control and its wake word, and the extras
they need. Then it shows you the list and does it all: it installs what's needed, builds
HomeCanvas, names it on your network, starts it on boot, and teaches it your
wake word. Run the same command again later to update or change things. It also works on Debian, Ubuntu, Fedora, Arch and openSUSE, on 64-bit
ARM or Intel/AMD.

**[INSTALL.md](INSTALL.md)** has the steps done by hand, and the optional
extras: Spotify, the weather, Home Assistant, sharing from your phone.

---

## Privacy

HomeCanvas talks to your own Immich server if you connect one, and to a
public service only when you add a widget that needs one — Open-Meteo for the
weather, National Grid ESO for grid carbon, Realtime Trains for departures — sending no more than that
widget needs: a place, a postcode district, a station. While music plays, the
song's artist, title, album and length go to LRCLIB for its words (turn
Lyrics off and they don't), and for music over Bluetooth, which carries no
cover, its artist and title go to iTunes for one. No analytics, no
accounts of ours. Your credentials live in `~/.config/homecanvas/config.json` on
the device and are never committed. Shares from the companion app are
end-to-end encrypted, so even a reverse proxy in the path cannot read them.
The Note taker's transcripts go only to the AI server you name, on your own
network, and the dashboard editor and its pages open only in a browser
signed in with a code from the panel's own screen.

---

## Contributing

Bugs go in [issues](https://github.com/vwillcox/HomeCanvas/issues), questions
and ideas in [Discussions](https://github.com/vwillcox/HomeCanvas/discussions).
[CONTRIBUTING.md](CONTRIBUTING.md) says how to send a change,
[TRANSLATING.md](TRANSLATING.md) how to help with a language, and the
[widget catalogue](https://github.com/vwillcox/HomeCanvas-Widgets) takes new
widgets and themes. Everyone taking part keeps to the
[Code of Conduct](CODE_OF_CONDUCT.md).

[![How much of each language is translated, on Weblate](https://hosted.weblate.org/widget/homecanvas/svg-badge.svg)](https://hosted.weblate.org/engage/homecanvas/)

---

## Licence

[MIT](LICENSE) — do what you like with it, no warranty.

Third-party libraries, their licences and credits for adapted code are in
[TECHNICAL.md](TECHNICAL.md#third-party-libraries) and on the device under
**Settings → System → About**, so attribution travels with the app.
