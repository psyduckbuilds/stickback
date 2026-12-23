**Download** the `.dmg` below, open it, and drag Stickback into Applications. Needs macOS 13 or later, on Apple silicon or Intel.

This is an early test build. If it isn't signed yet, your Mac will warn you the first time:

1. Open Stickback from Applications. macOS says it can't check it. Click **Done**.
2. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to Stickback.
3. Open it again and click **Open**.

Still blocked, or told the app is damaged? Run `xattr -dr com.apple.quarantine /Applications/Stickback.app` in Terminal and open it again. Installing with Homebrew (`brew install --cask psyduckbuilds/stickback/stickback`) skips this warning altogether.

Stickback lives in the menu bar, with no Dock icon. Press **Option-Space** to write your first note.
