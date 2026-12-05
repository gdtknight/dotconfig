**English** | [한국어](./CLAUDE.ko.md)

# Dotconfig Repository Agent Guidelines

This repository is the central configuration repository managing macOS and Linux environments (Neovim, LLM coding agents, IDE, shells, terminal tools, and packages).

---

## 1. Core Working Principles

1. **Single Source of Truth (SSoT)**:
   - Never edit target system paths directly (`~/.config`, `~/.claude`, `~/.gemini`, `~/.codex`, `~/Library/...`). Always modify files inside `dotconfig/` and apply them through the installer.
   - All target paths are connected via symbolic links managed by `install.sh`, so repository edits take effect immediately.

2. **Sensitive Data & Dynamic State Isolation**:
   - Never commit or track authentication tokens (`oauth_creds.json`, `auth.json`, `token*`), session histories (`history.jsonl`, `*.sqlite*`), or process locks/sockets in Git.
   - Manage only pure declarative configurations (`settings.json`, `config.json`, `rules/`, `agents/`, `skills/`, `hooks/`) inside the repository.

---

## 2. Module-Specific Rules

1. **Cross-Vendor LLM Agent Sync (`agents/`)**:
   - Maintain shared guidelines, specialized agents, standalone skills, and shared MCP servers in `agents/shared/` (`INSTRUCTIONS.md`, `rules/`, `agents/*.md`, `skills/<name>/`, `mcp.json`) as the single source of truth. Do **not** split files inside `agents/shared/` into `.md`/`.ko.md` pairs, as `install.sh agents` links them directly into tool directories.
   - When adding a new subagent, provide both `agents/shared/agents/<name>.md` and `agents/codex/agents/<name>.toml`. When adding a multi-file skill directory (e.g., `graphify`), place it under `agents/shared/skills/<name>/` so `install.sh agents` synchronizes Claude (`~/.claude/skills`), Gemini (`~/.gemini/config/skills`), and Codex (`~/.codex/skills`) automatically.
   - To add or toggle cross-vendor MCP servers, edit `agents/shared/mcp.json` (pure declarative URL/stdio entries with zero secrets) and run `./install.sh agents` so `sync_mcp.py` regenerates `agents/gemini/mcp_config.json`, `agents/codex/config.toml`, and `~/.claude.json` (`mcpServers`).

2. **Package Management (`Brewfile`)**:
   - Declare macOS-only applications (GUI Casks) and fonts strictly inside the `if OS.mac?` block so rootless Ubuntu/Linux installations run without errors.

3. **IDE & Extensions (`ide/`)**:
   - Manage Antigravity IDE (`settings.json`, `keybindings.json`) and extension lists (`extensions.txt`) declaratively.
   - After installing new extensions inside the IDE, export them to `extensions.txt` with `./install.sh --dump-extensions`.

4. **Shell & Terminal Tools (`zsh/`, `alacritty/`, `wezterm/`, `tmux/`)**:
   - Ensure Oh My Zsh, Powerlevel10k, Tmux plugins (TPM), and Nerd Fonts (D2Coding, ComicShannsMono, including macOS CoreText registration) bootstrap cleanly during `install.sh`.

---

## 3. Script & Documentation Integrity

1. **Synchronized Updates (`install.sh`, `README*.md`, `docs/`, Wiki)**:
   - Whenever modules, files, templates, or packages are added or removed, keep `install.sh` link functions and bilingual documentation (`README.md`, `README.en.md`, `docs/ARCHITECTURE.md`, `docs/ARCHITECTURE.ko.md`) aligned in the same change.
   - `docs/ARCHITECTURE.md` and `docs/ARCHITECTURE.ko.md` act as 1:1 local offline mirrors of the GitHub Wiki `Architecture-EN.md` and `Architecture.md` pages.
   - Preserve the `AGENTS.md -> CLAUDE.md` symlink.

2. **Compatibility & Safety Guarantees**:
   - `install.sh` must remain runnable on stock macOS Bash (3.2+) with zero extra dependencies and must preserve `--dry-run` simulation and automatic timestamped backups (`~/.dotconfig_backups`).

---

## 4. Verification & Git Workflow

1. **Verify Before Applying**:
   - After any modification, run `./install.sh --dry-run <module>` (or `./install.sh --dry-run all`) to check syntax and ensure no unintended file overwrites occur.
2. **Runtime Verification**:
   - Run `./install.sh <module>` when needed to verify symlink creation and CLI integration directly.
3. **Branch Strategy & Release Flow (`main` Protected / `dev` Integration / `release/*` Hardening)**:
   - **`main`**: Protected release branch (direct push blocked; accepts PRs **only** from `release/*` or `hotfix/*` with passing `verify` CI — direct `dev` → `main` PRs are blocked by `ci.yml`).
   - **`dev`**: Active integration branch. Register a GitHub Issue first (`.github/ISSUE_TEMPLATE/`), branch off `dev` (`feat/<N>-<desc>`, `fix/<N>-<desc>`, `refactor/<N>-<desc>`, `docs/<N>-<desc>`), and merge back into `dev` via PR (`Closes #<N>`). Because `main` is the repository's default branch, merging into `dev` does **not** auto-close linked issues via `Closes #<N>` — run `gh issue close <N> --reason completed` explicitly after merging into `dev`.
   - **Release & Documentation Sync (`dev` → `release/vX.Y.Z` → `main` → `dev`)**:
     1. Trigger `.github/workflows/release-cut.yml` (`workflow_dispatch`) with `vX.Y.Z` (and optional `create_rc_tag`) to branch `release/vX.Y.Z` off `dev`, optionally publish a `vX.Y.Z-rc.1` Pre-release, and open a Draft Release PR into `main`.
     2. On `release/vX.Y.Z`, update `README.md`, `README.en.md`, `docs/ARCHITECTURE*.md`, and the GitHub Wiki (`gdtknight/dotconfig.wiki.git`) plus any release hardening fixes, then mark the PR **Ready for review** so `verify` CI runs.
     3. Merge into `main` using **Create a merge commit** (never squash, so PR labels are preserved for `.github/release.yml` notes).
     4. Create and push an annotated tag on `main` (`git tag -a vX.Y.Z -m "Release vX.Y.Z" && git push origin vX.Y.Z`) so `.github/workflows/release.yml` creates a Draft Release; review the categorized notes, publish the release, and close the milestone.
     5. Merge the auto-created `main` → `dev` back-merge PR (`.github/workflows/backmerge.yml`) using **Create a merge commit** to sync release changes back into `dev`.
4. **Commit Standards**:
   - Strictly follow Conventional Commits (`feat:`, `fix:`, `refactor:`, `docs:`, `chore:`, etc.) and Chris Beams' 7 rules (imperative English mood, capitalized subject line <= 50 chars without trailing period).
