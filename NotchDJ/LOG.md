# NotchDJ work log

## 2026-11-29 — Philipp (verbatim)

In NotchDJ (SwiftUI notch panel app, Swift 6, macOS 14), fix the START/HOME layout based on user feedback from a screenshot:
1. The panel content is too tall: the "IM NETZWERK" (network devices, incl. Apple TV) card is cut off at the bottom and nothing scrolls. Make the HOME/START view COMPACT so that everything (now playing, master, active apps, network/Apple TV card) fits at a glance WITHOUT scrolling, on the Medium and Large panel sizes and on a MacBook screen (~800pt high). Reduce paddings, artwork size, knob size; make network card a compact horizontal strip/list showing max ~3-4 devices with Apple TV and playing devices first (rest as "+N"). Also make the content scroll as a safety net only if it still overflows (ScrollView with hidden indicators, only active when needed).
2. Panel background must be fully opaque (or at least very high opacity dark) - currently windows behind show through on the right side. Keep the Dynamic-Island/pill style looks.
3. "AKTIVE APPS" stays empty even though music (Music/Spotify) plays. Make the active apps list also include the now-playing app (from NowPlayingMonitor bundle id/app name) as a fallback when the audio tap activity doesn't list it.
Keep changes minimal and additive; don't touch the sound permission / signing logic. Rebuild with `cd NotchDJ && ./build.sh` until it prints "Built". Commit "Notch DJ: compact HOME layout, opaque panel, active apps fallback (Codex)". Do not push.

## 2026-11-29 — Codex outcome

- Implemented compact HOME-only artwork/knob sizes, tighter card/outer padding, and a compact network strip. Three devices (four in Large), Apple TVs and playing devices prioritized, remainder in a +N menu. Full device details/setup hints remain in tooltips.
- `ViewThatFits` uses the intrinsic non-scrolling layout first, then a hidden-indicator vertical ScrollView only on overflow; no nested active-app scroller.
- Added full opaque backing inside the existing rounded panel clip, independent of expanded-content transitions.
- ActivityCenter merges the actively playing NowPlayingMonitor source by bundle ID and refreshes on now-playing changes. Audio permissions, tap engine, signing and build script unchanged.
- Release build completed with `Built build/Notch DJ.app (signed with "Notch DJ Local Signing")`; codesign verification passed. The initial sandboxed build failed at SwiftPM's nested sandbox; rerunning the unchanged command outside that sandbox succeeded. Existing AppVolumeMixer.swift availability warning remains unrelated.
- Native NSHostingView renders of the production panel at a simulated 1280 × 800 pt screen: Compact 720 × 380, Regular 780 × 420, Large 820 × 460; normal and two-line-title cases all have zero NSScrollViews. Regular/Large screenshots inspected; every card and network strip visible, labels fit. Fixture devices/track are preview-only, not live-device evidence.
- Safety-scroll check: a 728 × 150 viewport exposes a 297 pt document and scrolls to y=120. Opacity sampling passes for Regular/Large interiors (alpha 1) and outside corners (alpha 0).
- Swift 6 ActivityCenter harness passes missing tap source, deduplication, independent now-playing updates, pause/nil cleanup, and preservation of microphone/recent sources.
- `python3 scripts/extract-strings.py --check`: 256 keys, all present. `git diff --check`: passed.
- Local QA artifacts (ignored): `build/home-qa/` (render harness, PNGs, layout-checks-en.txt, OpacityQA.swift). Extra bundled German preview invocation aborted without output; German runtime rendering is not claimed. Localized source-key check passed.
- Commit title: `Notch DJ: compact HOME layout, opaque panel, active apps fallback (Codex)`. No push or deployment.
