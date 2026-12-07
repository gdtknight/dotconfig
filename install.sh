#!/usr/bin/env bash
# ==============================================================================
# dotconfig symlink installer & manager
# ==============================================================================
set -euo pipefail

# ------------------------------------------------------------------------------
# 0. Self-Bootstrapping Guard (for curl/web one-line execution)
# ------------------------------------------------------------------------------
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-}")" 2>/dev/null && pwd || echo "")"
DEFAULT_TARGET_REPO="${DOTCONFIG_DIR:-${HOME}/.dotconfig}"
DOTCONFIG_REMOTE_URL="${DOTCONFIG_REMOTE_URL:-https://github.com/gdtknight/dotconfig.git}"

# Color codes
COLOR_RESET="\033[0m"
COLOR_GREEN="\033[32m"
COLOR_YELLOW="\033[33m"
COLOR_BLUE="\033[34m"
COLOR_RED="\033[31m"

# OS & Architecture Detection
OS="$(uname -s)"
ARCH="$(uname -m)"
IS_MAC=false
IS_LINUX=false
case "$OS" in
  Darwin) IS_MAC=true ;;
  Linux)  IS_LINUX=true ;;
esac

detect_arch_pair() {
  case "$ARCH" in
    x86_64|amd64)   echo "amd64 x86_64" ;;
    aarch64|arm64)  echo "arm64 aarch64" ;;
    *)              echo "${ARCH} ${ARCH}" ;;
  esac
}

log_info()    { echo -e "${COLOR_BLUE}[INFO]${COLOR_RESET} $*"; }
log_ok()      { echo -e "${COLOR_GREEN}[OK]${COLOR_RESET} $*"; }
log_dry()     { echo -e "${COLOR_YELLOW}[DRY-RUN]${COLOR_RESET} $*"; }
log_backup()  { echo -e "${COLOR_YELLOW}[BACKUP]${COLOR_RESET} $*"; }
log_warn()    { echo -e "${COLOR_RED}[WARN]${COLOR_RESET} $*"; }

# TTY-safe input prompt (handles curl | bash pipes)
read_prompt() {
  local prompt="$1"
  local var_name="$2"
  if [ -c /dev/tty ]; then
    read -r -p "$prompt" "${var_name?}" < /dev/tty
  else
    read -r -p "$prompt" "${var_name?}"
  fi
}

can_prompt_tty() {
  [ "${NONINTERACTIVE:-0}" != "1" ] && { [ -t 0 ] || [ -c /dev/tty ]; }
}

user_in_sudo_group() {
  [ ! -d "${HOME}/goinfre" ] && id -nG 2>/dev/null | tr ' ' '\n' | grep -qxE 'sudo|wheel|admin'
}

# If executed directly from web (outside a valid dotconfig git repo)
if [ "${DOTCONFIG_INSTALL_SOURCE_ONLY:-0}" != "1" ] && { [ -z "$REPO_DIR" ] || [ ! -d "${REPO_DIR}/.git" ] || [ ! -f "${REPO_DIR}/git/.gitconfig" ]; }; then
  echo -e "${COLOR_BLUE}================================================================================${COLOR_RESET}"
  echo -e "${COLOR_GREEN}  dotconfig Web Bootstrapper${COLOR_RESET}"
  echo -e "${COLOR_BLUE}================================================================================${COLOR_RESET}"
  log_info "Running via web installer. Preparing local environment..."

  # 1. macOS Command Line Tools (git requirement)
  if [ "$IS_MAC" = true ]; then
    if ! xcode-select -p >/dev/null 2>&1; then
      log_info "Xcode Command Line Tools not found. Requesting installation..."
      xcode-select --install || true
      echo -e "${COLOR_YELLOW}Press enter after the Xcode Command Line Tools installation finishes...${COLOR_RESET}"
      read_prompt "Press [Enter] to continue..." _wait_xcode
    fi

    # 2. Check & Bootstrap Homebrew on macOS
    local_brew=""
    if command -v brew >/dev/null 2>&1; then
      local_brew="brew"
    elif [ -x "/opt/homebrew/bin/brew" ]; then
      local_brew="/opt/homebrew/bin/brew"
      eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -x "/usr/local/bin/brew" ]; then
      local_brew="/usr/local/bin/brew"
      eval "$(/usr/local/bin/brew shellenv)"
    fi

    if [ -z "$local_brew" ]; then
      log_info "Homebrew not detected. Installing Homebrew..."
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
      if [ -x "/opt/homebrew/bin/brew" ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
      elif [ -x "/usr/local/bin/brew" ]; then
        eval "$(/usr/local/bin/brew shellenv)"
      fi
    fi
  fi

  # 3. Ensure git is available (auto-install via apt when root or sudo on Debian/Ubuntu)
  if ! command -v git >/dev/null 2>&1; then
    if [ "$IS_LINUX" = true ] && command -v apt-get >/dev/null 2>&1; then
      if [ "$(id -u)" -eq 0 ]; then
        log_info "Installing git and curl via apt-get..."
        DEBIAN_FRONTEND=noninteractive apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git curl
      elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        log_info "Installing git and curl via sudo apt-get..."
        sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git curl
      elif command -v sudo >/dev/null 2>&1 && user_in_sudo_group && can_prompt_tty && sudo -v; then
        log_info "Installing git and curl via sudo apt-get..."
        sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git curl
      fi
    fi
  fi

  if ! command -v git >/dev/null 2>&1; then
    log_warn "'git' is required to clone dotconfig but was not found in PATH."
    exit 1
  fi

  # 4. Clone or update repository
  if [ -d "${DEFAULT_TARGET_REPO}/.git" ]; then
    log_info "Existing dotconfig repository found at ${DEFAULT_TARGET_REPO}. Pulling latest..."
    git -C "$DEFAULT_TARGET_REPO" pull --ff-only || true
  else
    log_info "Cloning dotconfig repository into ${DEFAULT_TARGET_REPO}..."
    mkdir -p "$(dirname "$DEFAULT_TARGET_REPO")"
    git clone "$DOTCONFIG_REMOTE_URL" "$DEFAULT_TARGET_REPO"
    log_ok "Successfully cloned dotconfig into ${DEFAULT_TARGET_REPO}"
  fi

  # 5. Hand over execution to local installer
  log_info "Handoff to local installer: ${DEFAULT_TARGET_REPO}/install.sh $*"
  echo ""
  exec /bin/bash "${DEFAULT_TARGET_REPO}/install.sh" "$@"
fi

BACKUP_BASE="${HOME}/.dotconfig_backups"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
BACKUP_DIR="${BACKUP_BASE}/backup_${TIMESTAMP}"

DRY_RUN=false
FORCE=false
TERMINAL_CHOICE="${DOTCONFIG_TERMINAL:-}"
SELECTED_TERMINAL=""
PRIVILEGE_OVERRIDE="${DOTCONFIG_PRIVILEGE:-}"
UI_OVERRIDE="${DOTCONFIG_UI:-}"
SKIP_AGENTS_CLI=false
[ "${DOTCONFIG_SKIP_AGENTS_CLI:-0}" = "1" ] && SKIP_AGENTS_CLI=true

HAS_SUDO=false
SUDO_CMD=""
USE_APT=false
HAS_GUI=false
IS_WSL=false
IS_DEBIAN_LIKE=false
SHELL_CHANGED=false

usage() {
  cat << EOF
Usage: $(basename "$0") [OPTIONS] [MODULE...]

Web One-Line Quickstart:
  /bin/bash -c "\$(curl -fsSL https://raw.githubusercontent.com/gdtknight/dotconfig/main/install.sh)"
  /bin/bash -c "\$(curl -fsSL https://raw.githubusercontent.com/gdtknight/dotconfig/main/install.sh)" -- nvim git
  /bin/bash -c "\$(curl -fsSL https://raw.githubusercontent.com/gdtknight/dotconfig/main/install.sh)" -- --dry-run

Modules:
  packages, brew  Install/sync packages (macOS Homebrew, Ubuntu apt+CLI with sudo, or rootless Linuxbrew)
  fonts           Install & register Nerd Fonts (D2Coding, ComicShannsMono) for macOS & Linux
  git             Link Git global configuration & multi-account workspaces (~/Projects)
  zsh             Link Zsh, Oh My Zsh, Powerlevel10k & set zsh as default login shell when permitted
  tmux            Link ~/.tmux.conf, install TPM & sync Tmux plugins
  terminal        Select & configure terminal emulator (Alacritty [default], WezTerm, none) with auto-cleanup
  nvim            Link Neovim configuration (~/.config/nvim)
  ide             Link IDE configurations (Antigravity IDE, IntelliJ) & sync extensions
  agents          Link Agent configurations (Claude, Gemini, Codex)
  formatter, docker Build the dotconfig-formatter Docker image (Prettier, Ruff, Clang-format, StyLua, Google-Java-Format)
  all             Run CLI setup (packages -> git base -> zsh -> tmux -> nvim -> agents -> git accounts), then GUI modules (fonts -> terminal -> ide) if GUI is detected

Options:
  -n, --dry-run       Preview actions without creating symlinks or modifying files
  -f, --force         Force overwrite / relink or re-prompt terminal selection
  --terminal <name>   Pre-select terminal emulator: alacritty (default), wezterm, or none
  --use-apt           Force Ubuntu sudo/apt package path on Linux (falls back to rootless if unavailable)
  --rootless          Force rootless Linuxbrew path on Linux even if sudo is available
  --gui               Force GUI phase (fonts, terminal, ide) on Linux
  --headless          Skip GUI phase during 'all' even if display variables are present
  --skip-agents-cli   Skip installing agy, claude, and codex CLIs during 'agents'
  --dump-extensions   Dump currently installed Antigravity IDE extensions to extensions.txt
  -h, --help          Display this help message and exit

Environment Variables:
  DOTCONFIG_DIR             Target repository directory (Default: ~/.dotconfig)
  DOTCONFIG_TERMINAL        Pre-select terminal emulator (alacritty, wezterm, none)
  DOTCONFIG_PRIVILEGE       Override Linux privilege mode (apt | rootless)
  DOTCONFIG_UI              Override UI detection (gui | headless)
  DOTCONFIG_SKIP_AGENTS_CLI Set to 1 to skip installing agy, claude, and codex CLIs
  NONINTERACTIVE            Set to 1 to bypass interactive prompts in automated/CI setups

Examples:
  $(basename "$0") --dry-run
  $(basename "$0") tmux
  $(basename "$0") --headless all
  $(basename "$0") --terminal alacritty terminal
  $(basename "$0") all
EOF
}

modules_need_sudo() {
  [ ${#MODULES[@]} -gt 0 ] || return 1
  local m
  for m in "${MODULES[@]}"; do
    case "$m" in
      all|packages|brew|zsh) return 0 ;;
    esac
  done
  return 1
}

validate_override_flags() {
  if [ -n "$PRIVILEGE_OVERRIDE" ]; then
    case "$PRIVILEGE_OVERRIDE" in
      apt|rootless) ;;
      *)
        log_warn "Invalid DOTCONFIG_PRIVILEGE '${PRIVILEGE_OVERRIDE}' (expected: apt | rootless)"
        exit 1
        ;;
    esac
  fi

  if [ -n "$UI_OVERRIDE" ]; then
    case "$UI_OVERRIDE" in
      gui|headless) ;;
      *)
        log_warn "Invalid DOTCONFIG_UI '${UI_OVERRIDE}' (expected: gui | headless)"
        exit 1
        ;;
    esac
  fi
}

