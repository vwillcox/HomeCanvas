# Changelog

## 2.2.0 — 2027-01-01

Voice control hears better and does more, several widgets can share one
place, and the panel is ready for Android apps.

- **A Dashboard button over Android apps.** An Android app opened from the
  dashboard fills the screen, with a small button halfway down its right
  edge: a touch brings the dashboard back and leaves the app as it was. On
  Hyprland such apps have a workspace of their own, so the dashboard stays
  full screen behind them. They need Waydroid on the panel, and the button
  needs gtk-layer-shell.
- **Getting Android apps, without Google Play.** The add-on has a page, opened
  from the editor's device: one button puts the F-Droid shop on the panel, and
  an APK can be sent from a phone or computer. Apps can be removed there too;
  Android asks on the panel before one goes.
- **Add-ons' pages can take changes** (`host.addChanges`), from a browser
  signed in to the editor and from the panel's own pages only.
- **Smart slot: several widgets sharing one place.** Give it an ordered list
  and it shows the first whose condition is true: the Music Assistant player
  while that is playing, Now playing while Spotify is, a photo album the rest
  of the time. Conditions are Music Assistant, Spotify or a phone playing, a
  Home Assistant entity being (or not being) in a state, certain hours, or
  always. It changes as soon as something starts, and waits a minute (or as
  long as you set) after it stops, so a gap between songs doesn't change it.
  Pick its widgets from a list and put them in order with the arrows or by
  dragging; each has its own settings.
- **Voice control hears better, above all from across the room.** A new
  recogniser, tinyasr, is told your wake word and listens out for it. Of
  nineteen commands said at a panel it heard "hey canvas" in all of them,
  where the old pair heard sixteen. Moonshine's larger model still gives a
  second opinion on the command. It's all still on the panel, and uses less
  memory. A panel already set up for voice needs `bash
  ~/homecanvas/scripts/setup-voice.sh` run once to get it; until then it goes
  on as before.
- **The TV's inputs by voice.** "Switch the TV to HDMI 2", "HDMI one", "change
  the input to the PlayStation", "watch live TV"; a TV that's off is switched
  on first. "The smart TV" and "the Hisense" now mean the TV in Settings.
- **Apps on a Google TV by voice.** "Open HBO Max", "put YouTube on the TV":
  through Home Assistant, with the TV on and on the right input first. The apps
  are named in the panel's config file; VOICE.md says how.
- **A routine can switch the PC.** Put "turn the PC off" among what it also
  asks for, with the PC control add-on.
- **"Pause", "play" and "resume" go to whatever played last**: the radio,
  Spotify, Bluetooth, or Music Assistant's speakers. Or name one: "play some
  music on Music Assistant", "play StreamingSoundtracks", "pause Spotify".
  "Resume" on its own used to mean the dashboard's pages, and still does when
  no music was paused.
- Music Assistant on the panel's speaker is paused for the radio, a video or
  something read out, rather than played over.
- With two devices connected over Bluetooth, the panel follows the one that is
  playing, not the one that connected last.
- **Ask for the weather, the temperature or the headlines, and hear them.**
  "What's the weather tomorrow?", "how cold is it?", "read me the tech
  headlines": the panel says it out loud, with the music paused, and "stop"
  stops it. "Show the weather" still turns to its page. These used to go to
  Home Assistant, which is still asked when the panel has no answer.
- **A room's lights are never taken for a page.** "Turn the lounge lights",
  with neither on nor off said, opened the flights page; it now goes to Home
  Assistant, where an automation can answer it.
- "The R matrix", "the old matrix" and "the arm matrix" are taken for the Art
  Matrix, as that is how it has been misheard.
- **Parcel pages over their tile on Hyprland**, as on labwc, rather than in
  a window of their own. Not yet tried on a panel.
- The PC stats add-on's words can be translated, and American spelling no
  longer changes the names of placeholders.

## 2.1.2 — 2026-12-20

The panel updates itself from the editor, the editor finds widgets by name,
and two and three fingers work anywhere on the panel.

- **Update HomeCanvas from the editor.** A HomeCanvas card at the top of the
  Add-ons page shows the version the panel runs and, when a newer one is
  out, **Update the panel**: it fetches it, builds it and restarts, with a
  progress bar, keeping your settings and add-ons (a copy of the settings is
  saved first). If the new version doesn't build or start, the panel goes
  back to what it ran before and says so; **Go back to it** undoes an update
  that worked. The editor's header says when a new version is out. Only a
  panel the installer set up can do this; one copied from another computer,
  or with changes of its own, is told why not. **From 2.1.1, update with the
  installer once more** (the same `curl … | bash` command): 2.1.1 doesn't
  have this yet.
