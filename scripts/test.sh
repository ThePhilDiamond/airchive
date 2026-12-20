#!/bin/sh
# Runs every check, headless: the app's selftest (from the built app, so its bundle resources are there) and the
# recorder's tests, and checks the app's signature. With --breaks, also breaks each tested mechanism on purpose and
# checks that a test notices.
set -eu
cd "$(dirname "$0")/.."
scripts/build-app.sh
build/Airchive.app/Contents/MacOS/Airchive --selftest
scripts/check-signature.sh build/Airchive.app
mkdir -p .build/tests
swiftc -Onone -o .build/tests/recorder-tests Sources/Recorder/*.swift Tests/Recorder/main.swift
.build/tests/recorder-tests
swiftc -O -o .build/tests/airchive-recorder Sources/Recorder/*.swift Tests/RecorderCLI/main.swift
if [ "${1:-}" = "--breaks" ]; then
    /usr/bin/python3 Tests/Recorder/break.py
    /usr/bin/python3 Tests/setup-breaks.py
    Tests/signature-break.sh
fi
