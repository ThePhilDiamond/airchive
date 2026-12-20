# Airchive

Transfer history for AirDrop.

## What it is

Airchive is a small, free, open-source helper for macOS. It adds a History button to the AirDrop window in Finder. The button opens a list of what you have sent and received with AirDrop: when, with whom, how many files, and how each transfer ended (delivered, declined, not accepted, canceled, or failed). Click a transfer to see its files, and show them in Finder if they are still there.

Airchive has no Dock icon and no menu bar icon; its only window is its settings, which open at setup and when you open Airchive again. It starts when you log in and stays out of the way until you open the AirDrop window.

## Privacy

- Airchive reads what macOS already writes about AirDrop in its own system log, and keeps a list of transfers in a file on your Mac (`~/Library/Application Support/Airchive/history.sqlite`), readable only by your account. For each transfer it keeps what macOS logged: the time, the outcome, the other device's name, model, and identifiers (including the Contacts card macOS matched it to, if any), the number and total size of the files, and each file's name and folder. It keeps a year of history. The trash button in the History pane (Clear History) empties it.
- Nothing leaves your Mac. Airchive has no account, no analytics, and makes no network connections.
- Export saves a spreadsheet file (CSV) to your Downloads folder, only when you ask.
- What Airchive can see and do, in detail: [SECURITY.md](SECURITY.md).

## System requirements

macOS 27 or later, on a Mac with Apple silicon. Airchive finds the AirDrop window by its title, AirDrop, and has been tested only with macOS in English.

## Quick start

1. Download `Airchive-vX.Y.zip` from the [Releases page](../../releases), open it, and drag Airchive to your Applications folder.
2. Open Airchive. It isn't notarized by Apple yet, so macOS stops it the first time. Go to System Settings ▸ Privacy & Security, scroll down, and choose **Open Anyway** next to Airchive.
3. Airchive's settings window opens with two steps:
   - **Step 1: Allow Airchive in Accessibility.** This adds the History button to the AirDrop window. Accessibility lets an app see and use other apps' windows; Airchive uses it only for the AirDrop window.
   - **Step 2, optional: Show device names and file names.** macOS hides these in its AirDrop log. A small profile shows them for AirDrop only. macOS asks for an administrator password to install it. Without it, you still see when each transfer happened and how it ended.
4. Open AirDrop in Finder and click **History** at the bottom right.

Airchive records transfers from the moment it is set up. Earlier transfers may be missing: macOS keeps its AirDrop log for only a few days (3 to 7 in testing), and hides names in it without the profile.

## About the logging profile

The profile changes one setting: it stops macOS hiding names in its AirDrop log lines. It cannot manage your Mac, though macOS lists it under Device Management. Any app that can read the system log can then read those names too. You can remove it at any time in System Settings ▸ General ▸ Device Management; macOS asks for an administrator password.

## Known limits

Airchive reads lines macOS writes for its own use, and Apple doesn't document them. So far:

- Only completed sends have been seen in a real log. The other outcomes (declined, not accepted, canceled, failed) and received transfers are read from the line formats in macOS's own code, and are covered by tests but not yet confirmed on a real transfer.
- For received files, where they landed (and so whether Show in Finder can find them) is untested on a real transfer.
- A macOS update can change these lines without notice.

Report anything that looks wrong: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Uninstall

Open Airchive (from Applications) to show its settings window, then choose **Uninstall Airchive…**. It moves Airchive and your history to the Trash, stops it opening at login, and removes it from Accessibility. Then remove the profile, if you installed it, in Device Management.

If Airchive won't open: quit it if it is running (Activity Monitor, search Airchive, then Quit), move it from Applications to the Trash, remove it from System Settings ▸ General ▸ Login Items and from System Settings ▸ Privacy & Security ▸ Accessibility (select it, then the minus button), and move the folder `~/Library/Application Support/Airchive` to the Trash (in Finder, Go ▸ Go to Folder).

## Tips

Airchive is free. If it helps you, you can leave a one-time tip through [GitHub Sponsors](https://github.com/sponsors/ThePhilDiamond). A tip is optional and unlocks nothing; Airchive stays free either way. Tips go through GitHub, under GitHub's privacy statement; the maintainer sees a sponsor's name and amount only as GitHub shares them, and Airchive itself holds no payment data.

## Building it yourself

See [BUILDING.md](BUILDING.md).

## License

Airchive is free software under the [GNU AGPL v3.0 only](LICENSE), and also available under a commercial license ([COMMERCIAL.md](COMMERCIAL.md)). Use of the app is covered by [TERMS.md](TERMS.md). Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

AirDrop, Finder, Mac, and macOS are trademarks of Apple Inc., registered in the U.S. and other countries and regions. Airchive isn't made, endorsed, or supported by Apple ([TRADEMARKS.md](TRADEMARKS.md)).
