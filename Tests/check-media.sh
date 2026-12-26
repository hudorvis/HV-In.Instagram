#!/bin/bash
set -euo pipefail
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
arch="$(uname -m)"
xcrun --sdk macosx swiftc -target "$arch-apple-macosx14.0" \
  InInstagram/Models.swift InInstagram/InstagramAPI.swift InInstagram/MediaStore.swift \
  Tests/MediaChecks.swift -o "$tmpdir/check-media"
"$tmpdir/check-media"
