#!/bin/sh
# Checks a built Airchive.app: its signature is valid and has the hardened runtime, and a library injected with
# DYLD_INSERT_LIBRARIES does not run inside it. Usage: scripts/check-signature.sh build/Airchive.app
set -eu
app="$1"
codesign --verify --strict "$app"
echo "signature: $(codesign -dv "$app" 2>&1 | grep -o 'flags=[^ ]*')"
echo "System Integrity Protection: $(csrutil status 2>&1)"
echo "boot-args: $(nvram boot-args 2>/dev/null | cut -f2- || true)"
flags=$(codesign -dv "$app" 2>&1 | sed -n 's/.*flags=\(0x[0-9a-f]*\)(\(.*\)).*/\2/p')
case ",$flags," in
    *,runtime,*) ;;
    *) echo "FAIL  $app is signed without the hardened runtime (flags: $flags)"; exit 1 ;;
esac
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
printf '#include <stdio.h>\n__attribute__((constructor)) static void hello(void) { printf("INJECTED\\n"); }\n' > "$dir/inject.c"
clang -dynamiclib -o "$dir/inject.dylib" "$dir/inject.c"
if DYLD_INSERT_LIBRARIES="$dir/inject.dylib" "$app/Contents/MacOS/Airchive" --selftest 2>&1 | grep -q INJECTED; then
    echo "FAIL  a library injected with DYLD_INSERT_LIBRARIES ran inside $app"; exit 1
fi
echo "ok    signed with the hardened runtime, and an injected library does not run"
