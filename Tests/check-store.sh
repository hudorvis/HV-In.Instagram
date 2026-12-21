#!/bin/bash
set -euo pipefail
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
arch="$(uname -m)"
xcrun --sdk macosx swiftc -target "$arch-apple-macosx14.0" InInstagram/Models.swift InInstagram/Access.swift Tests/StoreChecks.swift -o "$tmpdir/check-access"
"$tmpdir/check-access"
