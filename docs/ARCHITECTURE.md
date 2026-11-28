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
    Inst --> Zsh["Zsh (.zshrc, .p10k.zsh) & Tmux / Alacritty / WezTerm"]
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
        Hook->>Guard: Check DANGEROUS_COMMAND_PATTERNS, is_dangerous_rm(), is_dangerous_chmod()
        Hook->>Guard: Check SENSITIVE_FILE_PATTERN & SECRET_PATTERNS
        alt Policy Violation
            Guard-->>Agent: Exit 1 + JSON decision "deny"
        else Safe Operation
            Guard-->>Agent: Exit 0 + JSON decision "allow"
        end
    else Event == PostToolUse (Write/Edit Tools)
        Hook->>Docker: docker run --rm (mounted home/tmp) <formatter>
        alt Docker Unavailable
            Hook->>Hook: Fallback to local formatter binary
        end
        Hook-->>Agent: Exit 0
    end
```

---

## 3. Bottom-Up Execution Order (`./install.sh all`)

Non-interactive global foundations execute before editors and AI tooling, leaving interactive multi-account Git prompts at the end.

| Step | Function / Module | Scope | Notes |
| :---: | :--- | :--- | :--- |
| **1** | `install_packages`<br>`install_fonts` | Homebrew/Linuxbrew + `Brewfile` + shared Nerd Fonts | macOS Cask/CoreText, Linux zip + `fc-cache` |
| **2** | `link_git_base` | `~/.gitconfig`, `~/.gitignore` symlinks | Establishes Git defaults before later clones |
| **3** | `link_zsh` | Oh My Zsh, `.zshrc`/`.zprofile`/`.p10k.zsh`, P10k, plugins | Sets global `PATH` and shell utilities |
| **4** | `link_tmux` | `~/.tmux.conf`, TPM clone, 9 Tmux plugins | Standalone multiplexer step for SSH/Linux hosts |
| **5** | `link_terminal` | Choose `alacritty` (default) / `wezterm` / `none` | Installs selected cask & cleans unselected repo links |
| **6** | `link_nvim` | `~/.config/nvim` symlink | LazyVim + 9 custom plugins |
| **7** | `link_ide` | VS Code / Antigravity / IntelliJ, 18 extensions, Docker patch | Includes `~/goinfre` relocation |
| **8** | `link_agents` | MCP sync, rules, 13 subagents, skills, `hook.py`, 3 CLIs | `agy`, `claude`, `codex` |
| **9** | `setup_git_accounts` | Workspaces, `ed25519` keys, `includeIf`, `pbcopy` prompts | Single interactive step at the end |

---

## 4. Detailed Symlink Mapping

| Module | Repository Source | macOS Target (`$HOME`) | Ubuntu/Linux Target (`$HOME`) | Mechanism |
| :--- | :--- | :--- | :--- | :--- |
| **Neovim** | `nvim` | `~/.config/nvim` | `~/.config/nvim` | Directory symlink (LazyVim, 9 custom plugins) |
| **Zsh** | `zsh/{.zshrc,.zprofile,.p10k.zsh}` | `~/.zshrc`, `~/.zprofile`, `~/.p10k.zsh` | Same as macOS | File symlinks + OMZ, P10k & plugin bootstrap |
| **Git** | `git/{.gitconfig,.gitignore}` | `~/.gitconfig`, `~/.gitignore`, `~/Projects/<account>/` | Same as macOS | File symlinks + `includeIf` SSH & signing |
| **Tmux** | `tmux/tmux.conf` | `~/.tmux.conf` | Same as macOS | File symlink + auto TPM & 9 Tmux plugins sync |
| **Terminal & Fonts** | `alacritty`, `wezterm/wezterm.lua` | `~/.config/alacritty` or `~/.wezterm.lua`, `~/Library/Fonts` | Same + `~/.config/wezterm/wezterm.lua`, `~/.local/share/fonts` | Exclusive Alacritty (default) / WezTerm link + Step 1 fonts |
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
* **Decision**: Package all formatters in `docker/formatter/Dockerfile` (`debian:bookworm-slim`) and run ephemeral `docker run --rm` calls during `PostToolUse`, falling back to local binaries when Docker is stopped.
* **Consequences**: Reproducible formatting across macOS and Ubuntu without polluting global host dependencies.

### ADR-04: Symlink Relocation (`~/goinfre`) & Rootless Linuxbrew Isolation
* **Context**: Shared cluster hosts enforce tight home-directory disk quotas and block `sudo`.
* **Decision**: Detect `~/goinfre` to symlink-relocate heavy IDE extensions (`link_ide`) plus `~/.linuxbrew` and `~/.cache/Homebrew` on Linux (`install_packages`), while guarding macOS GUI casks inside `if OS.mac?`.
* **Consequences**: Identical CLI and editor workflows across personal macOS laptops and quota-limited Linux cluster hosts.
