[English](./ARCHITECTURE.md) | **한국어**

> GitHub Wiki의 [Architecture](https://github.com/gdtknight/dotconfig/wiki/Architecture) 페이지와 1:1 동기화되는 로컬 오프라인 미러.

# Dotconfig 아키텍처 가이드 (Architecture Guide)

macOS 및 Ubuntu Linux(Rootless 클러스터 포함) 워크스테이션을 위한 단일 진실 공급원(Single Source of Truth, SSoT) 구조, 런타임 워크플로우, 계층형 설치 순서, 플랫폼별 심볼릭 링크 매핑, 아키텍처 결정 기록(ADR) 명세.

---

## 1. 시스템 컨텍스트 (C4 Model)

```mermaid
flowchart TD
    Dev["Developer (macOS / Ubuntu)"]
    Repo["dotconfig Repository (Single Source of Truth)"]
    Inst["install.sh (Bash 3.2+ Orchestrator)"]
    Backup["Backup Store (~/.dotconfig_backups)"]

    Dev -->|"CLI / Web Installer 실행"| Inst
    Repo -->|"Symlink 원본 및 템플릿 제공"| Inst
    Inst -. "충돌 시 스냅샷 백업" .-> Backup

    Inst --> Pkg["Homebrew / Rootless Linuxbrew & Nerd Fonts"]
    Inst --> Git["Multi-Account Git & Scoped SSH"]
    Inst --> Zsh["Zsh (.zshrc, .p10k.zsh) & Tmux / Herdr TUI / WezTerm"]
    Inst --> Nvim["Neovim (LazyVim) & 9개 플러그인"]
    Inst --> Ide["Antigravity IDE / VS Code / IntelliJ (18개 확장)"]
    Inst --> Agents["AI Agents (Claude Code, Gemini CLI, Codex)"]
    Inst --> FmtDocker["Formatter Image (dotconfig-formatter:latest)"]

    Agents -->|"PreToolUse / PostToolUse / Stop"| Hook["Unified Lifecycle Hook (hook.py)"]
    Hook -->|"docker run --rm (또는 Local Fallback)"| FmtDocker
```

---

## 2. 핵심 런타임 워크플로우

### 2.1 멱등적 배포 및 무손실 백업

`install.sh`는 심볼릭 링크 생성·갱신 전 `--dry-run` 시뮬레이션을 지원하며, 기존 파일 충돌 시 타임스탬프 백업 디렉터리로 먼저 이동.

```mermaid
sequenceDiagram
    actor User as 개발자
    participant CLI as install.sh
    participant FS as 대상 파일시스템
    participant BK as 백업 저장소 (~/.dotconfig_backups)

    User->>CLI: ./install.sh [--dry-run] [--force] <module>
    CLI->>FS: 대상 경로(Target Path) 상태 검사
    alt 이미 저장소 원본을 가리키는 심볼릭 링크
        CLI-->>User: 건너뜀 (Idempotent No-Op)
    else 다른 파일/링크 존재
        CLI->>BK: backup_YYYYMMDD_HHMMSS/ 로 기존 파일 백업
        CLI->>FS: ln -sfn <repo_src> <target>
    else 대상 경로 비어 있음
        CLI->>FS: ln -sfn <repo_src> <target>
    end
```

### 2.2 AI 에이전트 생명주기 훅 (`hook.py`)

```mermaid
sequenceDiagram
    actor Agent as AI Agent (Claude / Gemini / Codex)
    participant Hook as hook.py
    participant Guard as Security Guard (PreToolUse)
    participant Docker as dotconfig-formatter:latest

    Agent->>Hook: stdin JSON (toolCall 또는 tool_name/tool_input)
    Hook->>Hook: extract_tool_info(payload) 페이로드 정규화

    alt Event == PreToolUse
        Hook->>Guard: check_dangerous_command(), is_dangerous_rm(), is_dangerous_chmod() 검사
        Hook->>Guard: 심볼릭 링크·파일 본문·SENSITIVE_FILE_PATTERN / SECRET_PATTERNS 검사
        alt 보안 정책 위반 또는 비정상 JSON (Fail-Closed)
            Guard-->>Agent: Exit 2 + JSON decision "deny"
        else 안전한 작업
            Guard-->>Agent: Exit 0 + JSON decision "allow"
        end
    else Event == PostToolUse (파일 쓰기/수정 도구)
        Hook->>Docker: docker run --rm (--network=none, --cap-drop=ALL, 비루트 --user, -v file_dir:/workspace)
        alt Docker 데몬 비활성/미설치 (8s 타임아웃)
            Hook->>Hook: 로컬 포매터 바이너리로 폴백 (4s 타임아웃)
        end
        Hook-->>Agent: Exit 0
    end
```

---

## 3. 계층형 설치 순서 (`./install.sh all`)

CLI·무인 기반 레이어를 먼저 구성하고 대화형 Git 계정 설정 후, 마지막 `run_gui_phase`에서 GUI 환경일 때만 폰트·터미널·IDE를 적용.

| 단계 | 함수 / 모듈 | 주요 동작 | 비고 |
| :---: | :--- | :--- | :--- |
| **1** | `install_packages` | Homebrew(macOS), Ubuntu `sudo`(`apt`+최신 CLI) 또는 Rootless Linuxbrew | `--use-apt` / `--rootless` 수동 지정 가능 |
| **2** | `link_git_base` | `~/.gitconfig`, `~/.gitignore` 심볼릭 링크 | 이후 `git clone` 단계의 전역 규칙 선행 |
| **3** | `link_zsh` | OMZ, `.zshrc`/`.zprofile`/`.p10k.zsh`, Powerlevel10k, Zsh 플러그인 | Ubuntu `sudo` 시 `/etc/shells` 등록 및 `chsh` 전환 |
| **4** | `link_tmux` | `~/.tmux.conf`, TPM 클론, Tmux 플러그인 9종 | OSC 52 클립보드, 비배터리 서버 조건부 숨김 |
| **5** | `link_herdr` | Herdr TUI (`herdr`) 설치 및 `~/.config/herdr/config.toml` 링크 | 파일 단위 심볼릭 링크 (소켓·로그·세션 파일 로컬 격리) |
| **6** | `link_nvim` | `~/.config/nvim` 심볼릭 링크 | `LazyVim` 및 커스텀 플러그인 9종 |
| **7** | `link_agents` | MCP 동기화, 3사 규칙·서브에이전트 13종·스킬·훅 링크, CLI 3종 | `--skip-agents-cli` 지원, CLI 실패 시 계속 진행 |
| **8** | `setup_git_accounts` | 단일/멀티 계정 워크스페이스, `ed25519` 키 발급, `includeIf` | 계정 1 비움 시 건너뛰기, 계정 2 비움 시 단일 모드 |
| **9** | `run_gui_phase`<br>(`fonts`, `terminal`, `ide`) | Nerd Fonts, WezTerm 선택 링크, IDE 설정·확장 18종 | macOS 기본 실행 / Linux GUI 감지 시에만 실행(`--gui`·`--headless`) |

---

## 4. 플랫폼별 심볼릭 링크 매핑

| 모듈 | 저장소 원본 | macOS 대상 (`$HOME`) | Ubuntu/Linux 대상 (`$HOME`) | 동작 방식 |
| :--- | :--- | :--- | :--- | :--- |
| **Neovim** | `nvim` | `~/.config/nvim` | `~/.config/nvim` | 디렉터리 링크 (LazyVim, 9개 플러그인) |
| **Zsh** | `zsh/{.zshrc,.zprofile,.p10k.zsh}` | `~/.zshrc`, `~/.zprofile`, `~/.p10k.zsh` | 동일 | 파일 링크 + OMZ/P10k/플러그인 부트스트랩 |
| **Git** | `git/{.gitconfig,.gitignore}` | `~/.gitconfig`, `~/.gitignore`, `~/Projects/<account>/` | 동일 | 파일 링크 + `includeIf` SSH/서명 격리 |
| **Tmux** | `tmux/tmux.conf` | `~/.tmux.conf` | 동일 | 파일 링크 + TPM & 플러그인 9종 동기화 |
| **Herdr TUI** | `herdr/config.toml` | `~/.config/herdr/config.toml` | 동일 | 파일 링크 + 공식 TUI 스크립트 설치 (`~/.local/bin/herdr`) |
| **Terminal & Fonts** | `wezterm/wezterm.lua` | `~/.wezterm.lua`, `~/Library/Fonts` | 동일 + `~/.config/wezterm/wezterm.lua`, `~/.local/share/fonts` | WezTerm(기본)/건너뛰기 링크 + GUI 단계 폰트 |
| **Claude Code** | `agents/shared/*`, `agents/claude/settings.json` | `~/.claude/{CLAUDE.md,rules,agents,skills/*,hooks,settings.json}` | 동일 | 공용 규칙·서브에이전트·스킬·훅 + CLI |
| **Gemini / AGY** | `agents/shared/*`, `agents/gemini/*` | `~/.gemini/{GEMINI.md,agents}`, `~/.gemini/config/{rules,hooks,mcp_config.json,skills/*}` | 동일 | 공용 규칙·스킬·MCP + `agy` CLI |
| **Codex** | `agents/shared/*`, `agents/codex/*` | `~/.codex/{AGENTS.md,config.toml,rules,agents,hooks,skills/*/SKILL.md}` | 동일 | 공용 규칙·스킬·TOML 래퍼 + CLI |
| **IDE (AGY / Code)** | `ide/antigravity-ide/*` | `~/Library/Application Support/Antigravity IDE/User/*` | `~/.config/Code/User/*` (`~/goinfre` 격리) | 설정 링크, 18종 확장 & Docker 패치 |
| **IntelliJ IDEA** | `ide/intellij/*` | `~/Library/Application Support/JetBrains/IntelliJIdea*/*` | `~/.config/JetBrains/IntelliJIdea*/*` | 키맵(`macOS.xml`), VM 옵션, Properties |

---

## 5. 아키텍처 결정 기록 (ADR)

### ADR-01: GNU Stow / Chezmoi 대신 Bash 3.2+ 단일 오케스트레이터 채택
* **배경**: 초기 macOS(기본 Bash 3.2, 패키지 매니저 없음)와 `sudo` 없는 Linux 클러스터 노드 모두 추가 의존성 없이 즉시 동작 필요
* **결정**: 외부 도구 없는 순수 Bash 3.2+ 스크립트(`install.sh`)로 심볼릭 링크, 백업, `--dry-run`, 부트스트랩 통합 구현
* **결과**: 클린 머신에서 `curl | bash` 1줄만으로 Homebrew 설치 이전부터 부트스트랩 가능. 단, 링크 함수 수동 유지 비용 수반

### ADR-02: 3사 AI 에이전트 단일 진실 공급원 + 훅 페이로드 정규화
* **배경**: Claude Code, Gemini CLI, Codex CLI는 스킬 디렉터리 구조와 Pre/PostToolUse 훅 JSON 키(`toolCall` vs `tool_name` / `tool_input`)가 상이
* **결정**: `agents/shared/`를 단일 원본으로 유지하고 `install.sh agents`가 플랫폼별 경로를 연결하며 `hook.py`의 `extract_tool_info()`로 입력 정규화
* **결과**: 보안 정책, 프롬프트, 포매터 동작을 3사 환경에서 중복 관리 없이 동일하게 강제

### ADR-03: PostToolUse 단발성 Docker 포매터 컨테이너 (`dotconfig-formatter:latest`)
* **배경**: C/C++, Java, Lua, Python, JS/TS 포매터를 호스트에 직접 설치 시 런타임 버전 충돌 및 호스트 오염 발생
* **결정**: `docker/formatter/Dockerfile`(`debian:bookworm-slim`, 패키지 버전·SHA-256 고정, 비루트 `formatter` 사용자)에 5종 언어를 패키징하고 `docker run --rm --network=none --cap-drop=ALL --security-opt=no-new-privileges --user`로 대상 디렉터리(`file_dir:/workspace`)만 단일 마운트해 격리 실행하며, 미가동 시 로컬 바이너리 폴백 적용
* **결과**: OS 무관 동일 포맷 결과 확보, 호스트 홈 디렉터리 노출 차단 및 호스트 의존성 최소화

### ADR-04: Ubuntu `sudo`/`apt` 이원화, Rootless `~/goinfre` 격리 및 Headless 우선 GUI 분기
* **배경**: 클라우드 Ubuntu VM(`sudo` 가능·ARM64/x86_64·기본 `bash`·Headless)에서는 무거운 Linuxbrew가 불필요한 반면, 42 클러스터는 `sudo` 차단 및 홈 디스크 쿼터 제한 존재
* **결정**: `detect_environment()`가 실권한(`id -u`/`sudo -n`/`sudo -v`)과 GUI(`SSH_*`/`WSL`/`DISPLAY`/`WAYLAND_DISPLAY`)를 판별해 `sudo` 환경은 `apt` + GitHub Release 최신 바이너리(`neovim`, `lazygit`, `fzf`, `zoxide`, `eza`, `gh`) + `chsh -s zsh`로, 무권한 환경은 `~/goinfre` 격리형 Rootless Linuxbrew로 분기하며, `all` 실행 시 GUI 모듈을 마지막 `run_gui_phase`에서 조건부 실행
* **결과**: `sudo` 클라우드 VM과 무권한 클러스터, macOS 데스크톱 모두에서 불필요한 컴파일과 Headless 프롬프트 없이 일관된 환경 유지
