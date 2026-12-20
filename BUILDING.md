# Building Airchive

## What you need

- A Mac with Apple silicon, running macOS 27 or later.
- Xcode 27 or later, or its Command Line Tools (in Terminal, `xcode-select --install`).

## Build

In Terminal, from the folder you cloned:

```bash
scripts/build-app.sh
```

This builds `build/Airchive.app`, signed ad hoc for this Mac. Open it from Finder, or drag it to Applications first.

Each new build is a new app to macOS, so you turn Airchive on again in System Settings ▸ Privacy & Security ▸ Accessibility after rebuilding. If the old entry is still listed, remove it with the minus button first.

## Test

```bash
scripts/test.sh
```

This builds the app, runs its selftest (`build/Airchive.app/Contents/MacOS/Airchive --selftest`), and builds and runs the recorder's tests. Every check must pass; the CI runs the same script on each pull request.

```bash
scripts/test.sh --breaks
```

Also breaks each tested mechanism on purpose, one at a time, and checks that a test notices. It takes several minutes. Run it when you change how the recorder or the settings window works.

The selftest writes two test settings domains (`airchive.selftest` and `test.airchive`) to your `~/Library/Preferences` and deletes them when it ends. It reads Airchive's own settings and checks that it leaves them as they were. It doesn't read your history or the system log.

## The parts

- `Sources/Airchive`: the History button and pane, the settings window, and the app itself.
- `Sources/Recorder`: reads macOS's AirDrop log lines and keeps the history in SQLite.
- `Tests/Recorder`: the recorder's tests, and the script that breaks it on purpose. `Tests/RecorderCLI` is a small command-line tool for trying the recorder on its own.
- `Resources`: the app's Info.plist, the logging profile's template, and sample files for the selftest.
