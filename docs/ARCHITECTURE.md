**English** | [한국어](./ARCHITECTURE.ko.md)

> Local offline mirror synchronized 1:1 with the GitHub Wiki [Architecture-EN](https://github.com/gdtknight/dotconfig/wiki/Architecture-EN) page.

# Dotconfig Architecture Guide

Declarative **Single Source of Truth (SSoT)** design, runtime workflows, bottom-up installation sequence, symlink mapping, and **Architecture Decision Records (ADRs)** for macOS and Ubuntu Linux (including rootless cluster hosts).

---

## 1. System Context (C4 Model)

```mermaid
flowchart TD
    Dev["Developer (macOS / Ubuntu)"]
    Repo["dotconfig Repository (Single Source of Truth)"]
    Inst["install.sh (Bash 3.2+ Orchestrator)"]
    Backup["Backup Store (~/.dotconfig_backups)"]

    Dev -->|"Runs CLI / Web Installer"| Inst
    Repo -->|"Symlink Sources & Templates"| Inst
    Inst -. "Snapshots Collisions" .-> Backup

    Inst --> Pkg["Homebrew / Rootless Linuxbrew & Nerd Fonts"]
    Inst --> Git["Multi-Account Git & Scoped SSH"]
    Inst --> Zsh["Zsh (.zshrc, .p10k.zsh) & Tmux / Herdr TUI / WezTerm"]
    Inst --> Nvim["Neovim (LazyVim) & 9 Plugins"]
    Inst --> Ide["Antigravity IDE / VS Code / IntelliJ (18 Extensions)"]
    Inst --> Agents["AI Agents (Claude Code, Gemini CLI, Codex)"]
    Inst --> FmtDocker["Formatter Image (dotconfig-formatter:latest)"]

    Agents -->|"PreToolUse / PostToolUse / Stop"| Hook["Unified Lifecycle Hook (hook.py)"]
    Hook -->|"docker run --rm (or Local Fallback)"| FmtDocker
```

---

## 2. Core Runtime Workflows

### 2.1 Idempotent Deployment & Safe Backup Flow

```mermaid
sequenceDiagram
    actor User
    participant CLI as install.sh
    participant FS as Target Filesystem
    participant BK as Backup (~/.dotconfig_backups)

    User->>CLI: ./install.sh [--dry-run] [--force] <module>
    CLI->>FS: Inspect target path
    alt Target is already linked to repo source
        CLI-->>User: Skip (idempotent no-op)
    else Target exists and differs
        CLI->>BK: Move target to backup_YYYYMMDD_HHMMSS/
        CLI->>FS: ln -sfn <repo_src> <target>
    else Target does not exist
        CLI->>FS: ln -sfn <repo_src> <target>
    end
```

### 2.2 Cross-Platform AI Agent Lifecycle Hook (`hook.py`)

```mermaid
sequenceDiagram
    actor Agent as AI Agent (Claude / Gemini / Codex)
    participant Hook as hook.py
    participant Guard as Security Guard (PreToolUse)
    participant Docker as dotconfig-formatter:latest

    Agent->>Hook: stdin JSON (toolCall or tool_name/tool_input)
    Hook->>Hook: extract_tool_info(payload)

    alt Event == PreToolUse
        Hook->>Guard: Check check_dangerous_command(), is_dangerous_rm(), is_dangerous_chmod()
        Hook->>Guard: Check symlinks, write payloads, SENSITIVE_FILE_PATTERN & SECRET_PATTERNS
        alt Policy Violation or Invalid JSON (Fail-Closed)
            Guard-->>Agent: Exit 2 + JSON decision "deny"
        else Safe Operation
            Guard-->>Agent: Exit 0 + JSON decision "allow"
        end
    else Event == PostToolUse (Write/Edit Tools)
        Hook->>Docker: docker run --rm (--network=none, --cap-drop=ALL, non-root --user, -v file_dir:/workspace)
        alt Docker Unavailable (8s timeout)
            Hook->>Hook: Fallback to local formatter binary (4s timeout)
        end
        Hook-->>Agent: Exit 0
    end
```

---

## 3. Bottom-Up Execution Order (`./install.sh all`)

CLI and headless foundations run first, followed by optional interactive Git account setup and a trailing GUI phase (`run_gui_phase`) gated on display availability on Linux.

| Step | Function / Module | Scope | Notes |
| :---: | :--- | :--- | :--- |
| **1** | `install_packages` | Homebrew (macOS), Ubuntu `sudo` (`apt` + latest CLIs), or Rootless Linuxbrew | Overridable via `--use-apt` / `--rootless` |
| **2** | `link_git_base` | `~/.gitconfig`, `~/.gitignore` symlinks | Establishes Git defaults before later clones |
| **3** | `link_zsh` | Oh My Zsh, `.zshrc`/`.zprofile`/`.p10k.zsh`, P10k, plugins | Sets `/etc/shells` & `chsh -s zsh` on Ubuntu `sudo` |
| **4** | `link_tmux` | `~/.tmux.conf`, TPM clone, 9 Tmux plugins | OSC 52 clipboard & conditional battery bar |
| **5** | `link_herdr` | Herdr TUI (`herdr`) CLI install & `~/.config/herdr/config.toml` | File-level symlink (isolates runtime sockets, logs & sessions) |
| **6** | `link_nvim` | `~/.config/nvim` symlink | LazyVim + 9 custom plugins |
| **7** | `link_agents` | MCP sync, rules, 13 subagents, skills, `hook.py`, 3 CLIs | Supports `--skip-agents-cli`; warns on CLI install failure |
| **8** | `setup_git_accounts` | Single/multi workspaces, `ed25519` keys, `includeIf`, `pbcopy` prompts | Blank Account 1 skips; blank Account 2 enables single-account mode |
| **9** | `run_gui_phase`<br>(`fonts`, `terminal`, `ide`) | Nerd Fonts, `wezterm`/`none`, IDE configs & 18 extensions | Default on macOS; skipped on headless Linux unless `--gui` |

---

## 4. Detailed Symlink Mapping

| Module | Repository Source | macOS Target (`$HOME`) | Ubuntu/Linux Target (`$HOME`) | Mechanism |
| :--- | :--- | :--- | :--- | :--- |
| **Neovim** | `nvim` | `~/.config/nvim` | `~/.config/nvim` | Directory symlink (LazyVim, 9 custom plugins) |
| **Zsh** | `zsh/{.zshrc,.zprofile,.p10k.zsh}` | `~/.zshrc`, `~/.zprofile`, `~/.p10k.zsh` | Same as macOS | File symlinks + OMZ, P10k & plugin bootstrap |
| **Git** | `git/{.gitconfig,.gitignore}` | `~/.gitconfig`, `~/.gitignore`, `~/Projects/<account>/` | Same as macOS | File symlinks + `includeIf` SSH & signing |
| **Tmux** | `tmux/tmux.conf` | `~/.tmux.conf` | Same as macOS | File symlink + auto TPM & 9 Tmux plugins sync |
| **Herdr TUI** | `herdr/config.toml` | `~/.config/herdr/config.toml` | Same as macOS | File symlink + official TUI install (`~/.local/bin/herdr`) |
| **Terminal & Fonts** | `wezterm/wezterm.lua` | `~/.wezterm.lua`, `~/Library/Fonts` | Same + `~/.config/wezterm/wezterm.lua`, `~/.local/share/fonts` | WezTerm (default) / skip link + GUI-phase fonts |
| **Claude** | `agents/shared/*`, `agents/claude/settings.json` | `~/.claude/{CLAUDE.md,rules,agents,skills/*,hooks,settings.json}` | Same as macOS | Shared rules, subagents, skills, hooks + CLI |
| **Gemini / AGY** | `agents/shared/*`, `agents/gemini/*` | `~/.gemini/{GEMINI.md,agents}`, `~/.gemini/config/{rules,hooks,mcp_config.json,skills/*}` | Same as macOS | Shared rules, skills, MCP + `agy` CLI |
| **Codex** | `agents/shared/*`, `agents/codex/*` | `~/.codex/{AGENTS.md,config.toml,rules,agents,hooks,skills/*/SKILL.md}` | Same as macOS | Shared rules, skills, TOML wrappers + CLI |
| **IDE (AGY / Code)** | `ide/antigravity-ide/*` | `~/Library/Application Support/Antigravity IDE/User/*` | `~/.config/Code/User/*` (`~/goinfre` isolation) | Settings links, 18 extensions & Docker v29+ patch |
| **IntelliJ IDEA** | `ide/intellij/*` | `~/Library/Application Support/JetBrains/IntelliJIdea*/*` | `~/.config/JetBrains/IntelliJIdea*/*` | Keymap (`macOS.xml`), VM options & properties |

---

## 5. Architecture Decision Records (ADRs)

### ADR-01: Bash 3.2+ Monolithic Orchestrator Instead of GNU Stow or Chezmoi
* **Context**: Target hosts include fresh macOS machines (stock Bash 3.2, no package manager) and locked-down Linux cluster nodes without `sudo`.
* **Decision**: Implement `install.sh` in pure POSIX/Bash 3.2+ with zero external tool prerequisites.
* **Consequences**: Web one-liner installation runs on clean machines before Homebrew exists, while keeping backup (`~/.dotconfig_backups`) and `--dry-run` behavior explicit in Bash.

### ADR-02: Shared SSoT & Hook Payload Normalization for 3 AI Agents
* **Context**: Claude Code, Gemini CLI, and Codex CLI expect different directory layouts and hook JSON keys (`toolCall` vs. `tool_name` / `tool_input`).
* **Decision**: Maintain one canonical rule/agent tree under `agents/shared/` mapped by `install.sh agents`, and unify hook handling in `hook.py` via `extract_tool_info()`.
* **Consequences**: Guardrails and formatting rules stay identical across all three vendors without duplicate prompt maintenance.

### ADR-03: Ephemeral Containerized Formatter (`dotconfig-formatter:latest`)
* **Context**: Installing host formatters for C/C++, Java, Lua, Python, and JS/TS mixes conflicting Node/JDK/LLVM toolchains across machines.
* **Decision**: Package all formatters in `docker/formatter/Dockerfile` (`debian:bookworm-slim`, pinned tool versions & SHA-256 digests, non-root `formatter` user) and run isolated single-directory `docker run --rm --network=none --cap-drop=ALL --security-opt=no-new-privileges --user` calls mounting only `file_dir:/workspace`, falling back to local binaries when Docker is stopped.
* **Consequences**: Reproducible formatting across macOS and Ubuntu without exposing `$HOME` or polluting global host dependencies.

### ADR-04: Adaptive Ubuntu `sudo`/`apt` vs. Rootless `~/goinfre` & Headless-First GUI Gate
* **Context**: Cloud Ubuntu VMs (with `sudo`, `x86_64`/`arm64`, stock `bash`, headless) do not need Linuxbrew overhead, whereas shared cluster hosts block `sudo` and restrict `$HOME` quotas.
* **Decision**: `detect_environment()` verifies real privileges (`id -u`/`sudo -n`/`sudo -v`) and GUI state (`SSH_*`/`WSL`/`DISPLAY`/`WAYLAND_DISPLAY`), dispatching Ubuntu `sudo` hosts to `apt` + GitHub Release CLIs (`neovim`, `lazygit`, `fzf`, `zoxide`, `eza`, `gh`) + `chsh -s zsh`, keeping unprivileged hosts on `~/goinfre`-isolated Rootless Linuxbrew, and gating GUI modules inside trailing `run_gui_phase`.
* **Consequences**: Fast, native package setup on cloud Ubuntu VMs, clean rootless operation on locked-down clusters, and zero unwanted GUI prompts over SSH.
