# Ideas

These aren't built yet. Each note says what it would take in this codebase, how much work it is, and what it adds. Effort is **S** (one file, no new permissions), **M** (several files or a new subsystem), or **L** (new audio paths, new permissions or a new distribution channel). Value is how much a typical Notch DJ user would notice it.

## Shipped in 0.3 (this branch)

| Feature | Effort | Why it won |
|---|---|---|
| Live activity in the closed notch + HOME | M | Answers "what is making sound?" with no click and no new permission. Highest everyday value. |
| Mic / camera privacy dots | S | Core Audio input + CoreMediaIO running flag; no new TCC prompt. |
| Output toast + quick switch | S | Headphones connecting is a common moment; Switch back is one line on an existing listener. |
| Sleep timer | S | Menu-only, fades master, pauses players. No new permission. |
| Volume limit (night / headphones) | S | Reuses the volume listener; optional headphones-only keeps speakers free. |
| Network / Apple TV card | M | Bonjour is free with Local Network; full MRP pairing is L, so pyatv is the bridge. |
| Notch styles + colour + live preview | M | Philipp asked for Island look, colour and expand-on-customize; high visual value. |

## Owned elsewhere

| Idea | Note |
|---|---|
| SYSTEM glance + CPU / memory peeks | Separate agent / branch on Philipp's Mac. Do not land here. |

## Still open

| Idea | Effort | Value |
|---|---|---|
| Native Apple TV Companion/MRP pairing (no pyatv) | L | High for Apple TV owners |
| Night-mode master compressor (true limiter) | M | Medium |
| Focus / DND indicator in the notch | S | Medium |
| Per-app always-mute during Focus | M | Medium |
| Recently played history (local list) | S | Medium |
| Headphone-connected toast (distinct from output toast) | S | Low (covered by output toast) |
| BPM per deck | M | Medium |
| Cue / pre-listen on headphones | L | High for DJs |
| Per-app EQ presets | S | Medium |
| MIDI controller mapping | M | High for DJs |
| Shortcuts and AppleScript | M | Medium |
| Record the master | M | Medium |
| Load Spotify or Music tracks onto a deck | L | Medium |
| Auto-crossfade | S | Medium |

## Native Apple TV now-playing

`atvremote` works but needs a Homebrew/pipx install. TVs with an AirPlay password use a local `notchdj-atv` wrapper (password file outside the app). A native Companion Link / MRP client would remove that, and needs device pairing storage, encrypted sessions and careful background behaviour. Keep the Bonjour discovery; replace only the bridge. Until then Notch DJ launches `notchdj-atv` or `atvremote` by absolute path with `--id` from scan / TXT so GUI apps without PATH still work, and never reads the password.

## Night-mode master compressor

A real look-ahead limiter on the default output (or a global tap) that caps peaks without a hard volume ceiling. Needs a tap path and a Settings curve. The 0.3 volume limit is the simple stand-in.

## Focus / DND indicator

Read Focus via `NSWorkspace` / Notification Center APIs where public, show a small moon in the closed notch. No control of Focus from Notch DJ.

## Per-app always-mute during Focus

Combine Focus state with saved mute: notification-heavy apps stay muted until Focus ends. Needs a clear UI so people don't think the mixer is broken.

## Recently played history

Append `ActivitySource` rows to a small ring in `DJDefaults` (bundle ID, last title if known, timestamp). Show under HOME. No new permission.
