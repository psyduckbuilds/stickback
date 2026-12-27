# Stickback

A Mac menu bar app for sticky notes that come back. Write one line, forget it, and it returns to your screen until you deal with it.

<p align="center">
  <img src="assets/stickback-intro.gif" alt="Stickback — write a note, forget it, and it comes back until you deal with it" width="760">
</p>

<p align="center"><a href="assets/stickback-intro.mp4">▶ Watch the 30-second intro with sound</a></p>

## Install

### With Homebrew (recommended)

```sh
brew install --cask psyduckbuilds/stickback/stickback
```

Homebrew may ask whether you trust this cask. Type `y` to continue. The cask clears macOS's download quarantine flag for you, so Stickback opens without the "could not verify" warning.

Update later with `brew upgrade --cask stickback`.

### Manual download

Download the latest `.dmg` from [Releases](../../releases), open it, and drag Stickback into Applications.
Needs macOS 13 or later, on Apple silicon or Intel.

## First time you open it

Stickback isn't signed with a paid Apple developer account, so the first time you open it your Mac says **“Stickback” Not Opened** and that Apple could not verify it. This happens if you installed from the disk image. (Homebrew installs skip it.)

<img src="assets/first-open-warning.png" alt="The macOS message: Stickback Not Opened, with the buttons Done and Move to Bin" width="260">

1. Click **Done**. Don't click **Move to Bin** (or **Move to Trash**), which deletes the app.
2. Open **System Settings › Privacy & Security** and scroll down to **Security**.
3. Next to the message about Stickback, click **Open Anyway**, then confirm.

You do this once. You may see it again after an update.

**Still seeing the warning, or a message that Stickback is damaged?** Paste this into Terminal, then open Stickback again:

```sh
xattr -dr com.apple.quarantine /Applications/Stickback.app
```

It removes the "downloaded from the internet" flag macOS puts on the app. It also works instead of the steps above, if you prefer the terminal. You can also read the code and [build it yourself](#build-it-yourself).

## Build it yourself

- **Xcode:** open `Stickback.xcodeproj` and press Cmd-R.
- **Terminal:** `./run.sh` (needs `xcode-select --install`). It checks the rules first, then builds and starts the app.

There is no Dock icon. Look for the arrow in the menu bar. Needs macOS 13 or later.

## How it works

- **Option-Space** opens one line. Return saves, Esc clears, and clicking away keeps your draft.
- Click the time under the line to change it, or type one at the end: `tomorrow 4pm`, `thu 16:30`, `in 20m`.
- The pin in the line keeps new notes on the screen as sticky notes.
- Notes that come back appear as sticky notes. Drag them anywhere, double-click to edit the words right on the note, right-click for more.
- **Done** closes a note. **Later** sends it to the next review, and **Pick a time** lets you choose another.
- Giving a returned note any new time counts as putting it off, and its corner folds further. Changing the time before it is due is free.
- After two put-offs, Later is gone: **Do it now** starts a 10 minute timer, **Set a date** brings it back on a day you choose, and **Let it go** closes it.
- **Resize** a note from its bottom right corner. "Fit to words" in the menu puts it back.
- **Checklist:** type `list` and Return, or `list: milk, eggs` in the capture bar.
- **Timer:** type `timer 10m tea`, or pick one from the menu. The note rings when it ends.
- **Groups:** drop one note on another, or use Group in the menu. A group is one stack: swipe with two fingers to turn it.
- **Stack notes together** in the menu bar puts every note on the screen into one stack.
- **Links** are shortened. Click one to open it.
- **Background** in the menu has nine papers and four patterns. New notes are plain yellow.
- Drag text or a link near the menu bar icon to make a note, or onto a note to add to it.

Clicking a note never takes the keyboard from the app you are in.
Everything stays in one JSON file on your Mac. The app makes no network requests.

## Packaging

`Packaging/package.sh` builds the app for Apple silicon and Intel and makes a disk image in `build/`.
Without arguments it makes a test copy. With a Developer ID certificate it signs the app and has Apple check it;
the steps are at the top of the script.

GitHub builds the disk image on a Mac for every push. Push a tag such as `v0.1.1` to publish it as a release.
To have those builds signed, add these repository secrets: `MACOS_CERT_P12` (the certificate exported as .p12, base64),
`MACOS_CERT_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID` and `NOTARY_PASSWORD` (an app-specific password).

## Releasing

To cut a release, raise `VERSION` in `Packaging/package.sh` and push to `main` (or push a `v*` tag). GitHub builds the disk image, publishes the release, and updates the [Homebrew tap](https://github.com/psyduckbuilds/homebrew-stickback) so `brew upgrade --cask stickback` picks up the new build.

The tap update needs one repository secret, `TAP_TOKEN`: a fine-grained personal access token with **Contents: read and write** on `psyduckbuilds/homebrew-stickback`. Without it the build still publishes the release and just skips the cask bump.

## Files

`Core.swift`, `When.swift` and `Words.swift` have the rules, tested by `Checks/main.swift`. `Store.swift` saves the data.
`AppDelegate.swift` runs the menu bar, timer and notes. `StickyView.swift` is a note on the screen. `Paper.swift` has the glass and paper look. The `*View.swift` files are the screens.

## License

[MIT](LICENSE)
