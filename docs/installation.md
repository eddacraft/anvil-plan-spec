# Installation

## Quick Install

macOS / Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install | bash
```

Windows PowerShell:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1)))
```

Windows with Scoop:

```powershell
scoop install https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/packaging/scoop/aps.json
```

In an interactive terminal the no-argument installer downloads the native
binary and immediately opens its `aps init` TUI. This is one continuous
onboarding journey on macOS, Linux, and Windows PowerShell. Use `--menu` for
the advanced installer picker:

1. **Install the APS CLI** on this machine
2. **Initialize APS planning** in this repository
3. **Initialize this repository for an AI agent** (minimal layer + next steps)
4. **Upgrade** an existing APS project
5. **Add a tool integration**

Pick non-interactively with a flag (required when there is no terminal, e.g.
in CI):

```bash
curl -fsSL .../scaffold/install | bash -s -- --cli       # CLI only, machine-wide
curl -fsSL .../scaffold/install | bash -s -- --onboard   # install CLI, then init
curl -fsSL .../scaffold/install | bash -s -- --menu      # advanced mode picker
curl -fsSL .../scaffold/install | bash -s -- --init      # scaffold this repo
curl -fsSL .../scaffold/install | bash -s -- --agent     # minimal agent bootstrap
curl -fsSL .../scaffold/install | bash -s -- --upgrade   # upgrade in place
curl -fsSL .../scaffold/install | bash -s -- --setup claude-code   # add one integration
```

PowerShell uses the same flags after the scriptblock call:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --cli
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --onboard
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --init
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --agent
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --upgrade
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --setup opencode
```

`--init` is **minimal by default**: it writes planning content (`plans/` with
rules, templates, `project-context.md`, `issues.md`) and the `.aps/config.yml`
project contract — nothing else. The global `aps` binary on your PATH drives
the repo. Opt into a heavier footprint with flags:

```bash
curl -fsSL .../scaffold/install | bash -s -- --init --local-cli   # also vendor the bash CLI into .aps/
curl -fsSL .../scaffold/install | bash -s -- --init --hooks       # also install hook scripts
```

Add hooks, agents, or tool skills any time after init with `aps setup`
(see [usage](usage.md)). To pick AI agent ports interactively, run `aps init`
from the installed CLI for the Ratatui onboarding wizard.

On Windows, the native `aps.exe` from the PowerShell installer or Scoop carries
the native user command surface. PowerShell users do not need WSL or Git
Bash for ordinary planning workflows. Audit execution currently launches bash;
use `aps audit --no-run` and run validation directly in PowerShell instead. Agent and contributor automation may still choose those shells.

## Global Install

Install the APS CLI system-wide so `aps` is available in any directory:

```bash
# Linux/macOS
curl -fsSL https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install | bash -s -- --global
```

```powershell
# Windows — scriptblock form forwards flags correctly
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --global
```

This is **binary-first** (D-034): `--cli` installs the prebuilt native
`aps` binary to `~/.aps/bin` and adds it to your shell PATH. It falls back to
the bash/PowerShell CLI (`bin/aps` + `lib/`) only when no release binary exists
for your platform, the download fails, or you force it with `--bash`. No
project files are created -- use `aps init` inside a project directory for that.

To use a custom location, set `APS_HOME`:

```bash
curl -fsSL .../install | APS_HOME=/opt/aps bash -s -- --global
```

```powershell
$env:APS_HOME = "$HOME\Tools\aps"
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --global
```

To update a global installation, run `aps update --global` from the
installed CLI. That fetches the current GitHub-release binary into
`~/.aps/bin` (or `$APS_HOME/bin`):

```bash
aps update --global
```

Pin a release for the native global updater with APS_VERSION (or VERSION).
PowerShell scopes this override and restores the previous setting:

```powershell
$PreviousVersion = $env:APS_VERSION
try {
    $env:APS_VERSION = 'v0.9.0'
    aps update --global
    if ($LASTEXITCODE -ne 0) { throw 'Global update failed' }
} finally { $env:APS_VERSION = $PreviousVersion }
```

Bash:

```bash
APS_VERSION=v0.9.0 aps update --global
```

Other channels still work the same way you installed:

```bash
cargo binstall aps-cli                                  # prebuilt binary
cargo install aps-cli                                   # build from source
curl -fsSL .../scaffold/install | bash -s -- --cli      # install script

