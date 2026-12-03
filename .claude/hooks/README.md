# Claude Code hooks in this repo

What is wired, why, and how to change it.

## What is active

| Event | Matcher | Script | Effect |
|---|---|---|---|
| PreToolUse | `Bash\|PowerShell` | `guard_commands.py` | Denies secret-leaking / history-rewriting commands; asks before destructive ones |
| PreToolUse | `Write\|Edit` | `guard_writes.py` | Denies edits to credential files |
| PostToolUse | `Write\|Edit` | `verify_gd.sh` | GDScript check + GUT suite after a `.gd` edit (async; speaks only on failure) |

All three live in **`.claude/settings.json`** (committed). They are portable: the
guards only inspect strings, and the verifier resolves the project root from its
own location rather than hardcoding a path.

**`.claude/settings.local.json`** (gitignore this) holds only machine and
account preferences — model, permission mode, allowlist. No hooks.

## Why these particular rules

Generic hook advice ("block `rm -rf`, lint on save") is mostly noise. These
target what this repo can actually lose:

- **Dotenv files and key material → `deny` on read-to-stdout and on write.**
  Printing one into a transcript leaks it, and transcripts are long-lived.
  `.env.example` is deliberately *not* protected — keeping it current is normal
  work.
- **Force-push → `deny`.** Rewrites published history. Revert instead.
- **`git reset --hard`, `git clean -f`, recursive `rm` → `ask`.** All have
  legitimate uses, so they prompt rather than block.
- **GDScript validation after edits.** `asyncRewake`, so it never blocks an edit
  and stays silent while the code is good — it interrupts only when something
  broke.

`verify_gd.sh` runs two gates. First `godot --check-only --script` on the edited
file: GDScript has no `tsc`, so this plus the warnings-as-errors settings in
`project.godot` is what enforces the static typing rule in ARPG_SPEC.md §6.
Then the GUT suite, which catches the regressions a parse check cannot see —
damage pipeline, affix rolls, RNG determinism.

It no-ops until the project actually has a `project.godot` and
`addons/gut/gut_cmdln.gd`. Until then it is silent by design, not broken.

**Gotcha this hook already hit:** `pwd` in Git Bash returns `/c/Users/...`, but
the hook payload carries `C:/Users/...` and `godot.exe` is a native binary that
cannot read the Git Bash form. The script converts via `cygpath -m` up front. If
you edit the path handling, re-run the failure tests below — a version of this
hook that silently exits 0 on every edit looks identical to a passing one.

## Editing the rules

Patterns live in the `DENY` / `ASK` lists in `guard_commands.py` and `PROTECTED`
in `guard_writes.py`. After any change, re-run the pipe tests:

```bash
echo '{"tool_input":{"command":"cat .env.local"}}' | python .claude/hooks/guard_commands.py
echo '{"tool_input":{"file_path":"src/.env"}}'     | python .claude/hooks/guard_writes.py
```

For `verify_gd.sh`, test the failure paths, not just the happy path. Both of
these must print a message and exit 2:

```bash
P="$(pwd)"
# gate 1 -- untyped declaration
printf 'extends RefCounted\n\nvar oops = 1\n' > scripts/core/_probe.gd
echo "{\"tool_input\":{\"file_path\":\"$P/scripts/core/_probe.gd\"}}" | bash .claude/hooks/verify_gd.sh
rm -f scripts/core/_probe.gd

# gate 2 -- failing test
printf 'extends GutTest\n\nfunc test_x() -> void:\n\tassert_eq(1, 2, "x")\n' > tests/test_zz_probe.gd
echo "{\"tool_input\":{\"file_path\":\"$P/tests/test_zz_probe.gd\"}}" | bash .claude/hooks/verify_gd.sh
rm -f tests/test_zz_probe.gd
```

Empty output = no opinion (command proceeds under normal permission rules).
Otherwise it prints a `permissionDecision` of `deny` or `ask`.

A guard that is too aggressive is worse than none — it trains you to approve
without reading. Prefer `ask` over `deny` whenever a command has any legitimate
use in this project.

## Notes for this machine

- **No `jq`.** Git Bash here ships without it, so the jq one-liners in most hook
  documentation silently produce nothing. These hooks parse stdin with `python`
  (3.12, on PATH) instead.
- **Hooks run in Git Bash**, not PowerShell. Paths arrive Windows-style
  (`c:/...`).
- **Config changes need a reload.** The settings watcher only tracks directories
  that had a settings file at session start. If a hook edit seems inert, open
  `/hooks` once or restart the session.

Authoritative reference: `/hooks` in-session, or the hook schema in Claude Code's
settings documentation.