- **Testing versions**, for anyone who wants to try what's coming: under
  HomeCanvas versions, folded away at the foot of the Add-ons page. Picking
  one takes a tick to say you understand it's unstable, and a confirmation;
  on one, the page and the editor's header say so, with the way back to the
  stable version, and offer the stable version as an update once it has
  caught up. A test build's version carries a letter (2.1.2-a, 2.1.2-b),
  and the About screen says "test build".
- **Updates first on the Add-ons page.** An Updates card at the top lists
  every add-on with a newer version, and **Update all** takes them in one
  go: the catalogue's are rebuilt together, with one restart. One the panel
  can't take says why. In the list below, add-ons with an update come
  first, marked "Version 1.0.0 → 1.1.0".
- **Search when adding a widget.** The editor's Add a widget panel starts
  with a search box: the matches show best first, accents don't matter
  ("mull" finds "Mülltag"), Enter adds the top one, Escape empties the box
  and **/** jumps to it from anywhere in the editor. When nothing on the
  panel matches, a link searches the add-ons for the same words.
- **Multi-finger gestures, anywhere on the panel.** Two fingers across set
  the brightness, and up and down the main volume: the panel's own output,
  under everything it plays. The level shows in the middle of the screen as
  the fingers move. A two-finger tap plays or pauses. Three fingers down
  switch the screen off; up listen for a command without the wake words;
  to the left and right go to the next and previous track, or radio
  station. Two fingers on a button press nothing, and on the dashboard turn
  no page; the photo viewer, the video player, the camera, a floating video
  and the keyboard keep their own two fingers, and pinching the dashboard
  still opens every page. On by default; Settings → Screen switches them
  off. The level is drawn in the panel's theme, its colours and its font.
- **The visualiser follows the music again.** Since PipeWire 1.6 the
  full-screen player's bars stood high all the time: the sound arrived with
  its bytes the other way round. It now asks for plain samples, as the voice
  listener and the note taker do, and has them as they play
  (`stdbuf -o0`), so the bars move with every frame of sound, about thirty
  times a second, where before they managed sixteen.
- **Smaller editor pages.** The editor's own pages and scripts are sent
  gzipped to a browser that takes it (the editor is 40 KB instead of
  137 KB), which helps most on a phone with a weak signal. What the panel
  answers under `/api/`, which holds widgets' passwords, is sent as before.
- **"HomeCanvas" in every browser tab.** The editor is "HomeCanvas
  Dashboard" (it was "Kiosk dashboard") and every other page "HomeCanvas:"
  and its name, in the panel's language. The page Spotify comes back to
  after signing in has a title, says "the panel" rather than "the kiosk",
  and is translated. In the editor, the panel's picture comes first, with
  the page numbers, Move and Delete page under it.
- **Mute the Art Matrix by voice and in routines.** "Mute the Art Matrix"
  (or Arty, or Artie), "silence Arty", "turn the Art Matrix sound off",
  "unmute Arty"; a plain "mute" still goes to the music. Routines have a row
  for the Art Matrix's sound: leave it alone, mute or unmute. It needs the
  Art Matrix's firmware
  [v1.0.0-custom4](https://github.com/vwillcox/artmatrix/releases/tag/v1.0.0-custom4)
  or later; with an older one the panel says it can't be muted.
- **A routine's lights, only in some seasons.** Each lights card in
  Settings → Routines has chips for the four seasons, all ticked to begin
  with: untick some for "the lounge to 80%, in winter". Seasons go by the
  month (winter December to February), the other way round south of the
  equator, by the place in Settings → Weather. Out of season a routine
  leaves those lights as they are, even when it turns every other light
  off. Routines saved before are set all year.
- **The installer updates a panel whose build changed `pubspec.lock`.** It
  put back only the widget list before `git pull`, so an update that
  changed the lock would have stopped at "local changes"; it now puts back
  everything a build writes, as the editor's update does.
- **CheerLights' words** (for the CheerLights 1.1.0 add-on) and **more
  Italian by people**, through Weblate.
- **The new wording is in all twelve language packs**, translated by AI
  like the rest and not yet read by a person.

## 2.1.1 — 2026-12-13

Quick update to remove the Immich requirements.

- **The installer leads with the dashboard.** Its welcome and its photos
  step say plainly that Immich is an option: leave the address empty and
  everything else works, with a server connectable later in Settings →
  Photos. The classic installer (`--classic`) says the same.
- **No photo widgets without photos.** With no Immich server, the starting
  sets leave out the widgets that need one: the photo in *A good start*,
  birthdays and *On this day* in *The family's board*, the library and the
  photo in *Music, TV and video*. The widget list still has them to tick,
  marked *needs Immich*; the review counts what will be laid out and says
  how many will wait for Immich. Go back and give a server, and the set's
  photo widgets come back.
- **The editor's Photo background** says "Not connected to Immich" on a
  panel without a server, and can't be switched on there. The photo
  background asks Immich nothing until one is connected, and shows a server
  connected in Settings without a restart.
- **Settings no longer says "Not connected to Immich yet"** under its
  title: a panel without Immich isn't unfinished.
- **The About screen** describes HomeCanvas as it is now, a wall or desktop
  display with a photo frame if you use Immich, and says it talks to your
  Immich server only if you connect one.
- **The Immich add-ons stop waiting.** On a panel with no Immich, Photo,
  On this day, Immich library and Birthdays say "Not connected to Immich"
  (with a button to connect, on a tile with room for it) instead of
  "Waiting for Immich…" and retrying for ever, and ask Immich nothing.
  Updates leaves Immich out. A server connected later shows at once. These
  come as add-on updates from the catalogue: Photo, On this day, Immich
  library, Birthdays, Updates and Photo albums 1.0.1.
- **A wall or desktop display**: the README, both installers' welcome and
  the About screen call HomeCanvas that, rather than a wall display.
- **The README, INSTALL.md and TECHNICAL.md** put the dashboard first and
  Immich as the option it has been since 2.0, and the README links to
  [gethomecanvas.com](https://gethomecanvas.com).
- **The new wording is in all twelve language packs**, translated by AI
  like the rest and not yet read by a person.

## 2.1.0

PC control and phone sharing become add-ons, a panel can take notes of a
meeting, and the dashboard editor asks a browser to sign in.

- **PC control, an add-on**: a tile showing each computer as on or off, to
  switch off, put to sleep or wake it, with its own section in Settings for
  the name, how "off" goes and the wake address. It needs nothing from the
  phone app. "Turn the PC off" and "Send to…" a computer are part of it now;
  a panel with a computer already paired gets it with the update.
- **Phone sharing, an add-on**: taking in what the phone app shares, reading
  notes aloud, and "Send to…" a phone. Pop-ups, the chime and Do Not Disturb
  stay with the panel, so Mastodon and Bluesky notifications need nothing.
  A panel with anything paired gets it with the update.
- **Meetings recorded and written down on the panel**, for the new Note
  taker add-on: the voice control's speech engine hears the meeting through
  the panel's microphone, writes down each thing said as it is said, and
  tells the voices apart when it stops. The sound is never kept, and an AI
  server of your own (LocalAI, Ollama, LM Studio) writes the notes. Voice
  control rests while it records; StreamerDeck 1.1.0 has a key to start and
  stop it. Run `install.sh --voice` again for the two small models it adds.
- **The editor's pages need signing in.** Being on the home network was
  enough to read the paired devices' tokens, change the dashboard or read a
  meeting's notes — from curl, if not from a web page. Now a browser signs in
  once with a code the panel shows on its own screen, and stays signed in
  for a year; the editor's sidebar signs it out, or every browser. The
  senders page shows a token whole only as it is made (Settings on the panel
  has them all). Each phone using the notes or the shopping list page signs
  in once too. A widget uploaded as JSON can no longer put markup into the
  editor through its name or glyph.
- **Add-ons can do more than bring widgets.** One can add things to switch by
  voice, run in the background, bring a section of Settings and talk to the
  paired devices: PC control, Phone sharing and the Note taker are built
  that way.
- **Add-ons can have web pages** on the panel's address, for reading from a
  phone or computer at home while the dashboard editor is on.
- **Paired devices** have a place of their own in Settings → Sharing: the
  port, the phones and computers paired by name with a token each, and those
  collecting links. Share Inbox keeps what it does with what arrives. The
  tokens and the port are the ones you had; nothing needs pairing again.
- **The computer helper is new**, written in Dart: one file to download, for
  Linux, Windows and macOS (only Linux tried on a real computer so far). It
  can put a computer to sleep instead of shutting it down. On Linux, run its
  `install` over the Python receiver: the pairing is kept.
- **Each computer says how "off" goes**: shut down or sleep, chosen on the
  panel. Computers already paired go on shutting down; a newly paired one
  asks for the choice first. Sleep needs the new helper — the panel never
  asks the old receiver for it, as that would shut the computer down.
- **GIFs play** in the photo viewer and the slideshow. Immich keeps only a
  still of a GIF's first frame as its preview, and that was all the panel
  showed; a GIF is now shown from its original file, which moves.
- **An LCARS desktop button** on a panel running lcarsOS: it leaves full
  screen for the LCARS desktop, with the dashboard in its own window. It
  doesn't show anywhere else.
- **A fresh build no longer stops** before the app is copied in, when no
  package brings native assets.
- **The new wording is in all twelve language packs**, translated by AI
  like the rest and not yet read by a person.

## 2.0.0

The widgets have a home of their own, anyone can add to them — and the
dashboard is the kiosk's home screen.

### Since alpha 3

- **Spotify stays inside its limits.** The panel asked Spotify what was
  playing every ten seconds, around the clock, and went on asking while
  Spotify had told it to wait: one panel was shut out for over four hours.
  It now waits when told to, asks every 5 seconds while music plays and the
  screen is on, every 15 otherwise and once a minute after a quiet quarter
  of an hour, and asks as a track ends. Told to wait again, it asks half as
  often for a day.
- **Music over Bluetooth with no track name** — a Mac playing Spotify, for
  one — is shown as "Playing from Mac mini" rather than "Nothing playing".
- **The phone app sips its battery** (HomeCanvas Share 1.1.0). It held the
  phone awake, and its Wi-Fi at full power, all day and night to collect
  links. Now it holds neither, asks a panel at home only over Wi-Fi or a VPN,
  and waits up to five minutes for each answer instead of one. A link sent
  while the phone sleeps arrives when it wakes. Build and install the new
  app on the phone (see `companion_app/README.md`).
- **Voice:**
  - "Lights upstairs" no longer turns every light off.
  - "Turn the laptop off", with two laptops, switches neither rather than
    the wrong one, and a computer is matched only by its own name.
  - A misheard name is put right only to a light, switch, fan, media player
    or humidifier — never to a lock, a door, a cover or a script, which
    Home Assistant would open or unlock — and never to a longer name than
    was said: "the front door" is not "front door lock".
- **The TV:**
  - Its power key, which toggles, is never pressed to switch it off when
    the set will not say whether it is on: the panel says so and leaves it.
  - A set that drops off the network is let go after 15 seconds.
  - "Connection reset by peer" no longer shows in the log, unhandled, each
    time the TV sleeps.
- **A routine's lights go in order**: all on or off first, then what it
  asks Home Assistant, then the lights it sets. "Lights off" with "the
  bedside lamp at 10%" leaves the lamp on.
- **Add-ons:**
  - Code from a third-party library is fetched, and built in, only while
    "Widgets written in Dart" is on — at an update as well as from the
    Add-ons page.
  - A library is asked only for what the catalogue has nothing for.
  - A badly made entry in a library costs only that add-on, never an
    update.
- **The installer puts back the file every build rewrites before it
  pulls**, so a later update is not stopped by "local changes". A 1.x panel
  still has the 1.x installer: see Updating below.

### Changed in alpha 3

- **Themes are add-ons too.** The app ships Glass, its own look; the other
  sixteen — LCARS, Aurora, Paper, Terminal and the rest — are in the
  catalogue, under **Themes** on the Add-ons page. A theme is on the panel
  the moment it is downloaded, with no rebuild. Updating a panel fetches the
  theme it is dressed in; removing that theme puts it back on Glass. Anyone
  can send one in, or keep themes in a third-party library: they are
  colours and measures, no code, and the catalogue checks each before it is
  listed.
- **"Other people's libraries" are now "third-party libraries"**, on the
  Add-ons page and in the docs.
- **An add-on taken off stays off.** Removing one left any tile of it on the
  dashboard, so the next update fetched it back. Removals are remembered now,
  until it is downloaded again.
- **The dashboard is the first screen.** The kiosk used to open on the
  album browser, with the dashboard a button away (and off until switched
  on). Now it opens on the dashboard, whose top bar is the kiosk's own: the
  greeting, the music, the Locked Folder, Settings. There is no switch for
  the dashboard any more, and no Immich to connect before anything shows:
  a panel without Immich is a dashboard.
- **The albums are an add-on: Photo albums.** Everything the album browser
  did, as a tile — covers to open onto their photos, slideshows and
  videos; Find photos across the whole library; several albums picked for
  one slideshow — and the whole browser, full screen, from the tile. The top
  bar's Photos button, "show the photos" by voice and the TV remote app's
  Photos all go to the tile.
- **A panel that had the albums keeps them.** Updating one connected to
  Immich fetches Photo albums and, on its first start, puts it on a page of
  its own after the others, named Photos. Only once: take it off and it
  stays off.
- **Immich is optional in the installer**, and connected from Settings or
  the Photo albums tile at any time.
- With the top bar switched off, the button left in the corner is Settings
  rather than Back: there is nothing behind the dashboard to go back to.


### Added

- **Add-ons.** The editor has a new page listing every widget in the
  [HomeCanvas-Widgets](https://github.com/vwillcox/HomeCanvas-Widgets)
  catalogue: what each does, a picture of it, who wrote it and which group
  it belongs to. **Download** adds it to the panel. One written in Dart is
  built into the panel by the panel itself — a few minutes and a restart,
  and if it does not build or start the panel goes back to how it was; one
  described in JSON is there at once. Pick several and they are built in
  together.
- **Widgets from anyone.** A widget is sent to the catalogue as a pull
  request. A GitHub Action reads it for what it should not do, a second
  builds it into HomeCanvas and runs its tests, and a maintainer reads it.
  Only what passes is listed, and a panel installs only files that match
  the sums the catalogue published.

- **Third-party libraries.** Anyone can keep a library of add-ons in a
  repository of their own, and the Add-ons page can be given it by name:
  its add-ons are listed with the catalogue's, each marked as untested and
  where it is from. Nobody at HomeCanvas has read them, the page says so
  before one is added, and what is installed from one is at your own risk.
  Code from a library is built in only while "Widgets written in Dart" is
  switched on at the panel itself; the catalogue always comes first, so a
  library cannot replace one of its add-ons. How to set one up is in the
  catalogue's `docs/your-own-library.md`.

### Changed

- **Every widget moved out of the app** into the catalogue, each as an
  add-on: all fifty-two, the calendar and parcels among them. The app keeps
  what they are made from, and none of the widgets themselves. A panel
  being updated keeps every widget its dashboard uses: the update fetches them before it builds. A new panel
  starts with a small set and the Add-ons page.

### Updating

From 1.x, run the installer through curl, which fetches the 2.0 one:

```bash
curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/main/install.sh | bash
```

Before it builds, the update fetches every add-on your dashboard uses, and
the theme your panel is dressed in.

Not the installer already on a 1.x panel (`bash ~/homecanvas/install.sh`):
it stops with "Couldn't update — local changes in ~/homecanvas?" (every
build rewrites the list of widgets built in, and git will not pull over
it), and past that it would build 2.0 without fetching a single add-on.
To update from the copy on the panel, put that file back — the build
writes it again — and pull, so that the installer you run is 2.0's:

```bash
cd ~/homecanvas
git checkout -- lib/dashboard/widgets/custom/custom_registry.dart
git pull --ff-only
bash install.sh
```

**From an alpha**, go back to `main`, which 2.0 is now:

```bash
cd ~/homecanvas
git checkout -- lib/dashboard/widgets/custom/custom_registry.dart
git checkout main
git pull --ff-only
bash install.sh
```

## 1.0.3.2

Videos play with a picture again, and HomeCanvas is built with the latest
Flutter and libraries.

### Fixed

- **Full-screen video shows the picture, not just the sound.** Since 1.0.3,
  a YouTube or other video sent to the panel played its sound while the
  screen stayed on whatever was there before. The on-screen keyboard added
  in 1.0.3 left the video nothing to draw into.
- **The control API** no longer leaves an error unhandled when a remote
  hangs up halfway through a reply.

### Changed

- **Built with Flutter 3.47.7**, and every library at its latest version:
  among them the video player (media_kit_video 2), the photo cache
  (cached_network_image 4) and the feed reader (xml 7). The video player no
  longer logs "No playback mixer element found" at every start.

### Updating

Run the installer again:

```bash
curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/main/install.sh | bash
```

If your panel has an older Flutter, the installer updates it first. That's
a download of a few hundred MB, and the build takes a little longer.

## 1.0.3.1

A small fix to the installer.

### Fixed

- **The installer starts over SSH from kitty, ghostty and wezterm.** These
  terminals name themselves in a way the Pi doesn't recognise, and the
  installer stopped with "setupterm: could not find terminal". It now falls
  back to a terminal the Pi knows.

### Updating

Run the installer again:

```bash
curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/main/install.sh | bash
```

## 1.0.3

Voice control: say "hey canvas", or a wake word of your own, and the panel
does what you ask. Anything it doesn't know goes to Home Assistant. It's all
heard and understood on the Pi. There's a new installer too, full screen in
the terminal. It asks everything first, including which widgets, theme and
extras you want, then teaches the panel your wake word. Two new widgets
bring it to 71.

### Updating

- **Update** by running the installer again. On an installed panel it now
  opens full screen and offers **Update to the latest version**:

  ```bash
  curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/main/install.sh | bash
  ```

- **For voice control**, run `bash ~/homecanvas/install.sh --voice`
  afterwards. It sets up the speech engine (about 300 MB), lets you choose a
  wake word and teaches it how you say it. You need a microphone. See
  [VOICE.md](VOICE.md).
- **The old question-by-question installer** is still there:
  `bash install.sh --classic`.

### New

**Voice control**
- Say "hey canvas", then "show the stocks", "next page", "page three",
  "open the remote", "forecast", "photos" or "back". A widget is found by
  its name, part of its name or another word for it, and a page you ask for
  stays put until you say "resume".
- The music too: "play", "pause", "skip", "previous song", "volume up",
  "mute". This works with Spotify, or a phone's music over Bluetooth.
- "Open the remote" brings up the dashboard's TV remote at twice its size,
  with the inputs.
- Anything the panel doesn't know, and every question or switching
  ("turn off the lamp", "what's the temperature indoors"), goes to Home
  Assistant's Assist. Its answer is shown and spoken, unless Do Not Disturb
  is on.
- Heard and understood on the Pi, by sherpa-onnx with two Moonshine
  recognisers. Nothing is sent anywhere, and with it switched off the
  microphone is closed. Switch it on in **Settings → Screen → Voice
  control**.
- A strip at the top of the screen shows what it heard and what it did.
- `POST /voice?say=…` on the local control port tries a phrase without
  speaking.

**A wake word of your own**
- Choose "computer", "hey jarvis", "okay house", "hey panel", or type your
  own. It's checked as you type: commands, common words and very short names
  are caught.
- The installer then listens to you say it five times and learns how the
  recognisers hear you. An unusual name that came out as "hazor blacks" or
  "hey sore blacks" went from 0 of 6 to 6 of 6. Two everyday sentences
  check that it doesn't wake by itself, and then you try it for real.
- It's kept in the config as `screen.wakeWord`, and the panel starts
  listening for it as soon as it changes.

**The installer, full screen**
- Plain `curses` in the terminal, on the Pi or over SSH, styled like the
  LCARS theme. It asks for your Immich address and key (checked), a name,
  the dashboard, a theme, voice control and its wake word, and the extras
  your widgets need. Then it shows the list, and only then changes anything.
- **The dashboard:** start from a preset (*A good start*, *The family's
  board*, *Smart home*, *Music, TV and video*, *Home lab*) and tick or untick
  any widget. They're laid out a page per group, with a page added to an
  existing dashboard or replacing it, as you choose.
- **A theme**, with a preview of its colours as you move through the list,
  and whether the panel starts on the dashboard or the albums.
- **Extras:** your location for the weather, piper so the panel can speak,
  yt-dlp for the video player, librespot for Spotify on the panel's own
  speakers, and Home Assistant or Homey, with their keys checked as they're
  typed. Each is a script of its own in `scripts/`.
- On an installed panel it offers to update, to change widgets, theme and
  extras, or to go straight to voice control.
- It asks for your password only when something has to be installed
  system-wide.

**Two new widgets**
- **Home Assistant bridge:** the house as a starship's console, on a page of
  its own. Home Assistant's rooms are down an LCARS rail; for the chosen
  room, its lights and switches are blocks to tap and its temperatures are
  readouts.
- **Electricity:** today's use and cost from the smart meter, through Home
  Assistant, against yesterday's, hour by hour. With a Bright login it also
  shows a week, a month and a year, each against the one before.

**Smaller additions**
- The panel has its own on-screen keyboard for every text field. The Pi's
  own keyboard is drawn under the full-screen kiosk, where nobody could see
  it.
- [VOICE.md](VOICE.md): everything you can say, and how to set it up.
- [THEMES.md](THEMES.md) shows LCARS on the real panel at last, with a
  gallery; the README has the installer screen by screen.

### Bug fixes

- **TV remote:** the access token is renewed before it runs out, and a
  dropped connection reconnects. It used to sit at "connecting" for days
  once the token had expired, with every key lost.
- **Railcam:** when railcam.uk is down, the tile says so instead of showing
  a grid of blanks, and the cameras come back by themselves.
- **Screen control:** pulling out a mouse's receiver no longer leaves the
  touch watcher using a whole core.
- **Voice:** "what's the weather?" asks Home Assistant instead of turning to
  the weather widget's page.

## 1.0.2

A seventeenth theme, LCARS, which draws the panel as a starship's console,
and seventeen new widgets: 69 in all, up from 52. You can now add widgets of
your own from the editor too.

### Updating

- **Update** by running the installer again, as before:

  ```bash
  curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/main/install.sh | bash
  ```

- **Updating by hand?** After `git pull`, run
  `bash scripts/widget-build.sh generate` before the build. It writes the
  file that registers the widgets you have installed, and the installer now
  does it for you.
- **For Homey:** create an API key at my.homey.app, then enter it with the
  Homey's address under **Settings → Home → Homey**, or run
  `bash scripts/set-homey-key.sh` on the Pi.

### New

**LCARS theme**
- Black, with bars of flat orange, lilac and blue swept round the corner of
  every panel, and tall condensed capitals in Antonio, the twenty-first
  bundled font.
- It changes the drawing as well as the colours: each widget sits inside a
  bar and a lettered rail, buttons are solid blocks joined into strips,
  screens are headed by a text bar, and Settings lists its tabs as a rail of
  blocks.
- Sliders, progress bars and the music visualiser are drawn in segments.
- It moves in steps, as a console does: bars come up a length at a time, one
  blinks now and then, and a readout flashes as its figure changes. All of it
  stops while the screen is dark or where animations are switched off.
- A theme of your own can ask for it with `"style": "lcars"` and a
  `"palette"`. See [THEMES.md](THEMES.md).

**Homey**
- Sixteen widgets for a Homey on your network: devices, a room, lights,
  light colour, fans, flows, moods, alerts, climate, energy, history, who's
  home, variables, the timeline, the whole house, and Homey itself.
- The API key is only sent to a Homey on the home network.

**Railcam**
- Lineside cameras from railcam.uk: pick any of its 300 and touch one to
  watch it live, or have them playing in the tile, small and silent. Needs
  your own railcam.uk account.

**Widgets of your own**
- Install a widget from the editor's new widgets page, in one of two forms:
  - **described in JSON:** its name, its settings, the address its data comes
    from and how to show it. It is on the panel at once and can show figures,
    cards and lists;
  - **written in Dart:** as full as any built-in widget. The panel checks it,
    builds it in and restarts, which takes a few minutes, and puts everything
    back if any of that fails. Switch it on first under
    **Settings → Dashboard → Widgets written in Dart**.
- The editor hands out an example of each to change and upload.
- Only install widgets you trust: one in Dart runs on the panel as a program.

**Smaller additions**
- **Weather:** an 8-day forecast, and a forecast that takes two rows where
  that leaves each day larger.
- **Stocks**, **Crypto**, **Weather** and **News** say when they were last
  fetched, as "Updated 09:14".
- **UniFi:** network clients show their addresses, and both client lists
  size their text to fill the tile.
- [INSTALL.md](INSTALL.md) lists the parts this panel is built on, and what
  they cost.

### Bug fixes

- The music visualiser's waveform drew a flat line for quiet music, such as
  a phone over Bluetooth with its own volume low.

## 1.0.1

Videos on the panel, the panel in thirteen languages, and fourteen new
widgets: 52 in all, up from 38.

On a still dashboard the kiosk now uses about 2% of one CPU core, down from
66%, and the whole Pi is 3–4% busy, down from 22%.

### Breaking changes

These may need something doing after you update:

- **The editor only answers on the home network.** Opening it by a public
  domain name, or through a reverse proxy, is now refused. Use the Pi's IP
  address, its name (`homecanvas.local`), or another home-network name
  (`.lan`, `.home.arpa`). This closes a DNS-rebinding hole.
- **Scripts that call the editor's API must send an `Origin` header.**
  Saving the layout, and the sender-token pages, now answer only the editor's
  own pages. From `curl`, add the editor's own address, for example
  `-H "Origin: http://127.0.0.1:8090"`.
- **The local control port (8766) refuses requests from web pages.** `curl`
  and scripts on the Pi are unaffected.
- **`config.json` and the other secrets are readable only by the kiosk's
  user.** That includes the share keys, site cookies and TV tokens. A tool
  running as another user can no longer read them.
- **News tiles lost the "Headlines to show" setting.** They scroll through
  every headline instead.
- **The panel's language defaults to British English.** For American
  spelling and MM/DD/YYYY dates, choose **English (US)** under
  **Settings → System → Language**, or from the language picker in the
  editor.
- **YouTube needs a current yt-dlp, not the distribution's package.** The
  packaged yt-dlp no longer works with YouTube. Install it from
  **Settings → Music → Videos** (see below).

### Updating, and changes to the install instructions

- **Update** by running the installer again, as before:

  ```bash
  curl -fsSL https://raw.githubusercontent.com/vwillcox/HomeCanvas/main/install.sh | bash
  ```

  It now also restarts the screen controller (`screen-control.service`),
  if you set it up, so the panel can rest while the screen is dark.
- **Updating by hand?** After `git pull` and the build, also run
  `systemctl --user restart screen-control`.
- **For videos:** **Settings → Music → Videos → Install yt-dlp**. This
  fetches yt-dlp and deno into `~/.local/share/homecanvas/bin`, needs no
  sudo, and yt-dlp then updates itself daily.
- **New, optional: boot straight into the kiosk.** Run
  `bash scripts/kiosk-session.sh`, then reboot, for a session with only the
  kiosk instead of the full desktop. The desktop's taskbar alone uses about
  370 MB. `bash scripts/kiosk-session.sh remove` goes back.
- **New, optional keys.** Every new widget works without a key. Two can use
  one:
  - a free CoinGecko Demo key for **Crypto**, which is recommended because
    CoinGecko's keyless allowance is small and shared by everyone at your
    address;
  - an ElevenLabs key, to have **News** articles read in an ElevenLabs voice
    rather than piper.
- New sections in [INSTALL.md](INSTALL.md): YouTube, Floatplane, Nebula,
  booting straight into the kiosk, and ElevenLabs for the news reader.

### New

**Videos on the panel: YouTube, Floatplane and Nebula**
- Play links shared from the phone app, tapped in the News widget, or sent to
  the control port (`POST 127.0.0.1:8766/youtube?url=…`).
- Watch full screen, or picture-in-picture over any screen. Drag it, pinch
  it, or pull its corner to resize it.
- **YouTube**, **Floatplane** and **Nebula** widgets show the latest from
  your subscriptions.
- Signing in is optional for YouTube and required for the other two. Sign in
  on the panel, or from a computer at the editor's address plus `/youtube`,
  `/floatplane` or `/nebula`.
- Up to 1080p60 on a Pi 5. Nebula's HEVC uses the Pi's hardware decoder.

**Thirteen languages**
- Every on-screen string can be translated: the panel, Settings and the
  editor's web pages.
- British English is the base, with an American English pack.
- AI-created packs, marked as such in the picker:
  - complete: Spanish, Italian, Dutch, Polish, Swedish and Norwegian
    (Bokmål);
  - partial: French, German, Portuguese and Irish, which fall back to English
    where a string isn't translated yet.
- Dates follow the language: 28/09/2026 in British English, 09/28/2026 in
  American English, 28.9.2026 in German.

**New widgets**
- **Stocks** and **Crypto:**
  - a list, cards, or one card filling the tile, with daily to yearly charts;
  - what you paid shown as a line on the chart, with holdings, gain or loss,
    and time held;
  - Crypto falls back to Coinbase's public prices when CoinGecko refuses.
- **GitHub:** stars, issues, pull requests, releases and a weekly commit
  chart for your repositories, with a tab each, and with a token, who has
  been visiting.
- **Reminders:** send "Remind me to put the bins out at 7pm" from the phone
  app. When a reminder is due, the panel says it aloud and shows its page.
- **Getting out:**
  - **London lines** and **London arrivals**, from TfL;
  - **Fuel prices**: the cheapest petrol or diesel near home, from the UK's
    open fuel-price scheme;
  - **Departures**: trains, trams, subways and buses across Europe and
    North America, live where the operator shares it, from Transitous;
  - **Planes overhead**: flights around home, with where each is from and
    going to, and which way to look;
  - **Traffic cameras**: TfL's 900 JamCams, or any camera image address;
  - **Tides**: high and low times, and the sea's height through the day.
- **YouTube**, **Floatplane** and **Nebula**, above.

**News**
- Tiles scroll, and pulling down from the top refreshes them.
- Each headline shows its site's icon.
- An optional layout with a tab for each feed.
- The article reader can use ElevenLabs. Piper stays the default, and reads
  whenever ElevenLabs can't.

**The editor**
- Rows in any list setting (stocks, coins, feeds, cameras…) can be dragged
  into a new order, or moved with the arrow keys.
- Folded panels and rows stay as you left them, in every browser.
- Links to the panel's other pages (notes, list, senders…), and a way back
  from each.
- UniFi widgets have a group of their own.
- Dates are entered in the panel's language's order.

**Smaller additions**
- A Locked Folder left alone for 10 minutes locks itself.
- Shared photos and videos are deleted once they've been seen.
- `POST 127.0.0.1:8766/screen?lit=true|false` tells the kiosk when the
  screen goes dark or lights up.

### Security fixes

- Any web page on the home network could read or create share tokens. Now
  only the editor's senders page can.
- Any web page could overwrite the dashboard layout. Now only the editor can.
- Sites that point their own domain name at the panel (DNS rebinding) are
  refused.
- Links are opened only if they're `http` or `https`. A `file://` link in a
  feed could have shown the config on screen.
- The control port refuses commands from web pages.
- Secrets on disk are readable by the kiosk's user only, and are saved in
  one piece. A power cut mid-save could leave an empty config.
- Share tokens are compared in constant time.
- Size limits on editor requests, feeds, calendars and article pages.

### Bug fixes

- The correct Locked Folder PIN was refused after Immich's session expired.
- The TV showed its pairing code on every restart.
- Days the clocks change: fixes to bins, meals, scheduled tiles and chores.
- Every shared photo and video was kept on disk forever.
- A few video-site errors: a crash on a video with no formats, and uploaded
  cookies being discarded when the site couldn't be reached.

### Power and speed

- While the screen is dark, animations stop and tiles that poll skip their
  checks. They catch up the moment it lights again.
- A still dashboard no longer redraws itself 60 times a second.
- Less background work: Spotify progress, the servers tile and the TV-remote
  button are all checked less often.
- Feeds, calendars and articles are parsed off the UI thread, so video
  doesn't stutter.

### Known issues

- The screen stays at full brightness whenever the dashboard is up. Night
  hours are planned.
- The UniFi console's certificate isn't checked yet.
- The French, German, Portuguese and Irish translations are partial, and
  Danish and Welsh aren't started.
- New York subway times from Transitous are timetabled, not live.
- Tide heights are modelled, not measured: fine for the beach, not for
  navigation.

## 1.0.0

The first release. See the
[release notes](https://github.com/vwillcox/HomeCanvas/releases/tag/v1.0.0).
