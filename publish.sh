#!/bin/zsh
# Publishes a draft release. It first adds a signed appcast.xml, which installed copies read to find the update.
# Usage: ./publish.sh v1.7
# Needs gh, and the "fndri_unsleep" Sparkle signing key in this Mac's Keychain.
set -euo pipefail
cd "${0:A:h}"
tag=$1
if [[ $(gh release view $tag --json isDraft --jq .isDraft) != true ]]; then
  echo "There is no draft release for $tag." >&2
  exit 1
fi

xcodebuild -resolvePackageDependencies -project Unsleep.xcodeproj -scheme Unsleep \
  -clonedSourcePackagesDirPath build/packages > /dev/null
rm -rf build/appcast
gh release download $tag -p Unsleep.dmg -D build/appcast
gh release view $tag --json body --jq .body > build/appcast/Unsleep.md
build/packages/artifacts/sparkle/Sparkle/bin/generate_appcast --account fndri_unsleep --embed-release-notes \
  --download-url-prefix "https://github.com/fndri/unsleep/releases/download/$tag/" build/appcast
gh release upload $tag build/appcast/appcast.xml --clobber
gh release edit $tag --draft=false
