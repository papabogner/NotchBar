# Changelog

All notable changes to Notch DJ. Versions follow [Semantic Versioning](https://semver.org).

## 0.3.0

Live awareness of what is making sound, network devices on HOME, and a few extras.

### Added

- **Closed-notch live activity:** the wings show the active app's icon (or Music/Spotify artwork) and animated level bars whenever any app is producing sound. A count badge appears when several apps play. Optional mic and camera privacy dots. Configurable in Settings › General › Activity.
- **Source peeks:** when a new app starts playing, the notch briefly expands with its name (skipped if that app is frontmost, with a cooldown).
- **HOME › Now on this Mac:** playing apps, mic users and recently heard sources, sorted by activity. Click jumps to MIXER.
- **HOME › On the network:** Bonjour discovery of AirPlay, Apple TV, HomePod, Chromecast and Sonos while the panel is open. Optional pyatv bridge for Apple TV now-playing and play/pause: prefers `~/.local/bin/notchdj-atv` (AirPlay password wrapper), else `atvremote`; absolute paths; `--id` from scan / TXT; never reads the password.
- **Output toast** with Switch back when the default device changes (for example headphones).
- **Sleep timer** in the notch and menu-bar menus: 15 / 30 / 45 / 60 minutes or end of track.
- **Volume limit**, optionally headphones only.
- **Notch styles:** Classic, Island (floating capsule), Minimal Line, Wide — with live preview in Settings › Appearance. Island is the default on Macs without a hardware notch.
- **Notch colour:** black, custom, accent, template or gradient, plus optional accent border, shadow and opacity. Content contrast follows the fill.
- **Live expand on customize:** changing style, colour, size or template opens the notch for a preview and collapses 2 s after the last change.
- Local Network usage description and Bonjour service entries in Info.plist.

### Changed

- Activity monitoring starts at launch so the closed notch can react without opening the panel.
- Level bars in the closed notch use Core Animation; SwiftUI does no per-frame work. They respect Reduce Motion and Low Power Mode.
- "Quiet when closed" now means: no meters, no taps, no network browse — except the event-driven activity listeners.

### Note

- A SYSTEM / performance glance is intentionally **not** in this release; it lands on a separate branch.

## 0.2.0

A new interface, built around a bigger panel and three views.

### Added

- **HOME**, the new first tab: now playing with big artwork, transport and a scrubber; the master volume as a knob with a stereo meter; the output device; and every app that's making sound, with a mini meter and mute.
- **Five DJ templates:**
  - Studio, in light or dark
  - K.O.
  - Hardware Black
  - Club, with spinning platters
  - Minimal

  Pick one from the panel's top bar or in Settings › Appearance. All of them share the same controls and audio engine.
- **Panel sizes:** Compact, Regular (the default) and Large. The panel fits itself to the screen.
- **Onboarding:** an intro, a tour of the three views, audio access with a live status, a template picker with a live preview, shortcuts and launch at login. You can run it again from Settings.
- **A Settings window** with General, Appearance, Audio, Extras and About tabs.
- **Volume memory:** each app's level, mute and output come back when it plays again.
- **Auto-ducking:** other apps get quieter during calls. You can include Meet in a browser and choose an extra call app.
- **Media keys:** the transport buttons can control players that can't be scripted. This is optional and needs Accessibility.
- **A menu bar icon** for Macs without a notch. You can also set it to always or never.
- **Controls:**
  - Meters with peak hold, and a level history per deck.
  - Haptic detents and double-click to reset.
  - Scroll wheel support, and ⌥ for fine steps.
  - A value bubble while you move a control, and VoiceOver adjust actions.
- **Motion:** spring open and close, a sliding tab indicator, and artwork that moves between HOME and DJ. All of it follows Reduce Motion.
- **German localization.**
- `scripts/setup-signing.sh`, which creates a stable local signing certificate so permissions survive rebuilds.
- `scripts/extract-strings.py`, which checks the string tables against the code.
- README sections on permissions, releasing with Developer ID and notarization, and an FAQ.
- `docs/DESIGN.md` and `docs/IDEAS.md`.

### Changed

- **Permissions:**
  - Notch DJ no longer asks for System Audio Recording at launch.
  - It checks quietly, and asks only from onboarding, Settings or the note that appears when you first change an app's volume.
  - After a denial, it points to System Settings instead of asking again.
- **Bigger controls:** faders are at least 160 pt tall and knobs at least 44 pt.
- **Closed notch:** it stays exactly the size of the hardware notch while idle, and shows small wings with artwork while music plays.
- **Faster meters:** meters only run while the panel is open, at 30 fps. Nothing polls while it's closed.
- **Signing order in `build.sh`:** Notch DJ Local Signing, then NotchBar Local Signing, then ad hoc with a warning.

### Removed

- The v0.1 MIXER and DJ views, and the menu-based settings.

## 0.1.0

- The first version, split from NotchBar:
  - Per-app volume with Core Audio process taps.
  - A flat mixer.
  - A two-deck DJ view with EQ, filter, gain, cue and a crossfader.
  - Now playing for Music and Spotify.
  - The ⌃⌥N and ⌃⌥M shortcuts.
