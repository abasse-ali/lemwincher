#!/bin/bash
# Vérifie les types de l'app, de l'extension et des tests, sans rien produire.
set -uo pipefail
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
FRAMEWORKS="$(xcrun --sdk iphonesimulator --show-sdk-platform-path)/Developer"
OPTIONS=(-sdk "$SDK" -target x86_64-apple-ios26.0-simulator -swift-version 5 -parse-as-library -enable-testing)
OUT=$(mktemp -d)
FAILED=0

check() {
  local name=$1
  shift
  if "$@" > "$OUT/$name.log" 2>&1; then
    echo "✓ $name"
  else
    FAILED=1
    echo "✗ $name"
    grep -E "error:" "$OUT/$name.log" | sort -u | head -120
    grep -qE "error:" "$OUT/$name.log" || tail -n 30 "$OUT/$name.log"
  fi
}

app() { find Lemwincher Shared -name '*.swift'; }

# L'app et l'extension en même temps ; le module de l'app sert ensuite aux tests.
check app xcrun swiftc -typecheck -j4 "${OPTIONS[@]}" -module-name Lemwincher $(app) &
A=$!
check extension xcrun swiftc -typecheck "${OPTIONS[@]}" -module-name LemwincherWidgets $(find LemwincherWidgets Shared -name '*.swift') &
B=$!
check module xcrun swiftc -emit-module "${OPTIONS[@]}" -module-name Lemwincher -emit-module-path "$OUT/Lemwincher.swiftmodule" $(app) &
C=$!
wait $A; wait $B; wait $C

if [ -f "$OUT/Lemwincher.swiftmodule" ]; then
  XCTEST=(-I "$OUT" -F "$FRAMEWORKS/Library/Frameworks" -I "$FRAMEWORKS/usr/lib")
  check tests xcrun swiftc -typecheck "${OPTIONS[@]}" "${XCTEST[@]}" -module-name LemwincherTests $(find LemwincherTests -name '*.swift')
  check parcours xcrun swiftc -typecheck "${OPTIONS[@]}" "${XCTEST[@]}" -module-name LemwincherUITests $(find LemwincherUITests -name '*.swift')
fi
# Les vérifications lancées en arrière-plan ne rendent pas leur échec par la variable : on relit les journaux.
if grep -lqE "error:" "$OUT"/*.log; then FAILED=1; fi
exit $FAILED
