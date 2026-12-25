#!/bin/bash
# Démarre un simulateur iPhone pour le SDK de Xcode et affiche son identifiant.
#   simulateur.sh [dark|light]
set -euo pipefail
SDK=$(xcrun --sdk iphonesimulator --show-sdk-version)
# L'iPhone 15 de l'utilisateur ; à défaut, le plus proche parmi ceux de la machine.
UDID=$(xcrun simctl create "iPhone 15 de test" com.apple.CoreSimulator.SimDeviceType.iPhone-15 \
  "com.apple.CoreSimulator.SimRuntime.iOS-${SDK//./-}" 2>/dev/null) \
  || UDID=$(xcrun simctl list devices available -j | python3 "$(dirname "$0")/pick_simulator.py" "$SDK")
xcrun simctl list devices available | grep "$UDID" >&2
xcrun simctl boot "$UDID" >&2 || true
xcrun simctl bootstatus "$UDID" -b >&2 || true
# L'iPhone de l'utilisateur est en mode sombre : les captures d'écran aussi, sauf demande contraire.
xcrun simctl ui "$UDID" appearance "${1:-dark}" >&2 || true
echo "$UDID"
