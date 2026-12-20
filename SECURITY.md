# Security

## Reporting a problem

Please report security problems privately, not as a public issue: on this repository, open the **Security** tab and choose **Report a vulnerability** ([direct link](https://github.com/ThePhilDiamond/airchive/security/advisories/new)). Only the maintainer can read it, and you'll get a reply there. Say what you found, how to reproduce it, and which version and macOS version you used.

## Supported versions

The latest release. Fixes go into a new release rather than older ones.

## What Airchive can see and do

- **Accessibility, for the AirDrop window.** With your permission in System Settings ▸ Privacy & Security ▸ Accessibility, Airchive watches Finder's windows to find the AirDrop window, and draws its History button and pane over it. It doesn't read or change anything in other apps' windows.
- **One key, only while the pane is open.** While the History pane is on screen, Airchive takes the Escape key (`RegisterEventHotKey`) so Escape closes the pane. It sees no other keys, and gives Escape back when the pane closes.
- **The system log, AirDrop lines only.** Airchive runs macOS's `/usr/bin/log` to read the AirDrop lines of the `com.apple.sharing` subsystem: at launch, when the pane opens, once a day, an hour after a read that failed, at once if the clock is set back, and while a transfer is under way.
- **The optional logging profile.** It turns on private data for one log category (`com.apple.sharing`, `AirDropNW`), so those lines show device names, file names, and counts. Any app on the Mac that can read the system log can read them too. Removing the profile stops new lines showing them; lines already logged stay until macOS drops them.
- **Its own folder.** Transfers are saved in `~/Library/Application Support/Airchive/history.sqlite`, in a folder readable by your account only (folder 0700, file 0600), and kept for a year; Clear History empties it. Each transfer holds what macOS logged: time, outcome, the other device's name, model, and identifiers (including the Contacts card macOS matched it to), the number and size of the files, and each file's name and folder. If the history file is ever damaged, Airchive sets it aside in the same folder as `history-damaged.sqlite`, starts a new one, and deletes the damaged copy after a year. The same folder may hold `layout.txt`, an optional layout setting.
- **Files, only when you ask.** Export writes a CSV file to Downloads. Showing a file in Finder opens a Finder window. Uninstall moves Airchive and its history to the Trash.
- **Open at login**, as a login item (`SMAppService`) you can turn off in Airchive's settings or in System Settings ▸ General ▸ Login Items.
- **No network.** Airchive makes no network connections, and sends nothing anywhere.
- **No administrator password for Airchive itself**, and no helper tools or background services beyond the app. The optional profile is a system-wide setting, so macOS asks for an administrator password to install or remove it.

## Builds

Release builds are made by GitHub Actions from the tagged code ([.github/workflows/release.yml](.github/workflows/release.yml)) and are ad hoc signed, not notarized by Apple. They are signed with the hardened runtime, so macOS won't let another program load its own code into Airchive and use its Accessibility permission (on a Mac with System Integrity Protection on, as it is by default). Each release lists a SHA-256 checksum for its download; check yours with:

```bash
shasum -a 256 ~/Downloads/Airchive-v0.1.zip
```

Put the version you downloaded in place of `v0.1`; the result must match the release's checksum.
