#!/bin/bash
# Génère le projet Xcode avec XcodeGen, pris tout prêt : sur les Mac Intel, Homebrew le compile
# depuis ses sources (plusieurs minutes) ; il ne sert que de secours.
set -euo pipefail
URL=https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
if curl -sSL --fail --retry 5 --retry-all-errors --connect-timeout 15 --max-time 90 -o /tmp/xcodegen.zip "$URL"; then
  echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  /tmp/xcodegen.zip" | shasum -a 256 -c
  unzip -qo /tmp/xcodegen.zip -d /tmp
  /tmp/xcodegen/bin/xcodegen generate
else
  HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install xcodegen
  xcodegen generate
fi
