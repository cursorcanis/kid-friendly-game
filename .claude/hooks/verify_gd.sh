#!/bin/bash
# PostToolUse: validate GDScript after a .gd edit.
#
# Async + asyncRewake: never blocks an edit, silent on success, wakes the model
# only when something actually broke.
#
# Two gates, cheapest first:
#   1. godot --check-only --script <file>
#      GDScript has no tsc, so this is the closest analogue. It parses the one
#      edited file and, because project.godot sets untyped_declaration=2 and the
#      unsafe_* warnings to error, it fails on untyped code (ARPG_SPEC.md s6).
#   2. the GUT suite
#      Catches the regressions that matter here -- damage pipeline, affix rolls,
#      RNG determinism -- which a parse check cannot see.
#
# Runs in Git Bash. Paths arrive Windows-style (c:/...).
set -uo pipefail

payload=$(cat)
file=$(printf '%s' "$payload" | python -c \
  "import sys,json
try:
    d=json.load(sys.stdin)
except Exception:
    print(''); raise SystemExit
ti=d.get('tool_input') or {}
tr=d.get('tool_response') or {}
print(tr.get('filePath') or ti.get('file_path') or '')" 2>/dev/null)

case "$file" in
  *.gd) ;;
  *) exit 0 ;;
esac

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

# pwd yields a Git Bash path (/c/Users/...) but the hook payload carries a
# Windows path (C:/Users/...), and godot.exe is a native binary that cannot read
# the former. Convert once, up front, and use the Windows form everywhere below.
# Without this the prefix match at the bottom never fires and the hook exits 0
# on every edit -- a gate that silently passes is worse than no gate.
if command -v cygpath >/dev/null 2>&1; then
  winroot=$(cygpath -m "$root")
else
  winroot=$(printf '%s' "$root" | sed -E 's#^/([a-zA-Z])/#\1:/#')
fi

# Stay silent until the project is actually a Godot project with tests wired up.
# Without these guards the hook fires on every edit in a bare repo and reports a
# failure that has nothing to do with the code.
[ -f "$root/project.godot" ] || exit 0
[ -f "$root/addons/gut/gut_cmdln.gd" ] || exit 0

# WinGet could not create its own `godot` alias without admin rights, so the
# shim in Links/ is the reliable entry point. Fall back to it when PATH in this
# shell predates the install.
godot_bin=$(command -v godot 2>/dev/null)
if [ -z "$godot_bin" ]; then
  shim="$LOCALAPPDATA/Microsoft/WinGet/Links/godot.cmd"
  [ -f "$shim" ] && godot_bin="$shim"
fi
[ -n "$godot_bin" ] || exit 0

# Absolute path -> res:// path, case-insensitively (Windows paths vary in drive
# letter case between tools).
norm_root=$(printf '%s' "$winroot" | tr 'A-Z\\' 'a-z/')
norm_file=$(printf '%s' "$file" | tr 'A-Z\\' 'a-z/')
case "$norm_file" in
  "$norm_root"/*) rel="${norm_file#"$norm_root"/}" ;;
  *) exit 0 ;;  # edited file lives outside the project; nothing to check
esac

# Gate 1 -- parse and type-check the edited file.
out=$("$godot_bin" --headless --path "$winroot" --check-only --script "res://$rel" 2>&1)
status=$?

# A script that declares a new `class_name`, or references one added moments
# ago, is not in Godot's global class cache until the project is rescanned. That
# shows up here as "Could not find type" / "Identifier not found" for a type
# that is in fact perfectly valid. Rescan once and retry rather than reporting a
# failure that does not exist -- but only on that specific signature, so real
# typos in type names still fail on the second pass.
if [ $status -ne 0 ] \
   && printf '%s' "$out" | grep -qE "Could not find type|Identifier not found"; then
  "$godot_bin" --headless --path "$winroot" --editor --quit >/dev/null 2>&1
  out=$("$godot_bin" --headless --path "$winroot" --check-only --script "res://$rel" 2>&1)
  status=$?
fi

if [ $status -ne 0 ]; then
  echo "GDScript check FAILED after editing $(basename "$file"):"
  printf '%s\n' "$out" | grep -E "SCRIPT ERROR|Parse Error|error" | head -20
  exit 2
fi

# Gate 2 -- full suite. GUT exits non-zero when any test fails (verified).
out=$("$godot_bin" --headless --path "$winroot" \
      -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit 2>&1)
if [ $? -ne 0 ]; then
  echo "GUT suite FAILED after editing $(basename "$file"):"
  # GUT colourises its output; the escape codes are noise in a rewake message.
  printf '%s\n' "$out" | sed -E 's/\x1b\[[0-9;]*m//g' \
    | grep -E "\[Failed\]|Failing Tests|failing tests" | head -20
  exit 2
fi
exit 0