# Bash/PowerShell runtime only (air-gapped installs) — refresh in place:
curl -fsSL .../scaffold/update | bash -s -- --global
```

PowerShell equivalents:

```powershell
aps update --global
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --cli
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/update.ps1))) --global
```

> Note: `aps update` without flags reconciles a **project's** generated
> files. `aps update --global` upgrades the machine-wide CLI. A native
> `~/.aps/bin/aps` is never overwritten with the bash/PowerShell runtime.

### Uninstall by installation channel

APS has no uninstall command. Close APS sessions and preserve plans, user
context, and backups. Do not delete a project's .aps directory to remove the CLI.

- **Scoop (Windows):** use `scoop uninstall aps`; upgrades use
  `scoop update aps`, not the script install's global updater.
- **Cargo (either platform):** use `cargo uninstall aps-cli` and update
  through Cargo.
- **Script/zip:** locate the actual executable first. Inspect and remove only
  its dedicated installation directory (default ~/.aps, Windows $HOME\.aps,
  or your chosen APS_HOME); preserve unrelated contents. On Windows remove
  only its bin entry using **Edit environment variables for your account →
  Path**, then reopen the terminal. On Unix remove only APS's PATH addition
  from the relevant shell startup file. Never replace the entire PATH.

```powershell
Get-Command aps.exe -All | Select-Object Source
# After removal and a new terminal, verify that install is no longer found:
Get-Command aps.exe -ErrorAction SilentlyContinue
```

## Release Channels

The native `aps` binary is built for five targets (Linux x86_64/aarch64,
macOS x86_64/aarch64, Windows x86_64) and published to GitHub releases. Every
channel references the **same semver** as the release tag (D-036), and a
project pins its toolchain with `cli_version` in `.aps/config.yml` — not a
channel-specific pin.

```bash
# 1. Install script (binary-first) — pin an exact release with VERSION:
curl -fsSL https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/v0.9.0/scaffold/install | VERSION=v0.9.0 bash -s -- --cli

# 2. cargo-binstall — fetch the prebuilt binary from GitHub releases (no build):
cargo binstall aps-cli

# 3. cargo install — build from source (requires the Rust toolchain):
cargo install aps-cli
```

On Windows, install via the script (`--cli` pulls `aps.exe`) or **Scoop**:

```powershell
$env:APS_VERSION = "v0.9.0"
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --cli

# Or use Scoop
scoop install https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/packaging/scoop/aps.json
```

> **crates.io status:** `aps-cli` publishes to crates.io — `cargo install
> aps-cli` builds from source and `cargo binstall aps-cli` fetches the prebuilt
> release binary. The install script and Scoop remain available as alternatives.

Maintainers: the release bump checklist (tag → GitHub assets → crates.io →
Scoop) lives in the header of `.github/workflows/release.yml`.

## Install Options

```bash
# Install in a specific directory
curl -fsSL https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install | bash -s -- ./my-project

# Install a specific version
curl -fsSL https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install | VERSION=v0.3.0 bash
```

```powershell
# Initialize a specific directory
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --init .\my-project

# Install a specific version
$env:APS_VERSION = "v0.9.0"
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --cli
```

By default `--init` does not install hooks or a project-local CLI. Pass
`--hooks` to add hook scripts under `.aps/scripts/`, or `--local-cli`
(alias `--bash`) to vendor the bash CLI into `.aps/bin` + `.aps/lib` for
air-gapped or pinned-toolchain projects. In non-interactive mode (piped
without a terminal), the minimal default is used.

## Add Integrations (`aps setup`)

After the minimal `aps init`, add optional pieces with `aps setup`. Run it
with no argument for an interactive picker, or name a component to install
exactly one thing:

```bash
aps setup                 # interactive picker
aps setup cli             # vendor the bash CLI into .aps/bin + .aps/lib
aps setup hooks           # install hook scripts into .aps/scripts
aps setup agent           # minimal plans + agent next-steps file
aps setup claude-code     # add a tool integration (skill + agents)
aps setup all --yes       # full footprint (CLI + hooks + Claude Code)
```

Tool names accepted by `aps setup <tool>`: `claude-code`, `copilot`,
`codex`, `opencode`, `grok`, `antigravity`, `amp`, `gemini-cli`, `windsurf`,
`roo-code`, `openclaw`, `cursor`, `generic`. The `all` flow installs a bulky
footprint and asks for confirmation first (skip it with `--yes`). Every
other shortcut writes only the component you name. The native `aps` binary
ships a Ratatui picker for the same flows; the bash CLI uses a numbered
prompt.

## Update Existing Project

The installed native CLI updates project assets on every platform. PowerShell:

```powershell
aps update 'C:\Work\My Project'
if ($LASTEXITCODE -ne 0) { throw 'Project APS update failed' }
```

Quote paths containing spaces and review local changes first. This command
updates project assets, not the machine-wide executable.

If you already have APS installed and want to pull the latest templates,
rules, and skill files:

```bash
curl -fsSL https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/update | bash
```

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/update.ps1)))
```

