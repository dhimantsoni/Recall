# Recall

A personal iOS client for [Anki](https://apps.ankiweb.net) flashcards, built on Anki's own Rust core
(the same engine desktop Anki and AnkiDroid use). Syncs with AnkiWeb, so reviews done here show up
on desktop and vice versa.

## How it works

```
SwiftUI app ──protobuf──▶ RecallBridge.xcframework (C FFI) ──▶ Anki rslib (vendor/anki, Rust)
```

- `vendor/anki` is a git submodule pinned to an Anki release (currently **26.09.5**).
- `rust/` is a tiny crate exposing `recall_backend_open / _command / _close` over Anki's
  `Backend::run_service_method`, plus `gen-swift`, which writes typed Swift wrappers for every
  backend method from Anki's proto descriptors.
- `Recall/Generated/` holds the generated code (SwiftProtobuf models + `AnkiBackend+Methods.swift`).
  It's committed, so Swift-only changes don't need the Rust toolchain. Regenerate it when you bump Anki.

Scheduling (v3 / FSRS), card rendering, search, import and sync are all Anki's real code, so they
match desktop behavior. Math is typeset by MathJax 3 (the version desktop bundles), shipped in
`Recall/Resources/MathJax/` and only loaded on cards that contain `\(` or `\[`; rerun
`scripts/fetch-mathjax.sh` to update it.

## Setup (once per machine)

Needs Xcode and [Rust](https://rustup.rs).

```bash
git clone --recurse-submodules <repo-url> && cd Recall
scripts/setup-tools.sh      # iOS Rust targets, protoc, protoc-gen-swift (into tools/)
scripts/build-rust.sh       # builds Frameworks/RecallBridge.xcframework (~4 min first time)
open Recall.xcodeproj
```

## Sideloading with AltServer

```bash
scripts/build-ipa.sh        # → build/Recall.ipa (unsigned; AltStore re-signs it)
```

Then in AltStore on the phone: **My Apps → + → Recall.ipa**. Free Apple IDs need a refresh every
7 days. AltStore does that automatically when AltServer is running on the same Wi-Fi.

## Using it

- **Sync:** ⋯ → Log In to AnkiWeb, then tap the sync button or pull to refresh. If the two sides
  have diverged, you'll be asked to download from AnkiWeb or upload to it, like desktop. Once
  logged in, it also syncs on its own when you open the app and when you leave it.
- **Import:** ⋯ → Import Deck File (`.apkg`), or "Open in Recall" from Files/AirDrop.
- **Review:** tap a deck. Tap or swipe the card to flip it, then swipe to rate: ← Again, ↓ Hard,
  ↑ Easy, → Good. Cards with `{{type:Field}}` show an answer box; Return flips and shows Anki's
  diff. Undo and replay audio are in the top bar.
- **Habits:** the card at the top of the deck list shows your streak, today's progress toward a
  daily goal, and a year of reviews as a heatmap (tap a day for its count). Tap it to set the goal
  and a daily reminder, which is skipped on days you've already studied. It's built from Anki's
  review log, so reviews from other devices count once synced.
- **Browse:** the magnifying glass on the deck list searches every card with Anki's search syntax
  (`deck:French is:due tag:verb`). Each row shows when the card is next due. Swipe a row to suspend; open a card to preview it, change its
  deck or delete its note.

## Not done yet

- Adding/editing notes, stats, deck options, filtered/custom study
- Deck-option-driven behavior such as "don't autoplay audio" and the answer-time cap (fixed at 60s)
- `.colpkg` import (whole-collection replace)

## Updating Anki

```bash
cd vendor/anki && git fetch --tags && git checkout <new-tag> && git submodule update --init && cd -
cp vendor/anki/Cargo.lock rust/Cargo.lock
scripts/build-rust.sh
```

Commit the submodule bump together with the regenerated `Recall/Generated/` files.

## License

Anki is AGPL-3.0, and this app links it, so this project is AGPL-3.0 too. That's fine for
personal use. If you ever distribute it, you must offer the source.
