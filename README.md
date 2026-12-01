# ClipShelf

A clipboard log for iPhone with its own keyboard. Switch to the ClipShelf keyboard
with the globe key, tap a logged clip, and it is typed at the cursor in whatever
app you are in. Works on a stock, sandboxed, sideloaded install (iOS 17 to 27).

Written from scratch. It shares no code, text or assets with any other clipboard tool.

## What it does

- **Keyboard:** list of logged clips (pinned first). Tap to insert. Swipe a row to pin or delete. Space, delete, return and globe keys.
- **Logging:** the keyboard checks the clipboard once a second while it is on screen; the app checks each time it opens.
- **App:** search, pin, edit, delete, share, clear unpinned, history size (50 to 2000).
- **Storage:** one JSON file on the device. There is no network code anywhere in the project.

## What it cannot do

- Log copies in the background. iOS only allows clipboard reads while the app or its keyboard is on screen.
- Change Apple's keyboard or replace its dictation key. You reach ClipShelf with the globe key.
- Log images. Text and links only.

## Build the IPA (no Mac needed)

1. Create a new **private** repository on GitHub and upload this folder to its `main` branch.
2. Open the repository's **Actions** tab and wait for **Build IPA** to finish (a few minutes).
3. Open **Releases › ClipShelf (latest build)** and download `ClipShelf.ipa`.

The build runs the unit tests, generates the Xcode project with XcodeGen, compiles
unsigned, and ad-hoc signs the result so the App Group entitlement is embedded.

## Install

Open `ClipShelf.ipa` in SideStore or BariStore. It uses two app IDs (app + keyboard).
If the installer asks about app extensions, choose **Keep App Extensions**: the keyboard is an extension.
Install it as a real app: a keyboard extension is registered by iOS at install time,
so running it inside LiveContainer will not make the keyboard appear.

## Set up (once)

1. Settings › General › Keyboard › Keyboards › Add New Keyboard › **ClipShelf**.
2. Tap ClipShelf in that list › **Allow Full Access** (iOS requires this for clipboard reads).
3. Copy something, open the ClipShelf app once, and answer the paste prompt. Then Settings › ClipShelf › Paste from Other Apps › **Allow**. (That row may not exist until the app has asked once.)
   The keyboard may also show an "Allow Paste" prompt the first time it logs; the same setting silences it.
4. Optional capture trigger: in Shortcuts, add the **Log Clipboard to ClipShelf** action (or just say it to Siri), and bind it to Back Tap (Settings › Accessibility › Touch › Back Tap) or an NFC tag. It saves the current clipboard on demand.

## Test status

- `swift test` (25 tests on the storage logic): passing on Linux, Swift 6.0.3.
- The iOS build compiles and packages on GitHub Actions (Xcode 26.6).
- On-device behaviour is still being verified. Settings › Diagnostics in the app shows how the install went.

## Layout

```
Sources/ClipCore/   storage logic + compact digest the keyboard reads (unit tested)
Keyboard/           keyboard extension (UIKit)
App/                app (SwiftUI)
Tests/              unit tests
project.yml         XcodeGen project definition
.github/workflows/  IPA build
```