detect_linux_privileges() {
  [ "$IS_LINUX" = true ] || return 0

  local need_sudo=false
  if modules_need_sudo; then
    need_sudo=true
  fi

  if [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/version 2>/dev/null; then
    IS_WSL=true
  fi
  if command -v apt-get >/dev/null 2>&1; then
    IS_DEBIAN_LIKE=true
  fi

  if [ "$PRIVILEGE_OVERRIDE" = "rootless" ]; then
    HAS_SUDO=false
    SUDO_CMD=""
  elif [ "$(id -u)" -eq 0 ]; then
    HAS_SUDO=true
    SUDO_CMD=""
  elif command -v sudo >/dev/null 2>&1; then
    if sudo -n true 2>/dev/null; then
      HAS_SUDO=true
      SUDO_CMD="sudo"
    elif [ "$PRIVILEGE_OVERRIDE" = "apt" ]; then
      if [ "$DRY_RUN" = true ] || [ "$need_sudo" = false ] || { can_prompt_tty && sudo -v; }; then
        HAS_SUDO=true
        SUDO_CMD="sudo"
      else
        log_warn "--use-apt requested, but sudo privileges are unavailable; falling back to rootless mode."
        HAS_SUDO=false
        SUDO_CMD=""
      fi
    elif user_in_sudo_group; then
      if [ "$DRY_RUN" = true ] || { [ "$need_sudo" = true ] && can_prompt_tty && sudo -v; }; then
        HAS_SUDO=true
        SUDO_CMD="sudo"
      fi
    fi
  fi

  if [ "$HAS_SUDO" = true ] && [ "$IS_DEBIAN_LIKE" = true ]; then
    USE_APT=true
  elif [ "$PRIVILEGE_OVERRIDE" = "apt" ] && [ "$IS_DEBIAN_LIKE" = false ]; then
    log_warn "--use-apt requested, but apt-get was not found; falling back to Linuxbrew."
  fi
}

detect_ui_mode() {
  if [ "$UI_OVERRIDE" = "gui" ]; then
    HAS_GUI=true
  elif [ "$UI_OVERRIDE" = "headless" ]; then
    HAS_GUI=false
  elif [ "$IS_MAC" = true ]; then
    HAS_GUI=true
  else
    HAS_GUI=false
    if [ "$IS_WSL" = false ] && [ -z "${SSH_CONNECTION:-}" ] && [ -z "${SSH_TTY:-}" ]; then
      if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ] || [ -n "${XDG_CURRENT_DESKTOP:-}" ]; then
        HAS_GUI=true
      fi
    fi
  fi
}

log_environment_profile() {
  local os_label="$OS"
  if [ "$IS_LINUX" = true ] && [ -r /etc/os-release ]; then
    local distro_id=""
    distro_id="$(grep -E '^ID=' /etc/os-release 2>/dev/null | head -n 1 | cut -d'=' -f2- | tr -d '"' | tr -d "'" || true)"
    [ -n "$distro_id" ] && os_label="${OS} (${distro_id})"
  fi

  local mode_label="homebrew"
  if [ "$IS_LINUX" = true ]; then
    if [ "$USE_APT" = true ]; then
      mode_label="sudo/apt"
    elif [ "$HAS_SUDO" = true ]; then
      mode_label="sudo/linuxbrew"
    else
      mode_label="rootless/linuxbrew"
    fi
  fi

  local ui_label="headless"
  [ "$HAS_GUI" = true ] && ui_label="gui"

  log_info "Profile: OS=${os_label} | Arch=${ARCH} | Mode=${mode_label} | UI=${ui_label}"
}

detect_environment() {
  validate_override_flags
  detect_linux_privileges
  detect_ui_mode
  log_environment_profile
}

