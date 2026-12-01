# HANDOVER — NotchDJ
Stand: 2026-11-29 · Eigentümer: Codex HOME-fix task · zuletzt von: Codex
Log: [LOG.md](LOG.md)

## Ziel und Einstieg
Arbeitskopie: `/Users/php/Developer/NotchDJ-wt/NotchDJ`.
Gezielte HOME-Korrektur nach Philipps Screenshot-Beschreibung (Wortlaut im LOG).

## Offene Wünsche von Philipp
- [x] 2026-12-01 — Classic/Teenage zusätzlich, Deck-Zuordnung/Metadaten/Crossfade und Quick Look/Systemtöne umgesetzt; Release gebaut, native Vorschauen und Regressionen geprüft; Live-Audio nicht abgenommen (Details im LOG).
- [x] 2026-11-29 — HOME kompakt, Panel deckend, Now-Playing-Fallback; gebaut und im zugehörigen lokalen Commit abgeschlossen.

## Gültige Entscheidungen und Grenzen
- Medium/Regular und Large auf ca. 800 pt Bildschirmhöhe: Netzwerk ohne Scrollen sichtbar; Scrollen nur als Überlaufsicherung.
- Keine Änderungen an Audiofreigaben oder Signing-Logik. Kein Push.

## Stand
Umgesetzt und geprüft: Medium/Regular und Large bei 800 pt Bildschirmhöhe passen ohne Scrollen, auch mit zweizeiligem Titel. Native Preview-Render visuell geprüft; Scroll-Sicherung und Deckkraft gemessen. Now-Playing-Fallback im Swift-6-Harness geprüft.
Release-Build: `Built build/Notch DJ.app (signed with "Notch DJ Local Signing")`; Signaturprüfung erfolgreich. Keine Audiofreigabe-/Signing-Änderung. Prüfdetails und lokale Artefakte im LOG.
Zugehöriger Commit: `Notch DJ: compact HOME layout, opaque panel, active apps fallback (Codex)`; kein Push.

## Nächster Schritt
Kein offener Umsetzungsschritt im beauftragten Umfang. Live-Abnahme mit Philipps realen Music-/Spotify-/Apple-TV-Daten bleibt von der geprüften Preview getrennt.
