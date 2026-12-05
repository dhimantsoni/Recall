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

Scheduling (v3 / FSRS), card rendering, import and sync are all Anki's real code, so they match
desktop behavior.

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
  have diverged, you'll be asked to download from AnkiWeb or upload to it, like desktop.
- **Import:** ⋯ → Import Deck File (`.apkg`), or "Open in Recall" from Files/AirDrop.
- **Review:** tap a deck. Tap the card (or Show Answer) to flip, then Again / Hard / Good / Easy.
  Undo and replay audio are in the top bar.

## Not done yet

- Type-in-the-answer fields (`{{type:Field}}`): the input box is hidden for now
- MathJax (`\( … \)`), which shows as raw text
- Adding/editing notes, the card browser, stats, deck options, filtered/custom study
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
