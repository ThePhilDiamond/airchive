#!/bin/sh
# Checks a built Airchive.app: its signature is valid and has the hardened runtime, and, on a Mac with System Integrity
# Protection on, that a library injected with DYLD_INSERT_LIBRARIES does not run inside it. With SIP off, macOS lets
# such a library into a hardened app (seen on GitHub's xcode-27 runner, where SIP is off), so there the injection test
# is skipped with a notice and only the flag is checked. Usage: scripts/check-signature.sh build/Airchive.app
set -eu
app="$1"
codesign --verify --strict "$app"
flags=$(codesign -dv "$app" 2>&1 | sed -n 's/.*flags=\(0x[0-9a-f]*\)(\(.*\)).*/\2/p')
sip=$(csrutil status 2>&1 || true)
echo "signature flags: $flags"
echo "$sip"
case ",$flags," in
    *,runtime,*) ;;
    *) echo "FAIL  $app is signed without the hardened runtime (flags: $flags)"; exit 1 ;;
esac
echo "ok    signed with the hardened runtime"
case "$sip" in
    *"status: enabled."*) ;;
    *) echo "SKIP  the injection test: System Integrity Protection is not on here, and with it off macOS lets"
       echo "      DYLD_INSERT_LIBRARIES into hardened apps, so the test would say nothing about the app."
       echo "      It runs on a Mac with SIP on (the default)."
       exit 0 ;;
esac
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
printf '#include <stdio.h>\n__attribute__((constructor)) static void hello(void) { printf("INJECTED\\n"); }\n' > "$dir/inject.c"
clang -dynamiclib -o "$dir/inject.dylib" "$dir/inject.c"
if DYLD_INSERT_LIBRARIES="$dir/inject.dylib" "$app/Contents/MacOS/Airchive" --selftest 2>&1 | grep -q INJECTED; then
    echo "FAIL  a library injected with DYLD_INSERT_LIBRARIES ran inside $app"; exit 1
fi
echo "ok    a library injected with DYLD_INSERT_LIBRARIES does not run"
