#!/bin/sh
# Builds a copy of the app without the hardened runtime and checks that scripts/check-signature.sh fails on it: first
# as it is, then with its flag test switched off, so its injection test alone has to catch it.
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/repo"
cp -R Package.swift Sources Resources scripts "$dir/repo/"
sed 's/codesign --force --options runtime --sign -/codesign --force --sign -/' scripts/build-app.sh > "$dir/repo/scripts/build-app.sh"
if cmp -s scripts/build-app.sh "$dir/repo/scripts/build-app.sh"; then echo "NOT FOUND | the hardened runtime flag in build-app.sh"; exit 1; fi
"$dir/repo/scripts/build-app.sh" > /dev/null 2>&1
if "$dir/repo/scripts/check-signature.sh" "$dir/repo/build/Airchive.app" > /dev/null 2>&1; then
    echo "MISSED | signed without the hardened runtime"; exit 1
fi
echo "caught | signed without the hardened runtime"
case "$(csrutil status 2>&1 || true)" in
    *"status: enabled."*) ;;
    *) echo "skipped | an injected library, with the flag test off: System Integrity Protection is not on here, so the"
       echo "          injection test is skipped (see scripts/check-signature.sh)"
       echo "1 of 1 breaks caught (1 skipped)"; exit 0 ;;
esac
sed 's/\*,runtime,\*) ;;/*) ;;/' scripts/check-signature.sh > "$dir/repo/scripts/check-signature.sh"
if cmp -s scripts/check-signature.sh "$dir/repo/scripts/check-signature.sh"; then echo "NOT FOUND | the flag test in check-signature.sh"; exit 1; fi
if "$dir/repo/scripts/check-signature.sh" "$dir/repo/build/Airchive.app" > /dev/null 2>&1; then
    echo "MISSED | an injected library, with the flag test off"; exit 1
fi
echo "caught | an injected library, with the flag test off"
echo "2 of 2 breaks caught"