# ------------------------------------------------------------------------------
# Core linking function
# ------------------------------------------------------------------------------
link_target() {
  local src="$1"
  local dst="$2"

  if [ ! -e "$src" ]; then
    log_warn "Source does not exist: $src"
    return 1
  fi

  local dst_dir
  dst_dir="$(dirname "$dst")"

  # Case 1: Destination is already a symbolic link
  if [ -L "$dst" ]; then
    local current_target
    current_target="$(readlink "$dst")"
    if [ "$current_target" = "$src" ]; then
      if [ "$FORCE" = true ]; then
        if [ "$DRY_RUN" = true ]; then
          log_dry "Force relink: $dst -> $src"
          return 0
        fi
        ln -sfn "$src" "$dst"
        log_ok "Force relinked: $dst -> $src"
        return 0
      fi
      log_ok "Already linked: $dst -> $src"
      return 0
    else
      if [ "$DRY_RUN" = true ]; then
        log_dry "Relink $dst -> $src (currently points to: $current_target)"
        return 0
      fi
      rm -f "$dst"
      ln -sfn "$src" "$dst"
      log_ok "Updated symlink: $dst -> $src"
      return 0
    fi
  fi

  # Case 2: Destination exists as a regular file or directory
  if [ -e "$dst" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Backup existing $dst to ${BACKUP_DIR} and link to $src"
      return 0
    fi

    # Create backup directory maintaining relative path structure under HOME
    local rel_to_home
    rel_to_home="${dst#$HOME/}"
    local backup_target="${BACKUP_DIR}/${rel_to_home}"
    mkdir -p "$(dirname "$backup_target")"
    mv "$dst" "$backup_target"
    log_backup "Backed up: $dst -> $backup_target"

    mkdir -p "$dst_dir"
    ln -sfn "$src" "$dst"
    log_ok "Linked: $dst -> $src"
    return 0
  fi

  # Case 3: Destination does not exist
  if [ "$DRY_RUN" = true ]; then
    log_dry "Create symlink: $dst -> $src"
    return 0
  fi

  mkdir -p "$dst_dir"
  ln -sfn "$src" "$dst"
  log_ok "Created link: $dst -> $src"
}

unlink_repo_target() {
  local expected_src="$1"
  local dst="$2"

  if [ -L "$dst" ] && [ "$(readlink "$dst" 2>/dev/null || true)" = "$expected_src" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Remove unselected terminal symlink: $dst"
    else
      rm -f "$dst"
      log_ok "Removed unselected terminal symlink: $dst"
    fi
  fi
}

# ------------------------------------------------------------------------------
# Module linkers
# ------------------------------------------------------------------------------
link_nvim() {
  log_info "Configuring Neovim..."
  link_target "${REPO_DIR}/nvim" "${HOME}/.config/nvim"
}

sync_shared_mcp() {
  local mcp_sync="${REPO_DIR}/agents/shared/sync_mcp.py"
  local mcp_src="${REPO_DIR}/agents/shared/mcp.json"
  if [ ! -f "$mcp_sync" ] || [ ! -f "$mcp_src" ]; then
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    log_warn "python3 not found; skipping cross-vendor MCP synchronization."
    return 0
  fi

  log_info "Synchronizing shared MCP servers (Claude, Gemini/AGY, Codex)..."
  if [ "$DRY_RUN" = true ]; then
    python3 "$mcp_sync" --dry-run
  else
    python3 "$mcp_sync"
  fi
}

link_agents() {
  log_info "Configuring Agents (Claude, Gemini, Codex)..."

  sync_shared_mcp

  # Claude (~/.claude)
  if [ "$DRY_RUN" = false ]; then
    mkdir -p "${HOME}/.claude" "${HOME}/.claude/skills"
  fi
  link_target "${REPO_DIR}/agents/shared/INSTRUCTIONS.md" "${HOME}/.claude/CLAUDE.md"
  link_target "${REPO_DIR}/agents/claude/settings.json" "${HOME}/.claude/settings.json"
  link_target "${REPO_DIR}/agents/shared/rules" "${HOME}/.claude/rules"
  link_target "${REPO_DIR}/agents/shared/agents" "${HOME}/.claude/agents"
  link_target "${REPO_DIR}/agents/shared/hooks" "${HOME}/.claude/hooks"

  # Gemini (~/.gemini)
  if [ "$DRY_RUN" = false ]; then
    mkdir -p "${HOME}/.gemini/config/skills"
  fi
  link_target "${REPO_DIR}/agents/shared/INSTRUCTIONS.md" "${HOME}/.gemini/GEMINI.md"
  link_target "${REPO_DIR}/agents/shared/rules" "${HOME}/.gemini/config/rules"
  link_target "${REPO_DIR}/agents/shared/agents" "${HOME}/.gemini/agents"
  link_target "${REPO_DIR}/agents/gemini/settings.json" "${HOME}/.gemini/settings.json"
  link_target "${REPO_DIR}/agents/gemini/config.json" "${HOME}/.gemini/config/config.json"
  link_target "${REPO_DIR}/agents/gemini/hooks.json" "${HOME}/.gemini/config/hooks.json"
  link_target "${REPO_DIR}/agents/shared/hooks" "${HOME}/.gemini/config/hooks"
  link_target "${REPO_DIR}/agents/gemini/mcp_config.json" "${HOME}/.gemini/config/mcp_config.json"

  # Codex (~/.codex)
  if [ "$DRY_RUN" = false ]; then
    mkdir -p "${HOME}/.codex/skills"
  fi
  link_target "${REPO_DIR}/agents/shared/INSTRUCTIONS.md" "${HOME}/.codex/AGENTS.md"
  link_target "${REPO_DIR}/agents/codex/config.toml" "${HOME}/.codex/config.toml"
  link_target "${REPO_DIR}/agents/shared/rules" "${HOME}/.codex/rules"
  link_target "${REPO_DIR}/agents/codex/agents" "${HOME}/.codex/agents"
  link_target "${REPO_DIR}/agents/shared/hooks" "${HOME}/.codex/hooks"

  # Clean up stale/dangling skill symlinks in Claude, Gemini, and Codex
  local skill_entry
  for skill_entry in "${HOME}/.claude/skills"/* "${HOME}/.gemini/config/skills"/* "${HOME}/.codex/skills"/*; do
    if [ -L "$skill_entry" ] && [ ! -e "$skill_entry" ]; then
      if [ "$DRY_RUN" = true ]; then
        log_dry "Remove broken skill dir symlink: $skill_entry"
      else
        rm -f "$skill_entry"
        log_ok "Removed stale skill dir symlink: $skill_entry"
      fi
    fi
  done

  local skill_file
  for skill_file in "${HOME}/.gemini/config/skills"/*/SKILL.md "${HOME}/.codex/skills"/*/SKILL.md; do
    if [ -L "$skill_file" ] && [ ! -e "$skill_file" ]; then
      if [ "$DRY_RUN" = true ]; then
        log_dry "Remove broken skill symlink: $skill_file"
      else
        rm -f "$skill_file"
        rmdir "$(dirname "$skill_file")" 2>/dev/null || true
        log_ok "Removed stale skill symlink: $skill_file"
      fi
    fi
  done

  # Link shared agent markdowns as Skills for Gemini and Codex
  local agent_md
  local agent_name
  for agent_md in "${REPO_DIR}/agents/shared/agents"/*.md; do
    if [ -f "$agent_md" ]; then
      agent_name="$(basename "$agent_md" .md)"
      link_target "$agent_md" "${HOME}/.gemini/config/skills/${agent_name}/SKILL.md"
      link_target "$agent_md" "${HOME}/.codex/skills/${agent_name}/SKILL.md"
    fi
  done

  # Link shared multi-file skills across Claude, Gemini, and Codex
  local skill_dir
  local skill_name
  if [ -d "${REPO_DIR}/agents/shared/skills" ]; then
    for skill_dir in "${REPO_DIR}/agents/shared/skills"/*; do
      if [ -d "$skill_dir" ]; then
        skill_name="$(basename "$skill_dir")"
        link_target "$skill_dir" "${HOME}/.claude/skills/${skill_name}"
        link_target "$skill_dir" "${HOME}/.gemini/config/skills/${skill_name}"
        link_target "$skill_dir" "${HOME}/.codex/skills/${skill_name}"
      fi
    done
  fi

  if [ "$SKIP_AGENTS_CLI" = true ]; then
    log_info "Skipping Agent CLI downloads (--skip-agents-cli)."
    return 0
  fi

  # Ensure Agent CLIs (Antigravity, Claude, Codex) are installed
  # 1) Antigravity CLI (agy)
  if command -v agy >/dev/null 2>&1 || [ -x "${HOME}/.local/bin/agy" ]; then
    log_ok "Antigravity CLI (agy) is installed"
  else
    if [ "$DRY_RUN" = true ]; then
      log_dry "Install Antigravity CLI via: curl -fsSL https://antigravity.google/cli/install.sh | bash"
    else
      log_info "Installing Antigravity CLI (agy)..."
      if curl -fsSL https://antigravity.google/cli/install.sh | bash; then
        log_ok "Installed Antigravity CLI (agy)"
      else
        log_warn "Failed to install Antigravity CLI (agy); continuing."
      fi
    fi
  fi

  # 2) Claude CLI (claude)
  if command -v claude >/dev/null 2>&1 || [ -x "${HOME}/.local/bin/claude" ]; then
    log_ok "Claude CLI (claude) is installed"
  else
    if [ "$DRY_RUN" = true ]; then
      log_dry "Install Claude CLI via: curl -fsSL https://claude.ai/install.sh | bash"
    else
      log_info "Installing Claude CLI (claude)..."
      if curl -fsSL https://claude.ai/install.sh | bash; then
        log_ok "Installed Claude CLI (claude)"
      else
        log_warn "Failed to install Claude CLI (claude); continuing."
      fi
    fi
  fi

  # 3) Codex CLI (codex)
  if command -v codex >/dev/null 2>&1 || [ -x "${HOME}/.local/bin/codex" ]; then
    log_ok "Codex CLI (codex) is installed"
  else
    if [ "$DRY_RUN" = true ]; then
      log_dry "Install Codex CLI via: curl -fsSL https://chatgpt.com/codex/install.sh | sh"
    else
      log_info "Installing Codex CLI (codex)..."
      if curl -fsSL https://chatgpt.com/codex/install.sh | sh; then
        log_ok "Installed Codex CLI (codex)"
      else
        log_warn "Failed to install Codex CLI (codex); continuing."
      fi
    fi
  fi
}

find_ide_cli() {
  if [ "$IS_LINUX" = true ]; then
    # On Linux (Ubuntu), prioritize default system-installed VS Code ('code')
    if command -v code >/dev/null 2>&1; then
      echo "code"
      return 0
    fi
  fi

  # Prioritize Antigravity IDE (primary on macOS)
  if command -v antigravity-ide >/dev/null 2>&1; then
    echo "antigravity-ide"
  elif [ -x "${HOME}/.antigravity-ide/antigravity-ide/bin/antigravity-ide" ]; then
    echo "${HOME}/.antigravity-ide/antigravity-ide/bin/antigravity-ide"
  elif [ -x "/Applications/Antigravity IDE.app/Contents/Resources/app/bin/antigravity-ide" ]; then
    echo "/Applications/Antigravity IDE.app/Contents/Resources/app/bin/antigravity-ide"
  elif [ -x "${HOME}/.local/bin/antigravity-ide" ]; then
    echo "${HOME}/.local/bin/antigravity-ide"
  elif command -v code >/dev/null 2>&1; then
    # Fallback to standard VS Code
    echo "code"
  elif [ -x "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" ]; then
    echo "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
  fi
}

find_antigravity_cli() {
  find_ide_cli
}

setup_goinfre_symlink() {
  local target_home="$1"
  local rel_path="$2"

  local goinfre_dir="${target_home}/goinfre/${rel_path}"
  local home_dest="${target_home}/${rel_path}"

  if [ ! -d "${target_home}/goinfre" ]; then
    return 0
  fi

  if [ -L "$home_dest" ] && [ "$(readlink "$home_dest")" = "$goinfre_dir" ]; then
    log_ok "Goinfre link active: ${home_dest} -> ${goinfre_dir}"
    return 0
  fi

  if [ "$DRY_RUN" = true ]; then
    log_dry "Relocate ${home_dest} to ${goinfre_dir} (NFS Quota Protection)"
    return 0
  fi

  mkdir -p "$(dirname "$goinfre_dir")"
  mkdir -p "$(dirname "$home_dest")"

  if [ -d "$home_dest" ] && [ ! -L "$home_dest" ]; then
    log_info "Moving existing ${home_dest} to ${goinfre_dir}..."
    rmdir "$goinfre_dir" 2>/dev/null || true
    if [ ! -e "$goinfre_dir" ]; then
      mv "$home_dest" "$goinfre_dir"
    else
      # Preserve dotfiles (.git) and internal symlinks without losing existing goinfre files
      tar -C "$home_dest" -cf - . | tar -C "$goinfre_dir" -xf -
      rm -rf "$home_dest"
    fi
  elif [ -e "$home_dest" ] && [ ! -L "$home_dest" ]; then
    local rel_to_home="${home_dest#$HOME/}"
    local backup_target="${BACKUP_DIR}/${rel_to_home}"
    mkdir -p "$(dirname "$backup_target")"
    mv "$home_dest" "$backup_target"
    log_backup "Backed up regular file before goinfre link: ${home_dest} -> ${backup_target}"
    mkdir -p "$goinfre_dir"
  elif [ -L "$home_dest" ]; then
    rm -f "$home_dest"
    mkdir -p "$goinfre_dir"
  else
    mkdir -p "$goinfre_dir"
  fi

  ln -sfn "$goinfre_dir" "$home_dest"
  log_ok "Linked to goinfre: ${home_dest} -> ${goinfre_dir}"
}

install_antigravity_extensions() {
  local ext_file="${REPO_DIR}/ide/antigravity-ide/extensions.txt"
  if [ ! -f "$ext_file" ]; then
    return 0
  fi

  local ide_bin
  ide_bin="$(find_ide_cli)"
  if [ -z "$ide_bin" ]; then
    log_warn "IDE CLI (code/antigravity-ide) not found; skipping extensions sync."
    return 0
  fi

  log_info "Syncing extensions for ${ide_bin} from ${ext_file}..."

  local installed_raw
  installed_raw="$("$ide_bin" --list-extensions 2>/dev/null | grep -v "^\\[" | tr '[:upper:]' '[:lower:]' || true)"

  local ext
  local ext_clean
  local ext_lower
  local missing_count=0

  while IFS= read -r ext || [ -n "$ext" ]; do
    # Strip comments and whitespace
    ext_clean="$(echo "$ext" | sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    [ -z "$ext_clean" ] && continue

    ext_lower="$(echo "$ext_clean" | tr '[:upper:]' '[:lower:]')"
    if echo "$installed_raw" | grep -qx "$ext_lower"; then
      continue
    fi

    missing_count=$((missing_count + 1))
    if [ "$DRY_RUN" = true ]; then
      log_dry "Install ${ide_bin} extension: $ext_clean"
    else
      log_info "Installing ${ide_bin} extension: $ext_clean..."
      if "$ide_bin" --install-extension "$ext_clean" --force >/dev/null 2>&1; then
        log_ok "Installed extension: $ext_clean"
      else
        log_warn "Failed to install extension: $ext_clean"
      fi
    fi
  done < "$ext_file"

  if [ "$missing_count" -eq 0 ]; then
    log_ok "All extensions for ${ide_bin} are up-to-date."
  fi
}

patch_antigravity_dev_containers() {
  local cli_target="/Applications/Antigravity IDE.app/Contents/Resources/app/extensions/antigravity-dev-containers/dist/@devcontainers/cli/dist/spec-node/devContainersSpecCLI.js"
  if [ -f "$cli_target" ]; then
    if grep -q '"start"===(i.status||i.Status)' "$cli_target" 2>/dev/null; then
      if [ "$DRY_RUN" = true ]; then
        log_dry "Patch Antigravity Dev Containers CLI for Docker v29+ Action compatibility"
      elif [ -w "$cli_target" ]; then
        log_info "Patching Antigravity Dev Containers CLI for Docker v29+ Action compatibility..."
        if sed -i.bak 's/"start"===(i.status||i.Status)/"start"===(i.status||i.Status||i.Action)/g' "$cli_target"; then
          rm -f "${cli_target}.bak"
          log_ok "Successfully patched Antigravity Dev Containers CLI."
        else
          rm -f "${cli_target}.bak"
          log_warn "Failed to patch Antigravity Dev Containers CLI; continuing."
        fi
      else
        log_warn "No write permission for Antigravity Dev Containers CLI (${cli_target}); skipping patch."
      fi
    else
      log_ok "Antigravity Dev Containers CLI already patched for Docker v29+."
    fi
  fi
}

dump_antigravity_extensions() {
  local ext_file="${REPO_DIR}/ide/antigravity-ide/extensions.txt"
  local ide_bin
  ide_bin="$(find_ide_cli)"
  if [ -z "$ide_bin" ]; then
    log_warn "IDE CLI (code/antigravity-ide) not found. Cannot export extensions."
    return 1
  fi

  log_info "Exporting installed extensions from ${ide_bin} to ${ext_file}..."
  local exts
  exts="$("$ide_bin" --list-extensions 2>/dev/null | grep -v "^\\[" | sort)"
  if [ -z "$exts" ]; then
    log_warn "No extensions found to export."
    return 0
  fi

  if [ "$DRY_RUN" = true ]; then
    log_dry "Would write $(echo "$exts" | wc -l | tr -d ' ') extensions to ${ext_file}"
    return 0
  fi

  mkdir -p "$(dirname "$ext_file")"
  echo "$exts" > "$ext_file"
  log_ok "Exported $(wc -l < "$ext_file" | tr -d ' ') extensions to ${ext_file}"
}

link_ide() {
  log_info "Configuring IDEs (VS Code / Antigravity IDE, IntelliJ)..."

  if [ "$IS_WSL" = true ] && [ "$UI_OVERRIDE" != "gui" ]; then
    log_info "WSL detected: Windows-side IDE integration is normally skipped unless --gui is passed."
  fi

  # 1. 42 Goinfre Quota Protection: Relocate extension storage to goinfre if available
  if [ -d "${HOME}/goinfre" ]; then
    log_info "Detected ~/goinfre. Configuring quota-safe extension storage..."
    setup_goinfre_symlink "${HOME}" ".vscode/extensions"
    setup_goinfre_symlink "${HOME}" ".antigravity-ide/extensions"
  fi

  # 2. Setup user settings and keybindings per platform
  local target_user_dirs=()

  if [ "$IS_MAC" = true ]; then
    target_user_dirs+=("${HOME}/Library/Application Support/Antigravity IDE/User")
    if [ -d "${HOME}/Library/Application Support/Code/User" ] || command -v code >/dev/null 2>&1; then
      target_user_dirs+=("${HOME}/Library/Application Support/Code/User")
    fi
  else
    # Linux (Ubuntu): Prioritize system VS Code ('Code')
    target_user_dirs+=("${HOME}/.config/Code/User")
    if [ -d "${HOME}/.config/Antigravity IDE/User" ] || command -v antigravity-ide >/dev/null 2>&1; then
      target_user_dirs+=("${HOME}/.config/Antigravity IDE/User")
    fi
  fi

  local user_dir
  for user_dir in "${target_user_dirs[@]}"; do
    if [ "$DRY_RUN" = false ]; then
      mkdir -p "$user_dir"
    fi
    link_target "${REPO_DIR}/ide/antigravity-ide/settings.json" "${user_dir}/settings.json"
    link_target "${REPO_DIR}/ide/antigravity-ide/keybindings.json" "${user_dir}/keybindings.json"
  done

  # 3. Synchronize extensions
  install_antigravity_extensions

  # 4. Patch Antigravity Dev Containers for Docker v29+ compatibility (Issue #1102: Action vs status)
  patch_antigravity_dev_containers

  # 5. IntelliJ configurations (if present)
  local jetbrains_base
  if [ "$IS_MAC" = true ]; then
    jetbrains_base="${HOME}/Library/Application Support/JetBrains"
  else
    jetbrains_base="${HOME}/.config/JetBrains"
  fi

  if [ -d "$jetbrains_base" ]; then
    # Find all IntelliJ IDEA installations
    local idea_dir
    for idea_dir in "${jetbrains_base}"/IntelliJIdea*; do
      if [ -d "$idea_dir" ]; then
        log_info "Found IntelliJ installation: $(basename "$idea_dir")"
        if [ "$DRY_RUN" = false ]; then
          mkdir -p "${idea_dir}/keymaps"
        fi
        link_target "${REPO_DIR}/ide/intellij/keymaps/macOS.xml" "${idea_dir}/keymaps/macOS.xml"
        link_target "${REPO_DIR}/ide/intellij/idea.vmoptions" "${idea_dir}/idea.vmoptions"
        link_target "${REPO_DIR}/ide/intellij/idea.properties" "${idea_dir}/idea.properties"
      fi
    done
  fi
}

detect_clipboard_tool() {
  if command -v pbcopy >/dev/null 2>&1; then
    echo "pbcopy"
  elif [ -n "${WAYLAND_DISPLAY:-}" ] && command -v wl-copy >/dev/null 2>&1; then
    echo "wl-copy"
  elif [ -n "${DISPLAY:-}" ] && command -v xclip >/dev/null 2>&1; then
    echo "xclip"
  elif [ -n "${DISPLAY:-}" ] && command -v xsel >/dev/null 2>&1; then
    echo "xsel"
  else
    return 1
  fi
}

has_clipboard_tool() {
  detect_clipboard_tool >/dev/null 2>&1
}

guide_github_ssh_key() {
  local user="$1"
  local email="$2"
  local pub_key="${HOME}/.ssh/id_ed25519_${user}.pub"

  if [ ! -f "$pub_key" ]; then
    return 0
  fi

  local clip_tool=""
  local detected_tool=""
  detected_tool="$(detect_clipboard_tool 2>/dev/null || true)"
  case "$detected_tool" in
    pbcopy)  pbcopy < "$pub_key" 2>/dev/null && clip_tool="pbcopy" || true ;;
    wl-copy) wl-copy < "$pub_key" 2>/dev/null && clip_tool="wl-copy" || true ;;
    xclip)   xclip -selection clipboard < "$pub_key" 2>/dev/null && clip_tool="xclip" || true ;;
    xsel)    xsel --clipboard --input < "$pub_key" 2>/dev/null && clip_tool="xsel" || true ;;
  esac

  local paste_hint="Cmd + V (붙여넣기)"
  if [ "$IS_LINUX" = true ]; then
    paste_hint="Ctrl + V (붙여넣기)"
  fi

  echo ""
  echo -e "${COLOR_GREEN}================================================================================${COLOR_RESET}"
  if [ -n "$clip_tool" ]; then
    echo -e "${COLOR_GREEN}[GitHub SSH Key 등록 안내] ${COLOR_RESET}${COLOR_YELLOW}${user} (${email})${COLOR_RESET} 공개키가 클립보드에 복사되었습니다! (${clip_tool})"
  else
    echo -e "${COLOR_GREEN}[GitHub SSH Key 등록 안내] ${COLOR_RESET}${COLOR_YELLOW}${user} (${email})${COLOR_RESET}"
    echo -e "공개키 내용: $(cat "$pub_key")"
  fi
  echo -e "👉 GitHub 등록 링크: ${COLOR_BLUE}https://github.com/settings/ssh/new${COLOR_RESET}"
  local host_label
  host_label="$(hostname -s 2>/dev/null || echo "$OS")"
  echo -e "   - Title: ${host_label} (${user})"
  echo -e "   - Key type: Authentication Key (또는 Signing Key)"
  if [ -n "$clip_tool" ]; then
    echo -e "   - Key: ${paste_hint}"
  else
    echo -e "   - Key: 위 공개키 내용을 복사해 붙여넣기"
  fi
  echo -e "${COLOR_GREEN}================================================================================${COLOR_RESET}"
}

is_valid_git_username() {
  local val="$1"
  [ -n "$val" ] || return 1
  case "$val" in
    *..*|*[!A-Za-z0-9._-]*|[!A-Za-z0-9]*) return 1 ;;
  esac
  return 0
}

format_sh_single_quoted() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

has_control_chars() {
  local val="$1"
  local stripped=""
  stripped="$(printf '%sX' "$val" | tr -d '\000-\037\177')"
  [ "$stripped" != "${val}X" ]
}

parse_sh_env_value() {
  local raw="$1"
  raw="${raw#"${raw%%[![:space:]]*}"}"
  raw="${raw%"${raw##*[![:space:]]}"}"

  local sq="'"
  local bslash='\'
  local esc_sq="${sq}${bslash}${sq}${sq}"

  case "$raw" in
    "'"*"'")
      raw="${raw#\'}"
      raw="${raw%\'}"
      local out=""
      local head=""
      local prev=""
      while [ -n "$raw" ] && [ "$raw" != "$prev" ]; do
        prev="$raw"
        case "$raw" in
          *"$esc_sq"*)
            head=${raw%%"$esc_sq"*}
            out="${out}${head}${sq}"
            raw=${raw#*"$esc_sq"}
            ;;
          *)
            out="${out}${raw}"
            break
            ;;
        esac
      done
      printf '%s' "$out"
      ;;
    '"'*'"')
      raw="${raw#\"}"
      raw="${raw%\"}"
      printf '%s' "$raw"
      ;;
    *)
      printf '%s' "$raw"
      ;;
  esac
}

load_git_accounts_env() {
  local env_file="$1"
  local line=""
  local key=""
  local raw_val=""
  local parsed_val=""

  ACCOUNT1_USER=""
  ACCOUNT1_NAME=""
  ACCOUNT1_EMAIL=""
  ACCOUNT2_USER=""
  ACCOUNT2_NAME=""
  ACCOUNT2_EMAIL=""

  while IFS= read -r line || [ -n "$line" ]; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [ -z "$line" ] && continue
    case "$line" in
      \#*) continue ;;
      *=*) ;;
      *) continue ;;
    esac

    key="${line%%=*}"
    key="${key%"${key##*[![:space:]]}"}"
    raw_val="${line#*=}"
    parsed_val="$(parse_sh_env_value "$raw_val")"

    case "$key" in
      ACCOUNT1_USER)  ACCOUNT1_USER="$parsed_val" ;;
      ACCOUNT1_NAME)  ACCOUNT1_NAME="$parsed_val" ;;
      ACCOUNT1_EMAIL) ACCOUNT1_EMAIL="$parsed_val" ;;
      ACCOUNT2_USER)  ACCOUNT2_USER="$parsed_val" ;;
      ACCOUNT2_NAME)  ACCOUNT2_NAME="$parsed_val" ;;
      ACCOUNT2_EMAIL) ACCOUNT2_EMAIL="$parsed_val" ;;
    esac
  done < "$env_file"
}

prompt_git_accounts() {
  echo ""
  echo -e "${COLOR_BLUE}============================================================${COLOR_RESET}"
  echo -e "${COLOR_BLUE}[Git 계정 설정]${COLOR_RESET} 계정 정보를 입력하세요 (계정 1 비움: 건너뛰기 / 계정 2 비움: 단일 계정)."
  echo -e "${COLOR_BLUE}============================================================${COLOR_RESET}"
  read_prompt "계정 1 GitHub Username (예: personal, Enter로 건너뛰기): " ACCOUNT1_USER
  if [ -n "${ACCOUNT1_USER:-}" ]; then
    read_prompt "계정 1 Git 작성자 이름 (예: Hong Gildong): " ACCOUNT1_NAME
    read_prompt "계정 1 이메일 (예: user@example.com): " ACCOUNT1_EMAIL
    echo ""
    read_prompt "계정 2 GitHub Username (선택, 단일 계정 시 Enter): " ACCOUNT2_USER
    if [ -n "${ACCOUNT2_USER:-}" ]; then
      read_prompt "계정 2 Git 작성자 이름 (예: Gildong Hong): " ACCOUNT2_NAME
      read_prompt "계정 2 이메일 (예: work@company.com): " ACCOUNT2_EMAIL
    else
      ACCOUNT2_NAME=""
      ACCOUNT2_EMAIL=""
    fi
  fi
  echo -e "${COLOR_BLUE}============================================================${COLOR_RESET}"
}

validate_git_accounts() {
  local local_env="$1"

  ACCOUNT1_USER="${ACCOUNT1_USER:-}"
  ACCOUNT1_NAME="${ACCOUNT1_NAME:-}"
  ACCOUNT1_EMAIL="${ACCOUNT1_EMAIL:-}"
  ACCOUNT2_USER="${ACCOUNT2_USER:-}"
  ACCOUNT2_NAME="${ACCOUNT2_NAME:-}"
  ACCOUNT2_EMAIL="${ACCOUNT2_EMAIL:-}"

  if [ -z "$ACCOUNT1_USER" ]; then
    log_info "Git account setup skipped (no account configured)."
    log_info "Create ${local_env} or re-run './install.sh git' to configure later."
    return 1
  fi
  if ! is_valid_git_username "$ACCOUNT1_USER"; then
    log_warn "Invalid Git account 1 username '${ACCOUNT1_USER}' (${local_env}); skipping Git account setup."
    return 1
  fi
  if [ -z "$ACCOUNT1_NAME" ] || [ -z "$ACCOUNT1_EMAIL" ]; then
    log_warn "Git account 1 name/email incomplete (${local_env}); skipping Git account setup."
    return 1
  fi
  if has_control_chars "$ACCOUNT1_NAME" || has_control_chars "$ACCOUNT1_EMAIL"; then
    log_warn "Invalid control characters in Git account 1 name/email (${local_env}); skipping Git account setup."
    return 1
  fi

  if [ -n "$ACCOUNT2_USER" ] && ! is_valid_git_username "$ACCOUNT2_USER"; then
    log_warn "Invalid Git account 2 username '${ACCOUNT2_USER}' (${local_env}); continuing with single account (${ACCOUNT1_USER})."
    ACCOUNT2_USER=""
    ACCOUNT2_NAME=""
    ACCOUNT2_EMAIL=""
  elif [ -n "$ACCOUNT2_USER" ] && { [ -z "$ACCOUNT2_NAME" ] || [ -z "$ACCOUNT2_EMAIL" ] || has_control_chars "$ACCOUNT2_NAME" || has_control_chars "$ACCOUNT2_EMAIL"; }; then
    log_warn "Git account 2 name/email incomplete or invalid; continuing with single account (${ACCOUNT1_USER})."
    ACCOUNT2_USER=""
    ACCOUNT2_NAME=""
    ACCOUNT2_EMAIL=""
  fi
  return 0
}

save_git_accounts_env() {
  local local_env="$1"

  if [ "$DRY_RUN" = true ]; then
    log_dry "Initialize git accounts config at: ${local_env}"
    return 0
  fi

  mkdir -p "$(dirname "$local_env")"
  (
    umask 077
    {
      printf 'ACCOUNT1_USER=%s\n' "$(format_sh_single_quoted "$ACCOUNT1_USER")"
      printf 'ACCOUNT1_NAME=%s\n' "$(format_sh_single_quoted "$ACCOUNT1_NAME")"
      printf 'ACCOUNT1_EMAIL=%s\n' "$(format_sh_single_quoted "$ACCOUNT1_EMAIL")"
      printf '\n'
      printf 'ACCOUNT2_USER=%s\n' "$(format_sh_single_quoted "$ACCOUNT2_USER")"
      printf 'ACCOUNT2_NAME=%s\n' "$(format_sh_single_quoted "$ACCOUNT2_NAME")"
      printf 'ACCOUNT2_EMAIL=%s\n' "$(format_sh_single_quoted "$ACCOUNT2_EMAIL")"
    } > "$local_env"
  )
  chmod 600 "$local_env"
  log_ok "Saved git accounts config to: ${local_env}"
}

provision_git_account() {
  local u="$1"
  local n="$2"
  local e="$3"
  local ssh_dir="$4"

  local k="${ssh_dir}/id_ed25519_${u}"
  local p="${HOME}/Projects/${u}"
  local cfg="${HOME}/.gitconfig-${u}"

  if [ ! -d "$p" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Create workspace: ${p}"
    else
      mkdir -p "$p"
      log_ok "Created workspace: ${p}"
    fi
  else
    log_ok "Workspace exists: ${p}"
  fi

  if [ ! -f "$k" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Generate ed25519 SSH key: ${k} (${e})"
    elif ! command -v ssh-keygen >/dev/null 2>&1; then
      log_warn "'ssh-keygen' not found; skipping SSH key generation for ${u}. Install openssh-client and re-run './install.sh git'."
    else
      mkdir -p "$ssh_dir"
      chmod 700 "$ssh_dir"
      log_info "Generating SSH key for ${u} (${e})..."
      ssh-keygen -t ed25519 -C "$e" -f "$k" -N "" >/dev/null
      chmod 600 "$k"
      chmod 644 "${k}.pub"
      log_ok "Generated SSH key: ${k}"
    fi
  else
    log_ok "SSH key already exists: ${k}"
  fi

  if [ "$DRY_RUN" = true ]; then
    log_dry "Create git config ${cfg} (user=${n}, email=${e})"
  else
    : > "$cfg"
    git config --file "$cfg" user.name "$n"
    git config --file "$cfg" user.email "$e"
    git config --file "$cfg" user.signingkey "${k}.pub"
    git config --file "$cfg" core.sshCommand "ssh -i \"${k}\" -F /dev/null"
    log_ok "Configured: ${cfg}"
  fi
}

write_local_gitconfig() {
  local ssh_dir="$1"
  local local_gitconfig="${HOME}/.gitconfig.local"

  if [ "$DRY_RUN" = true ]; then
    if [ -n "$ACCOUNT2_USER" ]; then
      log_dry "Configure ${local_gitconfig} with includeIf rules for ${ACCOUNT1_USER} and ${ACCOUNT2_USER}"
    else
      log_dry "Configure ${local_gitconfig} for single account ${ACCOUNT1_USER}"
    fi
    return 0
  fi

  cat > "$local_gitconfig" << 'EOF'
# Auto-generated by dotconfig install.sh (Never committed)
# Default fallback user (signingkey keeps commit.gpgsign working outside account dirs;
# sshCommand stays scoped to ~/.gitconfig-<user> so custom ~/.ssh/config hosts are preserved)
EOF
  git config --file "$local_gitconfig" user.name "$ACCOUNT1_NAME"
  git config --file "$local_gitconfig" user.email "$ACCOUNT1_EMAIL"
  git config --file "$local_gitconfig" user.signingkey "${ssh_dir}/id_ed25519_${ACCOUNT1_USER}.pub"
  # Literal '~/' is intentional: Git expands tilde in includeIf.path at runtime
  # shellcheck disable=SC2088
  git config --file "$local_gitconfig" "includeIf.gitdir:~/.dotconfig/.path" "~/.gitconfig-${ACCOUNT1_USER}"
  # shellcheck disable=SC2088
  git config --file "$local_gitconfig" "includeIf.gitdir:~/Projects/${ACCOUNT1_USER}/.path" "~/.gitconfig-${ACCOUNT1_USER}"
  # shellcheck disable=SC2088
  git config --file "$local_gitconfig" "includeIf.gitdir:~/dev/.path" "~/.gitconfig-${ACCOUNT1_USER}"
  if [ -n "$ACCOUNT2_USER" ]; then
    # shellcheck disable=SC2088
    git config --file "$local_gitconfig" "includeIf.gitdir:~/Projects/${ACCOUNT2_USER}/.path" "~/.gitconfig-${ACCOUNT2_USER}"
  fi
  log_ok "Configured: ${local_gitconfig}"
}

setup_git_accounts() {
  log_info "Configuring Multi-account Git workspaces and SSH keys..."

  local local_env="${HOME}/.config/dotconfig/git-accounts.env"
  local can_prompt=false
  if can_prompt_tty; then
    can_prompt=true
  fi

  local should_save_env=false
  if [ -f "$local_env" ]; then
    load_git_accounts_env "$local_env"
  else
    should_save_env=true
    if [ "$can_prompt" = true ]; then
      prompt_git_accounts
    fi
  fi

  if ! validate_git_accounts "$local_env"; then
    return 0
  fi
  if [ "$should_save_env" = true ]; then
    save_git_accounts_env "$local_env"
  fi

  local ssh_dir="${HOME}/.ssh"
  provision_git_account "$ACCOUNT1_USER" "$ACCOUNT1_NAME" "$ACCOUNT1_EMAIL" "$ssh_dir"
  if [ -n "$ACCOUNT2_USER" ]; then
    provision_git_account "$ACCOUNT2_USER" "$ACCOUNT2_NAME" "$ACCOUNT2_EMAIL" "$ssh_dir"
  fi

  write_local_gitconfig "$ssh_dir"

  if [ "$DRY_RUN" = false ]; then
    guide_github_ssh_key "$ACCOUNT1_USER" "$ACCOUNT1_EMAIL"
    if [ -n "$ACCOUNT2_USER" ]; then
      if [ "$can_prompt" = true ] && has_clipboard_tool; then
        echo ""
        read_prompt "엔터를 누르면 두 번째 계정 (${ACCOUNT2_USER}) 키를 클립보드에 복사합니다..." _prompt_enter || true
      fi
      guide_github_ssh_key "$ACCOUNT2_USER" "$ACCOUNT2_EMAIL"
    fi
  fi
}

link_git_base() {
  log_info "Configuring Git (Global .gitconfig, .gitignore)..."
  link_target "${REPO_DIR}/git/.gitconfig" "${HOME}/.gitconfig"
  link_target "${REPO_DIR}/git/.gitignore" "${HOME}/.gitignore"
}

link_git() {
  link_git_base
  setup_git_accounts
}

link_zsh() {
  log_info "Configuring Zsh (Shell, Oh My Zsh, Powerlevel10k, Plugins)..."

  # Ensure Oh My Zsh is installed first so it does not overwrite ~/.zshrc
  local omz_dir="${HOME}/.oh-my-zsh"
  if [ ! -d "$omz_dir" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Clone Oh My Zsh into ${omz_dir}"
    else
      log_info "Cloning Oh My Zsh..."
      git clone --depth=1 https://github.com/ohmyzsh/ohmyzsh.git "$omz_dir"
      log_ok "Installed Oh My Zsh at: ${omz_dir}"
    fi
  else
    log_ok "Oh My Zsh is installed at: ${omz_dir}"
  fi

  link_target "${REPO_DIR}/zsh/.zshrc" "${HOME}/.zshrc"
  link_target "${REPO_DIR}/zsh/.zprofile" "${HOME}/.zprofile"
  link_target "${REPO_DIR}/zsh/.p10k.zsh" "${HOME}/.p10k.zsh"

  # Ensure powerlevel10k theme is installed
  local p10k_dir="${HOME}/powerlevel10k"
  if [ ! -d "$p10k_dir" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Clone powerlevel10k into ${p10k_dir}"
    else
      log_info "Cloning powerlevel10k..."
      git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$p10k_dir"
      log_ok "Installed powerlevel10k"
    fi
  else
    log_ok "Powerlevel10k is installed at: ${p10k_dir}"
  fi

  # Link powerlevel10k into Oh My Zsh custom themes for ZSH_THEME="powerlevel10k/powerlevel10k"
  local omz_themes="${omz_dir}/custom/themes"
  if [ "$DRY_RUN" = true ] && [ ! -d "$p10k_dir" ]; then
    log_dry "Create symlink: ${omz_themes}/powerlevel10k -> ${p10k_dir}"
  else
    if [ "$DRY_RUN" = false ]; then
      mkdir -p "$omz_themes"
    fi
    link_target "$p10k_dir" "${omz_themes}/powerlevel10k"
  fi

  # Ensure Oh My Zsh custom plugins are installed
  local omz_custom="${omz_dir}/custom/plugins"
  if [ "$DRY_RUN" = false ]; then
    mkdir -p "$omz_custom"
  fi

  # zsh-autosuggestions
  if [ ! -d "${omz_custom}/zsh-autosuggestions" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Clone zsh-autosuggestions into ${omz_custom}/zsh-autosuggestions"
    else
      log_info "Cloning zsh-autosuggestions..."
      git clone --depth=1 https://github.com/zsh-users/zsh-autosuggestions.git "${omz_custom}/zsh-autosuggestions"
      log_ok "Installed zsh-autosuggestions"
    fi
  else
    log_ok "zsh-autosuggestions is installed"
  fi

  # zsh-syntax-highlighting
  if [ ! -d "${omz_custom}/zsh-syntax-highlighting" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Clone zsh-syntax-highlighting into ${omz_custom}/zsh-syntax-highlighting"
    else
      log_info "Cloning zsh-syntax-highlighting..."
      git clone --depth=1 https://github.com/zsh-users/zsh-syntax-highlighting.git "${omz_custom}/zsh-syntax-highlighting"
      log_ok "Installed zsh-syntax-highlighting"
    fi
  else
    log_ok "zsh-syntax-highlighting is installed"
  fi

  configure_default_zsh
}

configure_default_zsh() {
  local target_user="${USER:-$(id -un 2>/dev/null || whoami)}"
  local zsh_bin=""
  zsh_bin="$(command -v zsh 2>/dev/null || true)"
  if [ -z "$zsh_bin" ]; then
    log_warn "zsh binary not found; cannot configure default login shell."
    return 0
  fi

  local current_shell=""
  if [ "$IS_LINUX" = true ] && command -v getent >/dev/null 2>&1; then
    current_shell="$(getent passwd "$target_user" 2>/dev/null | cut -d: -f7 || true)"
  elif [ "$IS_MAC" = true ] && command -v dscl >/dev/null 2>&1; then
    current_shell="$(dscl . -read "/Users/$target_user" UserShell 2>/dev/null | awk '{print $2}' || true)"
  fi
  if [ -z "$current_shell" ]; then
    current_shell="${SHELL:-}"
  fi

  if [ "$(basename "${current_shell:-}")" = "zsh" ]; then
    log_ok "Default login shell is already zsh (${current_shell})"
    return 0
  fi

  if [ "$IS_LINUX" = true ] && [ "$HAS_SUDO" = true ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Ensure ${zsh_bin} is in /etc/shells and change login shell via chsh -s ${zsh_bin} ${target_user}"
      return 0
    fi
    if [ -f /etc/shells ] && ! grep -qx "$zsh_bin" /etc/shells 2>/dev/null; then
      printf '%s\n' "$zsh_bin" | run_privileged tee -a /etc/shells >/dev/null
    fi
    if run_privileged chsh -s "$zsh_bin" "$target_user" 2>/dev/null || run_privileged usermod -s "$zsh_bin" "$target_user" 2>/dev/null; then
      SHELL_CHANGED=true
      log_ok "Changed default login shell to: ${zsh_bin}"
    else
      log_warn "Failed to change login shell automatically. Run: chsh -s ${zsh_bin}"
    fi
  elif [ "$IS_LINUX" = true ]; then
    log_info "Current login shell is '${current_shell:-unknown}' (rootless mode). Run 'chsh -s ${zsh_bin}' or start zsh interactively from ~/.bashrc if permitted."
  fi
}

install_nerd_font() {
  local font_name="$1"
  local cask_name="$2"
  local zip_name="$3"
  local check_pattern="$4"
  local font_dir

  if [ "$IS_MAC" = true ]; then
    font_dir="${HOME}/Library/Fonts"
  else
    font_dir="${HOME}/.local/share/fonts"
  fi

  if compgen -G "${font_dir}/${check_pattern}" >/dev/null 2>&1; then
    log_ok "Nerd Font (${font_name}) is installed in ${font_dir}"
    return 0
  fi

  if [ "$DRY_RUN" = true ]; then
    if [ "$IS_MAC" = true ] && command -v brew >/dev/null 2>&1; then
      log_dry "Install Nerd Font (${font_name}) via: brew install --cask ${cask_name}"
    else
      log_dry "Download and extract ${zip_name}.zip from Nerd Fonts release into ${font_dir}"
    fi
    return 0
  fi

  mkdir -p "$font_dir"
  if [ "$IS_MAC" = true ] && command -v brew >/dev/null 2>&1; then
    log_info "Installing Nerd Font (${font_name}) via Homebrew Cask..."
    brew install --cask "$cask_name"
    log_ok "Installed Nerd Font (${font_name})"
  else
    log_info "Downloading Nerd Font (${font_name}) to ${font_dir}..."
    local tmp_dir=""
    local tmp_zip=""
    tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/dotconfig_font_XXXXXX")"
    tmp_zip="${tmp_dir}/${zip_name}.zip"
    if ! curl -fsSL "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/${zip_name}.zip" -o "$tmp_zip" \
      || ! unzip -qo "$tmp_zip" -d "$font_dir"; then
      rm -rf "$tmp_dir"
      log_warn "Failed to download or extract Nerd Font (${font_name}); continuing."
      return 1
    fi
    rm -rf "$tmp_dir"
    if [ "$IS_LINUX" = true ] && command -v fc-cache >/dev/null 2>&1; then
      fc-cache -f "$font_dir"
    fi
    log_ok "Installed Nerd Font (${font_name}) at: ${font_dir}"
  fi
}

install_fonts() {
  log_info "Checking Nerd Fonts (D2Coding, ComicShannsMono)..."
  install_nerd_font "D2Coding" "font-d2coding-nerd-font" "D2Coding" "D2*NerdFont*"
  install_nerd_font "ComicShannsMono" "font-comic-shanns-mono-nerd-font" "ComicShannsMono" "ComicShannsMonoNerdFont*"

  # Ensure macOS CoreText registers user fonts and strips quarantine attributes
  if [ "$IS_MAC" = true ] && [ "$DRY_RUN" = false ] && [ -d "${HOME}/Library/Fonts" ]; then
    xattr -dr com.apple.quarantine "${HOME}/Library/Fonts" 2>/dev/null || true
    if command -v swift >/dev/null 2>&1; then
      swift -e '
import CoreText
import Foundation
let dir = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Fonts")
if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
  for f in files where ["otf", "ttf"].contains(f.pathExtension.lowercased()) {
    CTFontManagerRegisterFontsForURL(f as CFURL, .user, nil)
  }
}
' >/dev/null 2>&1 || true
    fi
  fi
}

link_tmux() {
  log_info "Configuring Tmux (~/.tmux.conf, TPM, Plugins)..."
  link_target "${REPO_DIR}/tmux/tmux.conf" "${HOME}/.tmux.conf"

  # Ensure Tmux Plugin Manager (tpm) is installed
  local tpm_dir="${HOME}/.tmux/plugins/tpm"
  if [ ! -d "$tpm_dir" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Clone tpm into ${tpm_dir}"
    else
      log_info "Cloning Tmux Plugin Manager (tpm)..."
      mkdir -p "$(dirname "$tpm_dir")"
      git clone --depth=1 https://github.com/tmux-plugins/tpm "$tpm_dir"
      log_ok "Installed tpm at: ${tpm_dir}"
    fi
  else
    log_ok "tpm is installed at: ${tpm_dir}"
  fi

  # Auto-install/sync Tmux plugins defined in ~/.tmux.conf via TPM
  if [ -x "${tpm_dir}/bin/install_plugins" ]; then
    if [ "$DRY_RUN" = true ]; then
      log_dry "Install Tmux plugins via: ${tpm_dir}/bin/install_plugins"
    elif command -v tmux >/dev/null 2>&1 || [ -x "${HOME}/.linuxbrew/bin/tmux" ] || [ -x "${HOME}/goinfre/.linuxbrew/bin/tmux" ] || [ -x "/opt/homebrew/bin/tmux" ]; then
      log_info "Installing Tmux plugins via TPM..."
      if PATH="${HOME}/.linuxbrew/bin:${HOME}/goinfre/.linuxbrew/bin:/opt/homebrew/bin:/usr/local/bin:${PATH}" "${tpm_dir}/bin/install_plugins"; then
        log_ok "Tmux plugins synchronized."
      else
        log_warn "Some Tmux plugins failed to install."
      fi
    fi
  fi
}

normalize_terminal_choice() {
  local raw
  raw="$(echo "$1" | tr '[:upper:]' '[:lower:]')"
  case "$raw" in
    alacritty) echo "alacritty" ;;
    wezterm)   echo "wezterm" ;;
    none|skip) echo "none" ;;
    *)         return 1 ;;
  esac
}

save_terminal_choice() {
  local term_env="$1"
  local choice="$2"

  if [ "$DRY_RUN" = true ]; then
    log_dry "Save terminal preference (${choice}) to ${term_env}"
    return 0
  fi

  mkdir -p "$(dirname "$term_env")"
  printf 'TERMINAL_EMULATOR="%s"\n' "$choice" > "$term_env"
  log_ok "Saved terminal preference (${choice}) to ${term_env}"
}

select_terminal() {
  local term_env="${HOME}/.config/dotconfig/terminal.env"
  SELECTED_TERMINAL=""

  # 1) Explicit flag (--terminal) or environment variable (DOTCONFIG_TERMINAL)
  if [ -n "$TERMINAL_CHOICE" ]; then
    if ! SELECTED_TERMINAL="$(normalize_terminal_choice "$TERMINAL_CHOICE")"; then
      log_warn "Invalid terminal choice: ${TERMINAL_CHOICE} (expected: alacritty, wezterm, none)"
      exit 1
    fi
    save_terminal_choice "$term_env" "$SELECTED_TERMINAL"
    return 0
  fi

  # 2) Reuse saved choice unless -f / --force is passed
  if [ "$FORCE" = false ] && [ -f "$term_env" ]; then
    local saved_raw=""
    saved_raw="$(grep -E '^TERMINAL_EMULATOR=' "$term_env" 2>/dev/null | head -n 1 | cut -d'=' -f2- | tr -d '"' | tr -d "'" || true)"
    if [ -n "$saved_raw" ] && SELECTED_TERMINAL="$(normalize_terminal_choice "$saved_raw" 2>/dev/null)"; then
      log_ok "Using saved terminal preference: ${SELECTED_TERMINAL} (use -f to re-select)"
      return 0
    fi
  fi

  # 3) Interactive prompt (Method B: prompt when entering link_terminal)
  local can_prompt=false
  if can_prompt_tty; then
    can_prompt=true
  fi

  if [ "$can_prompt" = true ]; then
    local _term_input=""
    echo ""
    echo -e "${COLOR_BLUE}============================================================${COLOR_RESET}"
    echo -e "${COLOR_BLUE}[터미널 에뮬레이터 선택]${COLOR_RESET} 설치 및 링크할 터미널을 선택하세요."
    echo "  1) Alacritty (기본값)"
    echo "  2) WezTerm"
    echo "  3) 건너뛰기 (GUI 터미널 설정 안 함)"
    echo -e "${COLOR_BLUE}============================================================${COLOR_RESET}"
    read_prompt "선택 [1/2/3] (Enter = 1): " _term_input || _term_input=""

    case "$(echo "$_term_input" | tr '[:upper:]' '[:lower:]')" in
      ""|1|alacritty) SELECTED_TERMINAL="alacritty" ;;
      2|wezterm)      SELECTED_TERMINAL="wezterm" ;;
      3|none|skip)    SELECTED_TERMINAL="none" ;;
      *)
        log_warn "Invalid selection '${_term_input}'; defaulting to 'alacritty'."
        SELECTED_TERMINAL="alacritty"
        ;;
    esac
    save_terminal_choice "$term_env" "$SELECTED_TERMINAL"
    return 0
  fi

  # 4) Non-interactive fallback: default to Alacritty
  SELECTED_TERMINAL="alacritty"
  log_info "Non-interactive mode: defaulting terminal emulator to '${SELECTED_TERMINAL}'."
  save_terminal_choice "$term_env" "$SELECTED_TERMINAL"
}

install_terminal_cask() {
  local cask_name="$1"
  local app_path="$2"
  local bin_name="$3"

  if [ "$IS_MAC" != true ]; then
    return 0
  fi

  local brew_cmd=""
  if command -v brew >/dev/null 2>&1; then
    brew_cmd="brew"
  elif [ -x "/opt/homebrew/bin/brew" ]; then
    brew_cmd="/opt/homebrew/bin/brew"
  elif [ -x "/usr/local/bin/brew" ]; then
    brew_cmd="/usr/local/bin/brew"
  fi

  if [ -d "$app_path" ] || command -v "$bin_name" >/dev/null 2>&1 || { [ -n "$brew_cmd" ] && "$brew_cmd" list --cask "$cask_name" >/dev/null 2>&1; }; then
    log_ok "Terminal app (${cask_name}) is already installed."
    return 0
  fi

  if [ -z "$brew_cmd" ]; then
    log_warn "Homebrew not found; skipping ${cask_name} cask installation."
    return 0
  fi

  if [ "$DRY_RUN" = true ]; then
    log_dry "Install ${cask_name} via: ${brew_cmd} install --cask ${cask_name}"
    return 0
  fi

  log_info "Installing ${cask_name} via Homebrew Cask..."
  "$brew_cmd" install --cask "$cask_name"
  log_ok "Installed ${cask_name}"
}

link_terminal() {
  log_info "Configuring Terminal Emulator (Alacritty / WezTerm)..."
  select_terminal

  case "$SELECTED_TERMINAL" in
    alacritty)
      install_terminal_cask "alacritty" "/Applications/Alacritty.app" "alacritty"
      link_target "${REPO_DIR}/alacritty" "${HOME}/.config/alacritty"
      unlink_repo_target "${REPO_DIR}/wezterm/wezterm.lua" "${HOME}/.wezterm.lua"
      unlink_repo_target "${REPO_DIR}/wezterm/wezterm.lua" "${HOME}/.config/wezterm/wezterm.lua"
      ;;
    wezterm)
      install_terminal_cask "wezterm" "/Applications/WezTerm.app" "wezterm"
      link_target "${REPO_DIR}/wezterm/wezterm.lua" "${HOME}/.wezterm.lua"
      if [ "$IS_LINUX" = true ]; then
        if [ "$DRY_RUN" = false ]; then
          mkdir -p "${HOME}/.config/wezterm"
        fi
        link_target "${REPO_DIR}/wezterm/wezterm.lua" "${HOME}/.config/wezterm/wezterm.lua"
      fi
      unlink_repo_target "${REPO_DIR}/alacritty" "${HOME}/.config/alacritty"
      ;;
    none)
      log_info "Skipping GUI terminal emulator installation and configuration."
      unlink_repo_target "${REPO_DIR}/alacritty" "${HOME}/.config/alacritty"
      unlink_repo_target "${REPO_DIR}/wezterm/wezterm.lua" "${HOME}/.wezterm.lua"
      unlink_repo_target "${REPO_DIR}/wezterm/wezterm.lua" "${HOME}/.config/wezterm/wezterm.lua"
      ;;
  esac
}

run_privileged() {
  if [ -n "$SUDO_CMD" ]; then
    "$SUDO_CMD" "$@"
  else
    "$@"
  fi
}

run_apt_noninteractive() {
  if [ -n "$SUDO_CMD" ]; then
    "$SUDO_CMD" DEBIAN_FRONTEND=noninteractive "$@"
  else
    DEBIAN_FRONTEND=noninteractive "$@"
  fi
}

is_valid_release_tag() {
  local val="$1"
  [ -n "$val" ] || return 1
  case "$val" in
    .|..|*..*|*[!A-Za-z0-9._-]*|[!A-Za-z0-9]*) return 1 ;;
  esac
  return 0
}

github_latest_tag() {
  local repo="$1"
  local final_url=""
  final_url="$(curl -fsSL -o /dev/null -w '%{url_effective}' "https://github.com/${repo}/releases/latest" 2>/dev/null || true)"
  if [ -z "$final_url" ] || [ "$final_url" = "https://github.com/${repo}/releases/latest" ]; then
    return 1
  fi
  local tag="${final_url##*/}"
  tag="${tag%%[?#]*}"
  if ! is_valid_release_tag "$tag"; then
    return 1
  fi
  echo "$tag"
}

version_ge() {
  local v1="${1#v}"
  local v2="${2#v}"
  awk -v a="$v1" -v b="$v2" '
    BEGIN {
      na = split(a, pa, ".");
      nb = split(b, pb, ".");
      n = (na > nb ? na : nb);
      for (i = 1; i <= n; i++) {
        sa = (i <= na ? pa[i] : "0"); sub(/[^0-9].*/, "", sa); va = (sa == "" ? 0 : sa + 0);
        sb = (i <= nb ? pb[i] : "0"); sub(/[^0-9].*/, "", sb); vb = (sb == "" ? 0 : sb + 0);
        if (va > vb) exit 0;
        if (va < vb) exit 1;
      }
      exit 0;
    }
  '
}

compute_sha256() {
  local file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$file" | awk '{print $1}'
  else
    return 1
  fi
}

extract_sha256_from_manifest() {
  local manifest_file="$1"
  local asset_name="$2"
  awk -v target="$asset_name" '
    {
      hash = $1
      file = $2
      sub(/^\*/, "", file)
      sub(/^.*\//, "", file)
      if (file == target && hash ~ /^[0-9a-fA-F]{64}$/) {
        print tolower(hash)
        exit 0
      }
    }
  ' "$manifest_file"
}

extract_sha256_from_github_api() {
  local repo="$1"
  local tag="$2"
  local asset_name="$3"
  command -v python3 >/dev/null 2>&1 || return 1

  local api_json=""
  api_json="$(curl -fsSL -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/${repo}/releases/tags/${tag}" 2>/dev/null || true)"
  [ -n "$api_json" ] || return 1

  printf '%s' "$api_json" | python3 -c '
import json, re, sys
target = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(1)
for asset in data.get("assets", []):
    if asset.get("name") == target:
        digest = str(asset.get("digest") or "")
        if digest.startswith("sha256:"):
            digest = digest[7:]
        if re.fullmatch(r"[0-9a-fA-F]{64}", digest):
            print(digest.lower())
            sys.exit(0)
sys.exit(1)
' "$asset_name" 2>/dev/null
}

verify_github_release_archive() {
  local archive_path="$1"
  local repo="$2"
  local tag="$3"
  local asset_name="$4"
  local checksum_url="${5:-}"

  local expected=""
  if [ -n "$checksum_url" ]; then
    local manifest_tmp=""
    manifest_tmp="$(mktemp "${TMPDIR:-/tmp}/dotconfig_sha_XXXXXX")"
    if curl -fsSL "$checksum_url" -o "$manifest_tmp" 2>/dev/null; then
      expected="$(extract_sha256_from_manifest "$manifest_tmp" "$asset_name" || true)"
    fi
    rm -f "$manifest_tmp"
  fi

  if [ -z "$expected" ]; then
    expected="$(extract_sha256_from_github_api "$repo" "$tag" "$asset_name" || true)"
  fi

  local require_checksum="${DOTCONFIG_REQUIRE_CHECKSUM:-1}"
  if [ -z "$expected" ]; then
    if [ "$require_checksum" != "0" ]; then
      log_warn "SHA-256 checksum unavailable for ${asset_name} (set DOTCONFIG_REQUIRE_CHECKSUM=0 to bypass); aborting."
      return 1
    fi
    log_warn "SHA-256 checksum unavailable for ${asset_name}; continuing without checksum verification (DOTCONFIG_REQUIRE_CHECKSUM=0)."
    return 0
  fi

  local actual=""
  if ! actual="$(compute_sha256 "$archive_path")"; then
    log_warn "No sha256sum/shasum tool found; cannot verify ${asset_name}."
    [ "$require_checksum" != "0" ] && return 1
    return 0
  fi
  actual="$(printf '%s' "$actual" | tr '[:upper:]' '[:lower:]')"
  if [ "$actual" != "$expected" ]; then
    log_warn "SHA-256 mismatch for ${asset_name}: expected ${expected}, got ${actual}"
    return 1
  fi
  log_ok "Verified SHA-256 for ${asset_name}"
  return 0
}

install_github_cli_binary() {
  local bin_name="$1"
  local repo="$2"
  local checksum_pattern="$3"
  shift 3

  local tag=""
  if ! tag="$(github_latest_tag "$repo")"; then
    log_warn "Failed to resolve latest release tag for ${bin_name} (${repo}); skipping."
    return 0
  fi

  local ver="${tag#v}"
  local tmp_dir=""
  local url_pattern=""
  local url=""
  local asset_name=""
  local checksum_url=""
  local found_bin=""
  local installed=false

  for url_pattern in "$@"; do
    url="${url_pattern//__VER__/$ver}"
    asset_name="${url##*/}"
    checksum_url=""
    if [ -n "$checksum_pattern" ]; then
      checksum_url="${checksum_pattern//__VER__/$ver}"
    fi
    tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/dotconfig_pkg_XXXXXX")"

    log_info "Installing ${bin_name} (${tag}) from ${repo}..."
    if ! curl -fsSL "$url" -o "${tmp_dir}/pkg.tar.gz"; then
      log_warn "Failed to download ${bin_name} from ${url}."
      rm -rf "$tmp_dir"
      continue
    fi
    if ! verify_github_release_archive "${tmp_dir}/pkg.tar.gz" "$repo" "$tag" "$asset_name" "$checksum_url"; then
      rm -rf "$tmp_dir"
      continue
    fi
    if ! tar -xzf "${tmp_dir}/pkg.tar.gz" -C "$tmp_dir"; then
      log_warn "Failed to extract ${bin_name} archive from ${url}."
      rm -rf "$tmp_dir"
      continue
    fi

    found_bin="$(find "$tmp_dir" -type f -name "$bin_name" | head -n 1 || true)"
    if [ -z "$found_bin" ]; then
      log_warn "Binary '${bin_name}' not found inside archive from ${url}; trying next source if available."
      rm -rf "$tmp_dir"
      continue
    fi

    if run_privileged install -m 0755 "$found_bin" "/usr/local/bin/${bin_name}"; then
      log_ok "Installed ${bin_name} (${tag}) at /usr/local/bin/${bin_name}"
      installed=true
    else
      log_warn "Failed to install ${bin_name} into /usr/local/bin; continuing."
    fi
    rm -rf "$tmp_dir"
    break
  done

  if [ "$installed" = false ]; then
    log_warn "Could not install ${bin_name} (${tag}); continuing."
  fi
}

install_neovim_release() {
  local nvim_arch="$1"
  local tag=""
  if ! tag="$(github_latest_tag "neovim/neovim")"; then
    log_warn "Failed to resolve latest Neovim release; skipping."
    return 0
  fi

  local asset_name="nvim-linux-${nvim_arch}.tar.gz"
  local url="https://github.com/neovim/neovim/releases/download/${tag}/${asset_name}"
  local checksum_url="https://github.com/neovim/neovim/releases/download/${tag}/shasum.txt"
  local tmp_dir=""
  tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/dotconfig_nvim_XXXXXX")"

  log_info "Installing Neovim (${tag}, ${nvim_arch}) into /opt/nvim..."
  if curl -fsSL "$url" -o "${tmp_dir}/nvim.tar.gz" \
    && verify_github_release_archive "${tmp_dir}/nvim.tar.gz" "neovim/neovim" "$tag" "$asset_name" "$checksum_url" \
    && tar -xzf "${tmp_dir}/nvim.tar.gz" -C "$tmp_dir"; then
    local extracted=""
    extracted="$(find "$tmp_dir" -maxdepth 1 -mindepth 1 -type d -name 'nvim-linux*' | head -n 1 || true)"
    if [ -n "$extracted" ] && [ -x "${extracted}/bin/nvim" ]; then
      local stage_dir="/opt/nvim.new"
      local backup_dir="/opt/nvim.old"
      if run_privileged rm -rf "$stage_dir" "$backup_dir" \
        && run_privileged mv "$extracted" "$stage_dir" \
        && run_privileged chown -R root:root "$stage_dir" \
        && run_privileged chmod -R a+rX "$stage_dir"; then
        if [ -e /opt/nvim ]; then
          run_privileged mv /opt/nvim "$backup_dir"
        fi
        if run_privileged mv "$stage_dir" /opt/nvim \
          && run_privileged ln -sfn /opt/nvim/bin/nvim /usr/local/bin/nvim; then
          run_privileged rm -rf "$backup_dir"
          log_ok "Installed Neovim (${tag}) -> /usr/local/bin/nvim"
        else
          if [ ! -e /opt/nvim ] && [ -e "$backup_dir" ]; then
            run_privileged mv "$backup_dir" /opt/nvim || true
          fi
          run_privileged rm -rf "$stage_dir" || true
          log_warn "Failed to finalize Neovim swap in /opt/nvim; previous version preserved if present."
        fi
      else
        run_privileged rm -rf "$stage_dir" || true
        log_warn "Failed to stage Neovim into ${stage_dir}; continuing."
      fi
    else
      log_warn "Extracted Neovim directory invalid; skipping."
    fi
  else
    log_warn "Failed to download, verify, or extract Neovim from ${url}; continuing."
  fi
  rm -rf "$tmp_dir"
}

ensure_ubuntu_cli_aliases() {
  if command -v batcat >/dev/null 2>&1 && ! command -v bat >/dev/null 2>&1; then
    run_privileged ln -sfn "$(command -v batcat)" /usr/local/bin/bat
    log_ok "Linked /usr/local/bin/bat -> batcat"
  fi
  if command -v fdfind >/dev/null 2>&1 && ! command -v fd >/dev/null 2>&1; then
    run_privileged ln -sfn "$(command -v fdfind)" /usr/local/bin/fd
    log_ok "Linked /usr/local/bin/fd -> fdfind"
  fi
}

ensure_ubuntu_locale() {
  if command -v locale-gen >/dev/null 2>&1; then
    if ! locale -a 2>/dev/null | grep -qiE '^en_US\.(utf8|utf-8)$'; then
      log_info "Generating en_US.UTF-8 locale..."
      run_privileged locale-gen en_US.UTF-8 || log_warn "locale-gen en_US.UTF-8 failed; continuing."
    fi
  fi
  if command -v update-locale >/dev/null 2>&1; then
    case "${LANG:-}" in
      *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;;
      *)
        run_privileged update-locale LANG=en_US.UTF-8 >/dev/null 2>&1 || true
        ;;
    esac
  fi
}