Your specs are preserved -- the updater only replaces templates, rules,
the CLI, and skill files. It does not touch your `index.aps.md`, module
specs, or action steps.

The updater always delivers the **current (v2) layout** (D-043). A v2
project (one with `.aps/config.yml`) is refreshed in place. A legacy v1
project (root `aps-planning/`, `.claude/commands/`, root `bin/` + `lib/`)
is migrated on the spot: legacy trees are backed up to
`.aps/backup/<timestamp>/` and removed, `.aps/config.yml` is created, and
the packaged skill payload lands in the managed skill trees with
`.aps-managed.json` markers. After an update no root `aps-planning/` or
`.claude/commands/` remains. The refresh itself is delegated to a capable
`aps` CLI (the native binary on PATH, or the project's vendored
`.aps/bin` runtime); when neither is available the updater fetches the
pinned CLI into a temp dir and uses that, so managed markers are never
skipped.

**Updated files** (only those a project actually has — a minimal install has no
vendored CLI to refresh):

- `plans/aps-rules.md` (agent guidance — APS-managed)
- `plans/modules/.module.template.md`, `.simple.template.md`, `.index-monorepo.template.md`
- `plans/execution/.actions.template.md`
- The vendored CLI (`.aps/bin/aps` + `.aps/lib/`) **only if** you installed it
  with `--local-cli` (or your v1 project vendored one at the root); otherwise
  the global `aps` binary is updated separately
  (see [Global Install](#global-install))
- The APS skills (`aps-planning` and `plan-doctor` under `.claude/skills/`
  and/or `.agents/skills/`), hook scripts (`.aps/scripts/` — only when
  already installed, or when a v1 migration found hooks wired into your Claude
  settings), and agent definitions for any AI tools you added
  (`.claude/agents/`, `.github/agents/`, `.opencode/agents/`, etc.)

**Preserved:** your `plans/index.aps.md`, module specs, `plans/project-context.md`,
`plans/issues.md`, action plans, and anything under `plans/decisions/` or
`plans/designs/`.

Skill trees also carry a managed inventory sidecar (`.aps-managed.json`) next to
`SKILL.md`. `aps update` uses it to refresh APS-owned skill content safely: it
will not overwrite skill files you have modified (dirty), and it can adopt a
matching unmanaged install by writing the marker only. `aps doctor` reports each
installed skill root as fresh, stale, dirty, unmanaged, broken, or absent (empty).
All three CLIs — the native binary, the bash fallback, and the PowerShell
fallback — write and honour the same marker byte-for-byte (D-042), so a tree
installed by one can be verified and updated by any other.

## Project Config Contract (`.aps/config.yml`)

`aps init` writes `.aps/config.yml`, the per-repo contract the global `aps`
binary reads by walking up from the current directory. Its contract fields:

```yaml
cli_version: 0.6.0       # toolchain semver, stamped from the running binary
plans_dir: plans/        # where plan documents live
docs_dir: docs/          # where generated docs live
tooling_root: .aps/      # APS-owned tooling root
```

- **`proactive_promote`** (optional, default `false`) promotes eligible Draft
  items automatically; see
  [aps promote](usage.md#aps-promote-module--fill-the-ready-queue).
- **`cli_version`** pins the toolchain a project expects. `aps init` stamps it
  from the running binary; `aps init --from <config>` replays an existing pin,
  and warns + inherits the current version when an older config predates the
  field. `aps update` compares the pin to the running CLI: interactively it
  offers to rewrite the pin, keep the pin and show how to install a matching
  CLI, or continue without changing the pin; non-interactively it warns and
  continues. Project-scoped commands (`lint`, `next`, …) also warn on mismatch
  and fail under `--strict`.
- **`plans_dir` / `docs_dir` / `tooling_root`** are runtime defaults, not just
  init metadata — a monorepo can set `plans_dir: packages/foo/plans/`. Explicit
  flags (`--plans`, …) override them.
- Unknown keys are ignored for forward compatibility, so newer fields never
  break an older CLI.

Both the native binary and the bash CLI write these same contract keys.

## Migrate (Remove Generated Bloat)

Older or heavier installs scatter generated files across the repo (root
`bin/` + `lib/`, a v1 `aps-planning/` skill dir, `.claude/commands/`, and a
vendored `.aps/bin` + `.aps/lib`). `aps migrate` diagnoses the project and
removes that bloat safely so the repo can run on the global `aps` binary
instead.

```bash
aps migrate            # dry run — diagnoses, shows what would be removed
aps migrate --apply    # back up to .aps/backup/<timestamp>/, then remove
aps migrate --apply --yes   # non-interactive

# Or via curl, without a local CLI (the dry run is agent-safe — it writes nothing):
curl -fsSL https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/upgrade | bash
curl -fsSL .../scaffold/upgrade | bash -s -- --apply --yes
```

The native commands are identical in PowerShell:

```powershell
aps migrate
aps migrate --apply
aps migrate --apply --yes
```

`migrate` **dry-runs by default** and never deletes user content: `plans/**`,
`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, and settings files are protected. Every
removed path is copied to `.aps/backup/<timestamp>/` first. Hook paths in
`.claude/settings.local.json` are rewritten from `aps-planning/scripts/` to
`.aps/scripts/` (with a backup) when kept. Files that can't be classified as
APS-generated (e.g. a `lib/` mixing APS and your own scripts) are listed for
manual review and left untouched.

## Migrating to the Global Binary

Windows users install the binary via PowerShell or Scoop, then run these native
commands inside the project. Review the preview and backups before applying.
The direnv instructions further below are Unix-only.

```powershell
aps doctor
if ($LASTEXITCODE -ne 0) { Write-Warning 'Inspect diagnostics before continuing' }
aps migrate
if ($LASTEXITCODE -ne 0) { throw 'Migration preview failed' }
# Only after reviewing the preview:
# aps migrate --apply
```

Projects that adopted APS before the binary-first model carry a vendored bash
CLI (root `bin/` + `lib/`, or `.aps/bin` + `.aps/lib`) and often a direnv
`PATH_add bin` entry. Move them onto the single global `aps` binary like so:

1. **Diagnose** — `aps doctor` reports the global binary version, whether the
   project's `cli_version` matches, any leftover vendored CLI trees, an
   incomplete `~/.aps/lib/` (e.g. a runtime missing `audit.sh`), and stale
   direnv entries. It only reads — safe to run anywhere.

   ```bash
   aps doctor
   ```

2. **Install the global binary** (if not already on PATH) — see
   [Release Channels](#release-channels):

   ```bash
   curl -fsSL .../scaffold/install | bash -s -- --cli     # binary-first
   ```

3. **Pin the toolchain** — add `cli_version` to `.aps/config.yml` so the repo
   declares the release it expects (see
   [Project Config Contract](#project-config-contract-apsconfigyml)). `aps init`
   stamps it on new projects; for older configs, add it by hand.

4. **Remove the vendored bloat** — run `aps migrate` (dry-run first), which
   backs up and removes root `bin/`, `lib/`, and `.aps/lib/`, rewrites stale
   hook paths, pins `cli_version`, and drops the direnv `PATH_add bin` per the
   rules above. `aps migrate --apply` performs it.

5. **Drop direnv activation (optional)** — `aps migrate --apply` removes the
   `PATH_add bin` line for you; re-run `direnv allow` to refresh the cache.

**Bash-only / air-gapped users** can stay on the vendored runtime: keep it
fresh with `scaffold/update --global`, and re-run `aps doctor` — an incomplete
`~/.aps/lib/` is reported as a problem.

**CI** can switch from a git-SHA checkout of the bash CLI to a pinned release:
install the binary for the `cli_version` in `.aps/config.yml`, then run `aps`
directly (config discovery finds `plans_dir` — no `--plans` needed). Add
`--strict` to fail the job on toolchain drift. See
[usage → CI Integration](usage.md#ci-integration).

## Windows Details

Use native aps.exe in Windows PowerShell 5.1 or PowerShell 7. No WSL, Git Bash,
administrator shell, or execution-policy relaxation is needed for a user-owned
binary install. The published Windows archive is aps-x86_64-pc-windows-gnu.zip;
there is no separate ARM64 binary. The installer selects x64 for ARM64/WOW64;
execution depends on Windows' x64 compatibility support. CI exercises this zip
on native Windows under both shells, not the outstanding interactive Warp
verification (CIB-010).

### Verify the executable and PATH

```powershell
$ApsHome = if ($env:APS_HOME) { $env:APS_HOME } else { Join-Path $HOME '.aps' }
$Aps = Join-Path $ApsHome 'bin\aps.exe'
& $Aps --version
if ($LASTEXITCODE -ne 0) { throw 'APS version check failed' }
Get-Command aps.exe -All | Select-Object Source
```

The explicit path works before PATH refresh and with spaces in your home folder.
Reopen the whole terminal application if new tabs inherit a stale PATH. If
multiple copies appear, choose the one matching your installation channel.
The aps.ps1 fallback is not the native TUI/full command surface; see
[usage](usage.md#windows).

### Install or initialise

Recommended PowerShell install:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1)))
```

That command installs `aps.exe` and opens its TUI. To install only the command,
add `--cli`; to use the advanced installer picker, add `--menu`:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --cli
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --menu
```

To initialize the current repository directly:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --init
```

To install a specific version, set `APS_VERSION` before invoking the script:

```powershell
$env:APS_VERSION='v0.9.0'
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/EddaCraft/anvil-plan-spec/main/scaffold/install.ps1))) --cli
```

The installer adds `~\.aps\bin` to your user PATH when you agree to the prompt.
Restart the terminal if a new session cannot find `aps` immediately. If your
PowerShell execution policy blocks local scripts, use the native `aps.exe`
installed by `--cli` or install through Scoop.

## Manual Setup

If you prefer to set things up by hand (binary-first, the same shape `aps init`
produces):

1. Install the global `aps` binary (see [Release Channels](#release-channels)),
   or vendor the bash CLI by copying `bin/aps` + `lib/` into `.aps/` only if you
   need an air-gapped / pinned toolchain
2. Copy the contents of `scaffold/plans/` into your project's `plans/`
3. Add `.aps/config.yml` with `cli_version`, `plans_dir`, `docs_dir`, and
   `tooling_root` (the project contract — see above)
4. Edit `plans/index.aps.md` to define your plan's scope and modules
5. Create modules by copying templates (remove the leading dot from filenames)
6. Add Work Items when a module is ready for implementation
7. Add tool skills/agents (Claude Code, Codex, …) later with `aps setup <tool>`

## What Gets Installed

`aps init` is **binary-first and minimal** (D-034 / INSTALL-018): the global
`aps` binary on your PATH is the CLI, so a fresh project gets only planning
content plus the project contract — no vendored CLI tree, no root `bin/` or
`lib/`:

```text
plans/
├── aps-rules.md                     # Agent guidance (APS-managed)
├── project-context.md               # Project-specific context (you own this)
├── index.aps.md                     # Your main plan
├── issues.md                        # Dev-time discoveries (ISS-NNN / Q-NNN)
├── modules/
│   ├── .module.template.md          # Module template
│   ├── .simple.template.md          # Simple feature template
│   └── .index-monorepo.template.md  # Index for monorepos
├── execution/
│   └── .actions.template.md         # Action plan template
├── decisions/                       # ADRs (optional, empty by default)
└── designs/                         # Technical designs (optional)

.aps/
└── config.yml                       # Project contract (cli_version, paths) — required
```

Everything else is **opt-in** — a default `aps init` writes none of it:

```text
.aps/bin/aps + .aps/lib/   # Vendored bash CLI — only with --local-cli / --bash
                           #   (air-gapped or pinned toolchains)
.aps/scripts/              # Hook scripts — only with --hooks
.claude/skills/, .claude/agents/, .github/agents/, .opencode/agents/,
.codex/config.toml, .agents/ …   # Tool integrations — via `aps setup <tool>`
```

Add any of these after init with `aps setup` (see
[Add Integrations](#add-integrations-aps-setup)). `.aps/config.yml` is the only
required `.aps/` file; `.aps/bin/` is optional and present only when you vendor
the CLI.

`.aps/context/` is created on first `aps start` and holds ephemeral context
packages — it's added to `.gitignore` automatically.

## Next Steps

After installation:

1. Edit `plans/index.aps.md` to define your plan
2. Copy templates to create modules (remove the leading dot)
3. Point your AI agent at `plans/aps-rules.md`, or run `aps next` to start working

For a full walkthrough, see the [Getting Started](getting-started.md) guide.
For the command reference, see [usage.md](usage.md).
