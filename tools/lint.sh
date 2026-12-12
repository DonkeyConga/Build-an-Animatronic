#!/usr/bin/env bash
# Selene lint over src, tests and tools. Needs `selene` on PATH (github.com/Kampfkarren/selene).
# selene.toml uses roblox-lite.yml (Roblox globals) because `selene generate-roblox-std` needs network access.
set -eu
cd "$(dirname "$0")/.."
command -v selene >/dev/null 2>&1 || { echo "lint: selene not found" >&2; exit 2; }
exec selene src tests tools