command_satisfies_min_version() {
  local cmd="$1"
  local min_ver="${2:-}"

  [ "$FORCE" = false ] || return 1
  command -v "$cmd" >/dev/null 2>&1 || return 1
  [ -n "$min_ver" ] || return 0

  local detected_ver=""
  case "$cmd" in
    nvim)
      detected_ver="$(nvim --version 2>/dev/null | head -n 1 | awk '{print $2}' || true)"
      ;;
    fzf)
      detected_ver="$(fzf --version 2>/dev/null | awk '{print $1}' || true)"
      ;;
    *)
      detected_ver="$("$cmd" --version 2>/dev/null | head -n 1 | grep -oE '[0-9]+(\.[0-9]+)+' | head -n 1 || true)"
      ;;
  esac

  [ -n "$detected_ver" ] && version_ge "$detected_ver" "$min_ver"
}

install_ubuntu_github_clis() {
  local deb_arch="$1"
  local gnu_arch="$2"
  local nvim_arch="$3"

  if command_satisfies_min_version "nvim" "0.10"; then
    log_ok "Neovim satisfies >= 0.10"
  else
    install_neovim_release "$nvim_arch"
  fi

  if command_satisfies_min_version "lazygit"; then
    log_ok "lazygit is already installed"
  else
    install_github_cli_binary "lazygit" "jesseduffield/lazygit" \
      "https://github.com/jesseduffield/lazygit/releases/download/v__VER__/checksums.txt" \
      "https://github.com/jesseduffield/lazygit/releases/download/v__VER__/lazygit___VER___linux_${nvim_arch}.tar.gz" \
      "https://github.com/jesseduffield/lazygit/releases/download/v__VER__/lazygit___VER___Linux_${nvim_arch}.tar.gz"
  fi

  if command_satisfies_min_version "fzf" "0.48"; then
    log_ok "fzf satisfies >= 0.48"
  else
    install_github_cli_binary "fzf" "junegunn/fzf" \
      "https://github.com/junegunn/fzf/releases/download/v__VER__/fzf___VER___checksums.txt" \
      "https://github.com/junegunn/fzf/releases/download/v__VER__/fzf-__VER__-linux_${deb_arch}.tar.gz"
  fi

  if command_satisfies_min_version "zoxide"; then
    log_ok "zoxide is already installed"
  else
    install_github_cli_binary "zoxide" "ajeetdsouza/zoxide" "" \
      "https://github.com/ajeetdsouza/zoxide/releases/download/v__VER__/zoxide-__VER__-${gnu_arch}-unknown-linux-musl.tar.gz"
  fi

  if command_satisfies_min_version "eza"; then
    log_ok "eza is already installed"
  else
    install_github_cli_binary "eza" "eza-community/eza" "" \
      "https://github.com/eza-community/eza/releases/download/v__VER__/eza_${gnu_arch}-unknown-linux-musl.tar.gz" \
      "https://github.com/eza-community/eza/releases/download/v__VER__/eza_${gnu_arch}-unknown-linux-gnu.tar.gz"
  fi

  if command_satisfies_min_version "gh"; then
    log_ok "gh is already installed"
  else
    install_github_cli_binary "gh" "cli/cli" \
      "https://github.com/cli/cli/releases/download/v__VER__/gh___VER___checksums.txt" \
      "https://github.com/cli/cli/releases/download/v__VER__/gh___VER___linux_${deb_arch}.tar.gz"
  fi
}

