# Custom KB

A custom keyboard for iPhone with a built-in clipboard log. English and Arabic
layouts, live size and colour adjustments, 101 presets, RGB lighting and a split
layout. For sideloaded installs (SideStore, AltStore and similar).

Author: Kamal Ahmed

## Features

- **Full keyboard:** English and Arabic layouts, a number row, a language key and an emoji key.
- **Clipboard log:** what you copy while the keyboard or app is open, with Favorites and Snippets. Tap a clip to type it.
- **Live adjustments:** sliders for key height, gaps, corners, letter sizes, margins and more. The keys change as you drag.
- **101 presets:** ready-made looks, shown as pictures of the real keyboard.
- **Your own colours:** key, letter, outline and background.
- **RGB lighting:** solid, breathing, cycle, wave and fluid, across the whole keyboard, the keys or just the letters.
- **Split layout:** always or only in landscape, with an adjustable gap.
- **Emoji:** an emoji panel, an emoji bar, and fixed emoji of your choice.
- **Key symbols:** a symbol in each key's corner. Swipe up to type it, or hold the key for accents.
- **Cursor control:** hold the space bar and drag to move by letter; sweep fast to jump by word.
- **Typing help:** word suggestions, light auto-correction, your iOS text replacements, and bottom-row keys you choose.

## Install

1. Download `CustomKB.ipa` from the [latest release](../../releases).
2. Install it with SideStore, AltStore or another sideloading tool.
3. Go to Settings > General > Keyboard > Keyboards > Add New Keyboard and choose Custom KB.
4. Tap Custom KB in that list and turn on Allow Full Access.
5. Keep one Apple keyboard in the list as well, so the globe key is always there.

## Privacy

- There is no network code in the app or the keyboard. Nothing is sent anywhere.
- Nothing you type is stored.
- Full Access is needed for one thing: iOS requires it before a keyboard may read the clipboard.
- The clipboard log stays on the device, is capped by the history size you set, and can be switched off in the keyboard's menu under Keyboard > Clipboard Logging.

## Known limits

- iOS only lets a keyboard read the clipboard while the keyboard or the app is on screen, so copies made at other times are logged the next time it opens.
- iOS uses its own keyboard in password fields and in apps that block third-party keyboards.
- Auto-correction and suggestions are English only.
- Text and links are logged; images are not.

## Build

The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`.
The GitHub Actions workflow builds an unsigned IPA; your sideloading tool signs it.

```
xcodegen generate
xcodebuild -project ClipShelf.xcodeproj -scheme ClipShelf -sdk iphoneos CODE_SIGNING_ALLOWED=NO
swift test
```

## Licence

MIT. See [LICENSE](LICENSE).
