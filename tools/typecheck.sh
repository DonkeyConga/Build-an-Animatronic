#!/usr/bin/env bash
# Strict Luau type check (luau-lsp + Roblox definitions). Usage: tools/typecheck.sh [files...]
# Env overrides: LUAU_LSP (binary), LUAU_DEFS (definitions file).
set -eu

LUAU_LSP="${LUAU_LSP:-luau-lsp}"
LUAU_DEFS="${LUAU_DEFS:-/usr/local/share/luau/globalTypes.d.luau}"

fail() {
	echo "typecheck: $*" >&2
	exit 2
}

command -v "$LUAU_LSP" >/dev/null 2>&1 || fail "luau-lsp not found ($LUAU_LSP)"
command -v rojo >/dev/null 2>&1 || fail "rojo not found"
[ -f "$LUAU_DEFS" ] || fail "Roblox definitions not found: $LUAU_DEFS"

# Resolve file arguments to absolute paths before changing directory.
args=()
for f in "$@"; do
	[ -f "$f" ] || fail "no such file: $f"
	args+=("$(cd "$(dirname "$f")" && pwd)/$(basename "$f")")
done

cd "$(dirname "$0")/.."
SOURCEMAP="${TMPDIR:-/tmp}/bab-sourcemap.json"
rojo sourcemap default.project.json -o "$SOURCEMAP" >/dev/null

if [ "${#args[@]}" -gt 0 ]; then
	files=("${args[@]}")
else
	mapfile -t files < <(git ls-files 'src/*.luau')
fi

rc=0
out=$("$LUAU_LSP" analyze --platform roblox \
	--definitions=@roblox="$LUAU_DEFS" \
	--sourcemap "$SOURCEMAP" "${files[@]}" 2>&1) || rc=$?

# luau-lsp repeats diagnostics for files reached through require; dedupe on the full header
# line (path, line, col, message), keeping each diagnostic's continuation lines.
report=$(printf '%s\n' "$out" | awk '
	/\): [A-Za-z]+:/ { show = 0
		if ($0 ~ /\): [A-Za-z]*Error/ && !($0 in seen)) { seen[$0] = 1; show = 1 }
	}
	show { print }
')
errors=$(printf '%s\n' "$out" | grep -E '\): [A-Za-z]*Error' | sort -u | wc -l || true)

if [ "$errors" -gt 0 ]; then
	printf '%s\n' "$report"
	echo "typecheck: ${#files[@]} files, $errors errors"
	exit 1
fi
if [ "$rc" -ne 0 ]; then
	printf '%s\n' "$out"
	fail "luau-lsp exited $rc without reporting errors"
fi
echo "typecheck: ${#files[@]} files, 0 errors"
