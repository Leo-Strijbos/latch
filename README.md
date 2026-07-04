# Latch Writing

Latch Writing is a minimal macOS note-taking app built for focused writing. It stores notes as local Markdown files, keeps the interface quiet, and includes an intentional focus lock mode for writing without app switching.


## Demo

![Latch Writing demo](vid.gif)

## What it does

- Plain Markdown editing with a small slash menu for common blocks.
- Local `.md` note files with create, rename, delete, and sidebar selection.
- Focus lock mode: hides the sidebar, enters fullscreen, and requires holding the lock control for 3 seconds to unlock.
- Optional custom typing click sounds with small randomized pitch/volume variation.
- No AI features and no network-backed note storage.

## App structure

- `Latch/LatchApp.swift` defines the app entry point.
- `Latch/MainScene.swift` defines the main macOS window scene.
- `Latch/MainView.swift` contains the focus editor, note sidebar, note storage, lock controller, and sound playback.
- `Latch/Assets.xcassets/AppIcon.appiconset` contains the app icon assets.
- `Latch/Latch.entitlements` contains sandbox entitlements.

## Local data

In a sandboxed build, notes and custom sounds live under the app container:

```sh
~/Library/Containers/com.example.mac.LatchWriting/Data/Library/Application Support/Latch/
```

Notes are stored in:

```sh
~/Library/Containers/com.example.mac.LatchWriting/Data/Library/Application Support/Latch/Notes/
```

Latch ships with a bundled `Latch/Resources/Click.mp3` sound so fresh installs get the same click by default.

You can override it locally by placing a custom key click sound in:

```sh
~/Library/Containers/com.example.mac.LatchWriting/Data/Library/Application Support/Latch/Sounds/
```

Name your local override one of:

```text
Click.wav
Click.aiff
Click.aif
Click.caf
Click.mp3
Click.m4a
```

A short mono `Click.wav` around 20-80ms usually works best.

## Development

Open `Latch.xcodeproj` in Xcode and run the `Latch` target. The project currently targets macOS 26 with Swift 6.

## Building a local app

For personal use, build the app in Xcode, then find the built `.app` under Xcode's Products group or DerivedData. You can copy `Latch Writing.app` into `/Applications` and launch it like any other macOS app.

For a cleaner local build, use Xcode:

1. Select the `Latch` scheme.
2. Choose `Product > Archive`.
3. In Organizer, distribute or export the archive depending on your signing setup.

## Distribution

For sharing outside your machine, you need an Apple Developer account and signing. Common routes:

- Direct download: sign with Developer ID, notarize with Apple, staple the notarization ticket, then distribute a `.dmg` or `.zip`.
- Mac App Store: configure App Store signing, archive, upload through Xcode/Transporter, and submit in App Store Connect.

Do not distribute unsigned builds broadly; macOS Gatekeeper will warn users or block launch.

## License

See `LICENSE`.