install_ubuntu_apt_packages() {
  log_info "Using Ubuntu sudo/apt package strategy (skipping Linuxbrew)..."
  local arch_pair deb_arch gnu_arch nvim_arch
  arch_pair="$(detect_arch_pair)"
  deb_arch="${arch_pair%% *}"
  gnu_arch="${arch_pair##* }"
  if [ "$deb_arch" = "amd64" ]; then
    nvim_arch="x86_64"
  else
    nvim_arch="$deb_arch"
  fi

  local apt_pkgs=(
    git zsh tmux ripgrep bat fd-find curl unzip tar xz-utils
    openssh-client ca-certificates gnupg locales build-essential python3 python3-venv
  )

  if [ "$DRY_RUN" = true ]; then
    log_dry "Run: ${SUDO_CMD:+${SUDO_CMD} }DEBIAN_FRONTEND=noninteractive apt-get update -qq && apt-get install -y -qq ${apt_pkgs[*]}"
    log_dry "Ensure /usr/local/bin/bat -> batcat, /usr/local/bin/fd -> fdfind, and UTF-8 locale (en_US.UTF-8)"
    log_dry "Install/verify latest Linux binaries (${deb_arch}/${nvim_arch}/${gnu_arch}): neovim (>= 0.10), lazygit, fzf (>= 0.48), zoxide, eza, gh"
    return 0
  fi

  run_apt_noninteractive apt-get update -qq
  run_apt_noninteractive apt-get install -y -qq "${apt_pkgs[@]}"

  ensure_ubuntu_cli_aliases
  ensure_ubuntu_locale
  install_ubuntu_github_clis "$deb_arch" "$gnu_arch" "$nvim_arch"
}

