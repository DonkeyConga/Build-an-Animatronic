#!/usr/bin/env bash
# Strict Luau type check (luau-lsp + Roblox definitions). Usage: tools/typecheck.sh [files...]
set -eu
cd "$(dirname "$0")/.."
SOURCEMAP="${TMPDIR:-/tmp}/bab-sourcemap.json"
rojo sourcemap default.project.json -o "$SOURCEMAP"
if [ "$#" -gt 0 ]; then
	files=("$@")
else
	mapfile -t files < <(git ls-files 'src/*.luau')
fi
out=$(luau-lsp analyze --platform roblox \
	--definitions=@roblox=/usr/local/share/luau/globalTypes.d.luau \
	--sourcemap "$SOURCEMAP" "${files[@]}" 2>&1) || true
# luau-lsp repeats diagnostics for files reached through require; dedupe by location.
errors=$(printf '%s\n' "$out" | grep -E '\): [A-Za-z]*Error' | sort -u | wc -l) || errors=0
if [ "$errors" -gt 0 ]; then
	printf '%s\n' "$out" | awk '/^\//{key=$0; show=!(key in seen); seen[key]=1} show'
fi
if [ "$errors" -gt 0 ]; then
	echo "typecheck: ${#files[@]} files, $errors errors"
	exit 1
fi
echo "typecheck: ${#files[@]} files, 0 errors"
