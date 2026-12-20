# Contributing to Airchive

Thanks for helping. There are three easy ways in.

## Report a problem

[Open an issue](../../issues/new/choose) with the Airchive version (select Airchive in Finder, then File ▸ Get Info), your macOS version, what you did, and what happened. Say whether the logging profile is installed. Leave out anything private, such as names of people, devices, or files from your history: issues are public.

## Suggest an idea

[Open an issue](../../issues/new/choose) saying what Airchive should do and what problem that solves. Airchive is meant to stay small, so ideas that keep it simple are the likeliest to be taken up.

## Send code

1. Read [BUILDING.md](BUILDING.md) and get a build running.
2. Make your change on a branch and open a pull request. Say what it changes and how you tested it.
3. The app's selftest and the recorder's tests must pass ([BUILDING.md](BUILDING.md) says how); the CI runs both on every pull request.
4. The first time, the CLA bot asks you to sign the [Contributor License Agreement](CLA.md) by leaving a comment with the sentence it gives. You do this once for each version of the agreement, not on every pull request. It lets the project offer Airchive under both licenses (see [COMMERCIAL.md](COMMERCIAL.md)); you keep your copyright, and what's published under the AGPL stays under the AGPL.
   - Everyone whose work is in the pull request signs for themselves, including every person named in a `Co-authored-by` line. Nobody signs for someone else.
   - Opening a pull request, or ticking a box in its description, isn't signing; only the bot's sentence is.
   - If you'd rather not sign, open an issue that describes the change instead.

### Using AI tools

You can use AI tools to help with a contribution. You're responsible for it as if you'd typed it: read and test every line, and make sure you have the right to submit it, as the [CLA](CLA.md) asks. An AI tool can't sign the CLA, so name it in an `Assisted-by:` line at the end of the commit message, not as a co-author, for example `Assisted-by: Claude Code`. Airchive's own commits follow the same rule.

### How changes reach main

- Every change arrives as a pull request and is merged by squashing, so main reads as one commit per change.
- Start every branch from main, never from another pull request's branch.
- The CI must pass, and the maintainer reviews and approves.

### Changelog

If your change is something a user would notice, add one line in plain words under "Unreleased" at the top of [CHANGELOG.md](CHANGELOG.md).

### Writing the docs

Write for someone who has never opened Terminal. Every step names where it happens and what to press. Plain words, US English, the Oxford comma, no em dashes, and no exclamation marks.

### How the code is meant to work

- **Small.** Airchive does one thing: keep a history of AirDrop transfers and show it in the AirDrop window. A feature earns its place by serving that.
- **Only the AirDrop window.** Airchive uses Accessibility only to find the AirDrop window and draw over it, and reads only AirDrop's lines in the system log.
- **Everything stays on the Mac.** No network connections and no analytics.
- **Unknown stays unknown.** A value macOS didn't log is shown as unknown, never as zero, an empty name, or a guess.
- **Light on the Mac.** React to events where macOS sends them, keep any timer cheap and rare, and do no real work while the AirDrop window is closed. Check it in Activity Monitor.
- **License-clean dependencies.** MIT, BSD, Apache-2.0, and similar only. No GPL, AGPL, or LGPL code linked into what ships, because it would stop Airchive from being offered under a commercial license. The project has no dependencies today. Anything taken from another project, even an approach, is credited in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) with its license.
- **No personal data in the repository.** Tests and examples use made-up names, files, and times, never a real history.
- **Comments explain why.**

## Code of conduct

Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md). To report a problem privately, use the repository's **Security** tab, **Report a vulnerability**, with a title starting "Conduct:"; only the maintainer can read it.

## Security problems

See [SECURITY.md](SECURITY.md). Please don't open a public issue for those.