install_packages() {
  log_info "Checking package manager & Brewfile..."

  if [ "$IS_LINUX" = true ] && [ "$USE_APT" = true ]; then
    install_ubuntu_apt_packages
    return 0
  fi

  # 42 Goinfre Quota Protection: Relocate Linuxbrew and its download cache when ~/goinfre exists
  if [ "$IS_LINUX" = true ] && [ -d "${HOME}/goinfre" ]; then
    log_info "Detected ~/goinfre. Configuring quota-safe Linuxbrew storage..."
    setup_goinfre_symlink "${HOME}" ".linuxbrew"
    setup_goinfre_symlink "${HOME}" ".cache/Homebrew"
  fi

  local brew_cmd=""
  if command -v brew >/dev/null 2>&1; then
    brew_cmd="brew"
  elif [ -x "/opt/homebrew/bin/brew" ]; then
    brew_cmd="/opt/homebrew/bin/brew"
  elif [ -x "/usr/local/bin/brew" ]; then
    brew_cmd="/usr/local/bin/brew"
  elif [ -x "$HOME/.linuxbrew/bin/brew" ]; then
    brew_cmd="$HOME/.linuxbrew/bin/brew"
  elif [ -x "$HOME/goinfre/.linuxbrew/bin/brew" ]; then
    brew_cmd="$HOME/goinfre/.linuxbrew/bin/brew"
  elif [ -x "/home/linuxbrew/.linuxbrew/bin/brew" ]; then
    brew_cmd="/home/linuxbrew/.linuxbrew/bin/brew"
  fi

  # Auto-install Homebrew if not detected
  if [ -z "$brew_cmd" ]; then
    log_warn "Homebrew is not detected on this system."
    if [ "$IS_LINUX" = true ]; then
      if [ "$DRY_RUN" = true ]; then
        if [ -d "${HOME}/goinfre" ]; then
          log_dry "Install Homebrew (rootless) into ${HOME}/.linuxbrew (-> ${HOME}/goinfre/.linuxbrew)"
          log_dry "Run command: '${HOME}/.linuxbrew/bin/brew bundle --file=${REPO_DIR}/Brewfile'"
        else
          log_dry "Install Homebrew (rootless) into ${HOME}/.linuxbrew"
          log_dry "Run command: '${HOME}/.linuxbrew/bin/brew bundle --file=${REPO_DIR}/Brewfile'"
        fi
        return 0
      fi
      log_info "Installing Homebrew into ${HOME}/.linuxbrew (no sudo required)..."
      git clone https://github.com/Homebrew/brew "${HOME}/.linuxbrew/Homebrew"
      mkdir -p "${HOME}/.linuxbrew/bin"
      ln -sf ../Homebrew/bin/brew "${HOME}/.linuxbrew/bin/brew"
      eval "$("${HOME}/.linuxbrew/bin/brew" shellenv)"
      brew_cmd="${HOME}/.linuxbrew/bin/brew"
      log_ok "Installed Homebrew at: ${HOME}/.linuxbrew"
    else
      if [ "$DRY_RUN" = true ]; then
        log_dry "Install Homebrew via official macOS installer"
        log_dry "Run command: 'brew bundle --file=${REPO_DIR}/Brewfile'"
        return 0
      fi
      log_info "Installing Homebrew on macOS..."
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
      if [ -x "/opt/homebrew/bin/brew" ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
        brew_cmd="/opt/homebrew/bin/brew"
      elif [ -x "/usr/local/bin/brew" ]; then
        eval "$(/usr/local/bin/brew shellenv)"
        brew_cmd="/usr/local/bin/brew"
      elif command -v brew >/dev/null 2>&1; then
        brew_cmd="brew"
      fi
      log_ok "Installed Homebrew"
    fi
  fi

  if [ -n "$brew_cmd" ]; then
    log_info "Using Homebrew at: $("$brew_cmd" --prefix 2>/dev/null || echo "$brew_cmd")"
    if [ "$DRY_RUN" = true ]; then
      log_dry "Run command: '$brew_cmd bundle --file=${REPO_DIR}/Brewfile'"
    else
      "$brew_cmd" bundle --file="${REPO_DIR}/Brewfile"
      log_ok "Brewfile packages processed successfully."
    fi
  fi
}

build_formatter() {
  log_info "Building Formatter Docker Image (dotconfig-formatter:latest)..."
  if ! command -v docker >/dev/null 2>&1; then
    log_warn "Docker is not installed or not in PATH; skipping formatter build."
    return 1
  fi

  if [ "$DRY_RUN" = true ]; then
    log_dry "Build docker image: dotconfig-formatter:latest from ${REPO_DIR}/docker/formatter"
    return 0
  fi

  "${REPO_DIR}/docker/formatter/build.sh"
  log_ok "Formatter Docker Image built successfully."
}

run_gui_phase() {
  if [ "$HAS_GUI" = true ]; then
    install_fonts
    link_terminal
    link_ide
  else
    log_info "Headless environment detected; skipping GUI modules (fonts, terminal, ide)."
    log_info "Run './install.sh --gui fonts terminal ide' to configure GUI modules later."
  fi
}

# ------------------------------------------------------------------------------
# Argument Parsing & Entrypoint
# ------------------------------------------------------------------------------
MODULES=()

main() {
  MODULES=()
  local dump_extensions=false
  local local_term_val=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -n|--dry-run)
        DRY_RUN=true
        shift
        ;;
      -f|--force)
        FORCE=true
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      --dump-extensions)
        dump_extensions=true
        shift
        ;;
      --use-apt)
        PRIVILEGE_OVERRIDE="apt"
        shift
        ;;
      --rootless)
        PRIVILEGE_OVERRIDE="rootless"
        shift
        ;;
      --gui)
        UI_OVERRIDE="gui"
        shift
        ;;
      --headless)
        UI_OVERRIDE="headless"
        shift
        ;;
      --skip-agents-cli)
        SKIP_AGENTS_CLI=true
        shift
        ;;
      --terminal)
        if [ $# -lt 2 ]; then
          log_warn "--terminal requires a value: alacritty | wezterm | none"
          exit 1
        fi
        if ! TERMINAL_CHOICE="$(normalize_terminal_choice "$2")"; then
          log_warn "Invalid terminal option: $2 (expected: alacritty, wezterm, none)"
          exit 1
        fi
        shift 2
        ;;
      --terminal=*)
        local_term_val="${1#*=}"
        if ! TERMINAL_CHOICE="$(normalize_terminal_choice "$local_term_val")"; then
          log_warn "Invalid terminal option: ${local_term_val} (expected: alacritty, wezterm, none)"
          exit 1
        fi
        shift
        ;;
      nvim|agents|ide|git|zsh|tmux|terminal|fonts|formatter|docker|packages|brew|all)
        MODULES+=("$1")
        shift
        ;;
      *)
        log_warn "Unknown option or module: $1"
        usage
        exit 1
        ;;
    esac
  done

  if [ "$dump_extensions" = true ]; then
    dump_antigravity_extensions
    exit $?
  fi

  if [ ${#MODULES[@]} -eq 0 ]; then
    MODULES=("all")
  fi

  log_info "Starting dotconfig installation from: ${REPO_DIR}"
  if [ "$DRY_RUN" = true ]; then
    log_dry "DRY RUN MODE ENABLED - No changes will be written to disk."
  fi
  detect_environment

  local mod
  for mod in "${MODULES[@]}"; do
    case "$mod" in
      nvim)             link_nvim ;;
      agents)           link_agents ;;
      ide)              link_ide ;;
      git)              link_git ;;
      zsh)              link_zsh ;;
      tmux)             link_tmux ;;
      terminal)         link_terminal ;;
      fonts)            install_fonts ;;
      formatter|docker) build_formatter ;;
      packages|brew)    install_packages ;;
      all)
        install_packages
        link_git_base
        link_zsh
        link_tmux
        link_nvim
        link_agents
        setup_git_accounts
        run_gui_phase
        ;;
    esac
  done

  if [ "$SHELL_CHANGED" = true ]; then
    log_info "Default login shell changed to zsh. Re-login or run: exec zsh -l"
  fi
  log_ok "Completed dotconfig installation tasks."
}

if [ "${DOTCONFIG_INSTALL_SOURCE_ONLY:-0}" != "1" ]; then
  main "$@"
fi
