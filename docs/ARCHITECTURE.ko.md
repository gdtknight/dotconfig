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
    Inst --> Zsh["Zsh (.zshrc, .p10k.zsh) & Tmux / Alacritty / WezTerm"]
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
        Hook->>Guard: DANGEROUS_COMMAND_PATTERNS, is_dangerous_rm(), is_dangerous_chmod() 검사
        Hook->>Guard: SENSITIVE_FILE_PATTERN 및 SECRET_PATTERNS 검사
        alt 보안 정책 위반
            Guard-->>Agent: Exit 1 + JSON decision "deny"
        else 안전한 작업
            Guard-->>Agent: Exit 0 + JSON decision "allow"
        end
    else Event == PostToolUse (파일 쓰기/수정 도구)
        Hook->>Docker: docker run --rm (홈/임시 경로 마운트) <formatter>
        alt Docker 데몬 비활성/미설치
            Hook->>Hook: 로컬 포매터 바이너리로 폴백 (Fallback)
        end
        Hook-->>Agent: Exit 0
    end
```

---

## 3. 계층형 설치 순서 (`./install.sh all`)

전역 기반부터 특화 레이어 순으로 무인 단계를 먼저 끝내고, 대화형 계정 설정을 마지막에 배치.

| 단계 | 함수 / 모듈 | 주요 동작 | 비고 |
| :---: | :--- | :--- | :--- |
| **1** | `install_packages`<br>`install_fonts` | Homebrew/Linuxbrew + `Brewfile` CLI·macOS 앱 + 공용 Nerd Fonts | macOS Cask/CoreText, Linux zip/`fc-cache` |
| **2** | `link_git_base` | `~/.gitconfig`, `~/.gitignore` 심볼릭 링크 | 이후 `git clone` 단계의 전역 규칙 선행 |
| **3** | `link_zsh` | OMZ, `.zshrc`/`.zprofile`/`.p10k.zsh`, Powerlevel10k, Zsh 플러그인 | 전역 `PATH`, 셸 환경 구성 |
| **4** | `link_tmux` | `~/.tmux.conf`, TPM 클론, Tmux 플러그인 9종 | SSH/Linux 포함 GUI 무관 독립 모듈 |
| **5** | `link_terminal` | `Alacritty`(기본값) / `WezTerm` / 건너뛰기 선택·설치·링크 | 미선택 저장소 심볼릭 링크 자동 제거 |
| **6** | `link_nvim` | `~/.config/nvim` 심볼릭 링크 | `LazyVim` 및 커스텀 플러그인 9종 |
| **7** | `link_ide` | VS Code / Antigravity / IntelliJ 링크, 확장 18종, Docker 패치 | `~/goinfre` 쿼터 격리 포함 |
| **8** | `link_agents` | MCP 동기화, 3사 규칙·서브에이전트 13종·스킬·훅 링크, CLI 3종 | `agy`, `claude`, `codex` |
| **9** | `setup_git_accounts` | 멀티 계정 워크스페이스, `ed25519` 키 발급, `includeIf`, `pbcopy` | 1~8단계 완료 후 마지막 대화형 단계 |

---

## 4. 플랫폼별 심볼릭 링크 매핑

| 모듈 | 저장소 원본 | macOS 대상 (`$HOME`) | Ubuntu/Linux 대상 (`$HOME`) | 동작 방식 |
| :--- | :--- | :--- | :--- | :--- |
| **Neovim** | `nvim` | `~/.config/nvim` | `~/.config/nvim` | 디렉터리 링크 (LazyVim, 9개 플러그인) |
| **Zsh** | `zsh/{.zshrc,.zprofile,.p10k.zsh}` | `~/.zshrc`, `~/.zprofile`, `~/.p10k.zsh` | 동일 | 파일 링크 + OMZ/P10k/플러그인 부트스트랩 |
| **Git** | `git/{.gitconfig,.gitignore}` | `~/.gitconfig`, `~/.gitignore`, `~/Projects/<account>/` | 동일 | 파일 링크 + `includeIf` SSH/서명 격리 |
| **Tmux** | `tmux/tmux.conf` | `~/.tmux.conf` | 동일 | 파일 링크 + TPM & 플러그인 9종 동기화 |
| **Terminal & Fonts** | `alacritty`, `wezterm/wezterm.lua` | `~/.config/alacritty` 또는 `~/.wezterm.lua`, `~/Library/Fonts` | 동일 + `~/.config/wezterm/wezterm.lua`, `~/.local/share/fonts` | Alacritty(기본)/WezTerm 택 1 + 1단계 폰트 |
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
* **결정**: `docker/formatter/Dockerfile`(`debian:bookworm-slim`)에 5종 언어를 패키징해 `docker run --rm`으로 격리 실행하고 미가동 시 로컬 바이너리 폴백 적용
* **결과**: OS 무관 동일 포맷 결과 확보 및 호스트 의존성 최소화

### ADR-04: 쿼터 제한 환경 격리(`~/goinfre`) 및 Rootless Linuxbrew 지원
* **배경**: 공용 클러스터 워크스테이션은 홈 디렉터리 NFS 디스크 쿼터가 작고 `sudo` 차단
* **결정**: `~/goinfre` 감지 시 IDE 확장(`link_ide`)과 Linux의 `~/.linuxbrew`·`~/.cache/Homebrew`(`install_packages`)를 심볼릭 링크 격리하고 `Brewfile` macOS 앱을 `if OS.mac?` 블록으로 분리
* **결과**: 개인 macOS와 NFS 쿼터 제한 Linux 클러스터 간 동일 도구 체인 유지
