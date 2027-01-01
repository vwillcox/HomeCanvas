# What's changed in test build 2.2.0-i

This is the **`testing`** branch, **test build 2.2.0-i**: HomeCanvas 2.1.2
with changes that aren't in the stable version yet.

> **A testing version is unstable and still being tested.** It may not
> build, may not work properly, may change your settings in ways the stable
> version doesn't expect, and may change or disappear. Keep to the stable
> version (`main`) on a panel the household relies on.

## 1. Smart slot: several widgets sharing one place

- Add **Smart slot** from the editor, under Photos, music & TV, and give it
  widgets: pick each from the drop-down, and order them with the arrows or by
  dragging. It shows the first whose condition is true: a Music
  Assistant player while that plays, Now playing while Spotify does, and a
  photo album the rest of the time.
- Conditions: Music Assistant, Spotify or a phone playing; a Home Assistant
  entity being, or not being, in a state; certain hours; or nothing above it
  showing.
- It changes as soon as the panel sees something start, and waits a minute
  after it stops before changing back. The wait can be set.
- **To try:** gaps between songs, stopping one player and starting another,
  holding the tile to bring it close, and the LCARS theme.

## 2. Android apps on the panel

- An Android app opened from the Android apps add-on fills the screen, with a
  small Dashboard button at its right edge to come back.
- The add-on's page puts the F-Droid shop on the panel and takes APKs sent
  from a phone or computer. It needs Waydroid on the panel.
- Add-ons' own pages can take changes, from a browser signed in to the editor.

## 3. Parcel pages over their tile on Hyprland

- As on labwc, rather than in a window of their own.

## 4. Voice control hears better

- A new recogniser, tinyasr, listens out for your wake word, with Moonshine's
  larger model for a second opinion.
- **It needs setting up once** on a panel that already has voice control: run
  `bash ~/homecanvas/scripts/setup-voice.sh` on it, then switch voice control
  off and on. Until then it goes on as before.
- **To try:** "hey canvas" from across the room and with music on; whether it
  wakes when nobody spoke to it; and a wake word of your own.

## 5. The weather, the temperature and the headlines, out loud

- Ask "what's the weather" (or tomorrow's, or Saturday's), "what's the
  temperature" or "read me the headlines", and the panel says it.
- **To try:** with music on, which should pause and come back; "stop" while
  it is reading; and one topic of your News tile, "read me the tech headlines".

## 6. "Pause", "play" and "resume", for any player

- They go to whatever played last: the radio, Spotify, Bluetooth or Music
  Assistant. Or name one: "play some music on Music Assistant", "play
  StreamingSoundtracks", "pause Spotify".
- "Resume" used to let the pages turn again. It still does when no music was
  paused; "carry on" always does.
- **To try:** pause one player, start another by name, then say "pause" and
  "play" and see that the second one answers. And music from Music Assistant
  on the panel's speaker, which should pause while something is read out.

## 7. The TV's inputs, by voice

- "Switch the TV to HDMI 2", "HDMI one", "watch live TV", or an input by the
  name of what's plugged into it. The TV comes on first if it's off.
- "The smart TV" and "the Hisense" are the TV in Settings.
- **To try:** each input, and one of them with the TV off to begin with.

## 8. Apps on a Google TV, by voice

- "Open HBO Max", "put YouTube on the TV": opened on a Google TV or Android TV
  through Home Assistant, with the television switched on and put on the right
  input first. It's set up in the panel's config file: see VOICE.md.
- **To try:** each app, and one of them with everything off to begin with.

## 9. Smaller things

- *"Turn the lounge lights"*, with neither on nor off said, no longer opens the
  flights page: it goes to Home Assistant, where an automation can answer it.
- "The R matrix" and "the old matrix" are taken for the Art Matrix.

- The PC stats add-on's words can be translated, and American spelling no
  longer changes the names of placeholders.
