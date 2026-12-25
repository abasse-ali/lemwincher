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
# De 4 à 10 minutes sur ces machines ; au-delà, il est bloqué et ne démarrera plus : on le relance.
pret() { perl -e 'alarm shift; exec @ARGV' "$1" xcrun simctl bootstatus "$UDID" -b >&2; }
if ! pret 720; then
  echo "Simulateur bloqué, relancé" >&2
  perl -e 'alarm shift; exec @ARGV' 60 xcrun simctl shutdown "$UDID" >&2 || true
  xcrun simctl boot "$UDID" >&2 || true
  pret 720 || true
fi
# L'iPhone de l'utilisateur est en mode sombre : les captures d'écran aussi, sauf demande contraire.
xcrun simctl ui "$UDID" appearance "${1:-dark}" >&2 || true
echo "$UDID"
