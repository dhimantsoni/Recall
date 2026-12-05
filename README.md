# Recall

A personal iOS client for [Anki](https://apps.ankiweb.net) flashcards, built on Anki's own Rust core
(the same engine desktop Anki and AnkiDroid use). Syncs with AnkiWeb, so reviews done here show up
on desktop and vice versa.

<p><img src="docs/screenshots/1-decks.png" width="160" alt="Deck list with streak"> <img src="docs/screenshots/2-review.png" width="160" alt="Reviewing a card"> <img src="docs/screenshots/3-stats.png" width="160" alt="Statistics"> <img src="docs/screenshots/4-search.png" width="160" alt="Search"> <img src="docs/screenshots/5-add-note.png" width="160" alt="Adding a note"></p>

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

**Easiest:** add the AltStore source, then install Recall from it. New releases show up as updates.

1. In AltStore: **Sources → +**, and paste
   `https://raw.githubusercontent.com/dhimantsoni/Recall/main/source.json`
2. Open the Recall source and tap **Free** to install.

Or build the IPA yourself:

```bash
scripts/build-ipa.sh        # → build/Recall.ipa (unsigned; AltStore re-signs it)
```

Then in AltStore on the phone: **My Apps → + → Recall.ipa**. Free Apple IDs need a refresh every
7 days. AltStore does that automatically when AltServer is running on the same Wi-Fi.

To publish a new version: bump Version in Xcode, run `scripts/release.sh "what changed"` (builds the
IPA, creates the GitHub release and adds the version to `source.json`), then merge the
`source.json` change to main.

Screenshots for AltStore and this README live in `docs/screenshots/`. To retake them: run a Debug
build in the simulator with the launch arguments `-seedDemo YES -fakeHabitHistory YES` on a fresh
install, quit it, run `scripts/demo-history.py` on its `collection.anki2` for a few months of review
history, then relaunch and capture with `xcrun simctl io booted screenshot`.

## Using it

- **Sync:** ⋯ → Log In to AnkiWeb, then tap the sync button or pull to refresh. If the two sides
  have diverged, you'll be asked to download from AnkiWeb or upload to it, like desktop. Once
  logged in, it also syncs on its own when you open the app and when you leave it.
- **Import:** ⋯ → Import Deck File (`.apkg`), or "Open in Recall" from Files/AirDrop.
- **Review:** tap a deck. Tap or swipe the card to flip it, then swipe to rate: ← Again, ↓ Hard,
  ↑ Easy, → Good. Cards with `{{type:Field}}` show an answer box; Return flips and shows Anki's
  diff. Undo and replay audio are in the top bar; ⋯ has Edit Note, Flag, Card Info, Bury, Suspend
  and Delete Note.
- **Add notes:** the + on the deck list. Pick the note type and deck; on Cloze types, select text
  and tap [...] above the keyboard to hide it. Anki checks each note (empty first field, missing
  cloze, duplicates) before adding, and the editor stays open for the next one.
- **Habits:** the card below your decks shows your streak, today's progress toward a
  daily goal, and a year of reviews as a heatmap (tap a day for its count). Tap it to set the goal
  and a daily reminder, which is skipped on days you've already studied. It's built from Anki's
  review log, so reviews from other devices count once synced.
- **Search:** the Search tab searches every card with Anki's search syntax
  (`deck:French is:due tag:verb`). Each row shows when the card is next due. Swipe a row to suspend;
  open a card to preview it, edit its note, flag it, see its info, change its deck or delete its note.
- **Stats:** the Stats tab shows today's numbers, the due forecast, reviews, card counts, true
  retention and answer buttons over 1 month, 3 months or 1 year, for all decks or one.
- **Siri & Shortcuts:** "How many cards are due in Recall", "Study French in Recall",
  "Add a card to Recall", "What's my Recall streak", "Sync Recall". The same actions are in the
  Shortcuts app for automations.

## Not done yet

- Deck options, filtered/custom study, rich-text (bold/images) editing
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

Recall is licensed under the [GNU Affero General Public License v3.0](LICENSE). It links Anki's
Rust core, which is AGPL-3.0, so Recall uses the same license.
