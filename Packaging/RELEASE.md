## What's new in 0.2.0

A new look, and notes that show how long you have been avoiding them.

- **Later is one click.** It sends a note to your next review. **Pick a time** lets you choose another.
- **Putting a note off shows.** The corner folds further each time, and the note says "Put off once" or "Put off twice".
- **Twice is enough.** After that a note offers **Do it now** (a 10 minute timer), **Set a date** or **Let it go**.
- **You write on yellow paper**, and new notes are plain yellow. Notes you already have keep their color and pattern.
- **All notes** shows notes waiting for a decision large, and the rest as simple rows.

**Changed:** any new time you give a note that has come back now counts as putting it off. Before, only "Next review" did. Changing the time before a note is due is still free.

## Install

**Download** the `.dmg` below, open it, and drag Stickback into Applications. Needs macOS 13 or later, on Apple silicon or Intel.

This is an early test build. If it isn't signed yet, your Mac will warn you the first time:

1. Open Stickback from Applications. macOS says it can't check it. Click **Done**.
2. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to Stickback.
3. Open it again and click **Open**.

Still blocked, or told the app is damaged? Run `xattr -dr com.apple.quarantine /Applications/Stickback.app` in Terminal and open it again. Installing with Homebrew (`brew install --cask psyduckbuilds/stickback/stickback`) skips this warning altogether.

Stickback lives in the menu bar, with no Dock icon. Press **Option-Space** to write your first note.
