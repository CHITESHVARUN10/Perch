<img src="docs/icon.png" width="128" alt="Perch's icon: a bird sitting on a slider">

# Perch

A small, native macOS menu bar app for your display, sound, windows and clipboard. Written in Swift, with no dependencies.

- **Display:** brightness, contrast, sharpness, color warmth and picture mode over DDC, resolution, HiDPI and refresh rate.
- **Sound:** one volume for every speaker in a Multi-Output Device, or each on its own. Works with volume keys and knobs.
- **Windows:** snapping with ⌃⌥ shortcuts or by dragging to an edge. Snapped windows come forward together.
- **Launcher (⌥ Space):** apps, files, web searches, sums, units and currencies.
- **Clipboard history (⌥ V):** text, links, colors, images and files, with previews.

## Build

Needs macOS 26 or later, Apple silicon, and Xcode with Swift 6.

```sh
swift test
scripts/build-app.sh
cp -R build/Perch.app /Applications/
```

The script signs with your Apple Development certificate if you have one, so macOS remembers Perch's permissions between builds.

## Permissions

The volume knob, snapping and pasting need Accessibility, which newer versions of macOS call System & App Protection Override: System Settings, Privacy & Security. Everything else works without it.

## Privacy

Clipboard history stays on your Mac, in `~/Library/Application Support/Perch`. Items that password managers mark as private are skipped. Perch's only network request gets exchange rates, when you type a currency.

## Good to know

Perch uses private macOS functions for DDC, HiDPI modes and bringing windows forward. They can change in any macOS update, and rule out the Mac App Store.

Exchange rates by [ExchangeRate-API](https://www.exchangerate-api.com).

## License

[MIT](LICENSE)
