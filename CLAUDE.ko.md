[English](./CLAUDE.md) | **한국어**

# Dotconfig Repository Agent Guidelines

macOS 및 Linux 환경 설정(Neovim, LLM 에이전트, IDE, 셸, 터미널 도구, 패키지)을 관리하는 중앙 저장소 작업 지침.

---

## 1. 핵심 작업 원칙 (Core Working Principles)

1. **단일 진실 공급원 (Single Source of Truth, SSoT)**:
   - 시스템 대상 경로(`~/.config`, `~/.claude`, `~/.gemini`, `~/.codex`, `~/Library/...`) 직접 수정 금지; 본 저장소(`dotconfig/`) 내 파일 수정 후 `install.sh`로 반영
   - 모든 대상 경로는 `install.sh` 기반 **심볼릭 링크 (Symlink)** 연결 상태이므로 저장소 수정 시 즉시 반영
2. **민감 정보 및 동적 상태 파일 격리 (Sensitive Data Isolation)**:
   - 인증 토큰(`oauth_creds.json`, `auth.json`, `token*`), 세션 히스토리(`history.jsonl`, `*.sqlite*`), 프로세스 락·소켓 파일의 Git 커밋 및 저장소 추가 엄금
   - 에이전트 설정 추가 시 순수 선언적 구성(`settings.json`, `config.json`, `rules/`, `agents/`, `skills/`, `hooks/`)만 관리

---

## 2. 모듈별 관리 규칙 (Module-Specific Rules)

1. **LLM 에이전트 3사 동기화 (`agents/`)**:
   - 공통 지침, 전문 에이전트, 공용 스킬, 공용 MCP 서버 정의는 `agents/shared/`(`INSTRUCTIONS.md`, `rules/`, `agents/*.md`, `skills/<name>/`, `mcp.json`)에 단일 소스로 관리 (`install.sh agents`가 대상 도구 디렉터리로 직접 링크하므로 `agents/shared/` 내부 파일은 영문/국문 분리 금지)
   - 새 서브에이전트 추가 시 `agents/shared/agents/<name>.md`와 `agents/codex/agents/<name>.toml` 1:1 작성 필수
   - 다중 파일 스킬(`graphify`, `llm-wiki` 등)은 `agents/shared/skills/<name>/` 배치 → `install.sh agents`가 Claude(`~/.claude/skills`), Gemini(`~/.gemini/config/skills`), Codex(`~/.codex/skills`) 동시 동기화
   - 공용 MCP 서버 변경 시 시크릿 없는 순수 선언 정의만 `agents/shared/mcp.json`에 반영 후 `./install.sh agents` 실행 (`sync_mcp.py`가 Gemini, Codex, `~/.claude.json` 일괄 갱신)
2. **패키지 관리 (`Brewfile`)**:
   - macOS 전용 GUI 앱(Cask) 및 폰트는 반드시 `if OS.mac?` 블록 내부에 선언해 Ubuntu/Linux(Rootless 포함) 무오류 설치 보장
3. **IDE 및 확장 프로그램 (`ide/`)**:
   - Antigravity IDE 설정(`settings.json`), 키바인딩(`keybindings.json`), 확장 목록(`extensions.txt`) 선언적 관리
   - IDE 내 새 확장 설치 시 `./install.sh --dump-extensions`로 `extensions.txt` 역동기화
4. **셸 및 터미널 도구 (`zsh/`, `alacritty/`, `wezterm/`, `tmux/`)**:
   - Oh My Zsh, Powerlevel10k, Tmux 플러그인(TPM), Nerd Fonts(D2Coding, ComicShannsMono, macOS CoreText 등록 포함)의 `install.sh` 실행 시 자동 부트스트랩 보장

---

## 3. 스크립트 및 문서 무결성 유지 (Script & Documentation Integrity)

1. **스크립트 · 문서 · GitHub Wiki 동시 업데이트**:
   - 모듈, 파일, 템플릿, 패키지 추가/제거 시 `install.sh` 링크 함수와 국문/영문 문서(`README.md`, `README.en.md`, `docs/ARCHITECTURE.md`, `docs/ARCHITECTURE.ko.md`)의 구조 및 매핑을 동일 변경에 함께 최신화
   - `docs/ARCHITECTURE.ko.md`·`docs/ARCHITECTURE.md`는 GitHub Wiki `Architecture.md`·`Architecture-EN.md`의 1:1 로컬 오프라인 미러로 유지
   - `AGENTS.md -> CLAUDE.md` 심볼릭 링크 항상 보존
2. **호환성 및 안전성 보장**:
   - `install.sh`는 macOS 기본 Bash 3.2+ 환경에서 추가 의존성 없이 동작해야 하며 `--dry-run` 시뮬레이션과 자동 백업(`~/.dotconfig_backups`) 유지 필수

---

## 4. 변경 작업 및 검증 절차 (Verification & Git Workflow)

1. **선(先) 검증 후(後) 적용**:
   - 파일 수정 후 반드시 `./install.sh --dry-run <module>` 또는 `./install.sh --dry-run all` 실행으로 구문 오류 및 의도치 않은 덮어쓰기 점검
2. **동작 검증**:
   - 필요 시 `./install.sh <module>` 직접 실행으로 심볼릭 링크 생성 및 CLI 연동 확인
3. **브랜치 전략 및 릴리스 절차 (`main` 보호 / `dev` 통합 / `release/*` 안정화)**:
   - **`main`**: 보호된 릴리스 브랜치 (직접 푸시 금지; `verify` CI 통과 및 `release/*`·`hotfix/*` 출발 PR 머지만 허용, `dev` → `main` 직행 PR은 `ci.yml`에서 차단)
   - **`dev`**: 일상 통합 브랜치. GitHub Issue 등록(`.github/ISSUE_TEMPLATE/`) 후 `dev`에서 작업 브랜치(`feat/<N>-<desc>`, `fix/<N>-<desc>`, `refactor/<N>-<desc>`, `docs/<N>-<desc>`)를 분기해 PR(`Closes #<N>`)로 `dev`에 머지
   - **`dev` PR 머지 후 이슈 종료 규칙**: 저장소 기본 브랜치가 `main`이므로 `dev` 머지 시 `Closes #<N>` 자동 종료 미동작 → `dev` 머지 직후 `gh issue close <N> --reason completed` 명시 실행 (단, `release/*` → `main` Release PR은 머지 시 연관 릴리스 이슈 자동 종료)
   - **릴리스 및 문서 동기화 (`dev` → `release/vX.Y.Z` → `main` → `dev`)**:
     1. `.github/workflows/release-cut.yml`(`workflow_dispatch`) 실행으로 `dev`에서 `release/vX.Y.Z` 분기, 선택적 `vX.Y.Z-rc.1` Pre-release 발행 및 `main` 대상 Draft Release PR 자동 생성
     2. `release/vX.Y.Z`에서 `README.md`, `README.en.md`, `docs/ARCHITECTURE*.md`, GitHub Wiki(`gdtknight/dotconfig.wiki.git`) 최신화 및 안정화 수정 후 Draft PR을 **Ready for review**로 전환해 `verify` CI 검증
     3. `.github/release.yml` 자동 분류를 위해 반드시 **Create a merge commit**으로 `main` 머지 (Squash 금지)
     4. `main` 최신 커밋에 annotated 태그(`git tag -a vX.Y.Z -m "Release vX.Y.Z" && git push origin vX.Y.Z`) 푸시 → `.github/workflows/release.yml`이 Draft Release 생성 → 노트 검수 후 Publish 및 Milestone 종료
     5. `.github/workflows/backmerge.yml`로 자동 생성된 `main` → `dev` Back-merge PR을 **Create a merge commit**으로 머지해 릴리스 변경분 역동기화
4. **Git 커밋 규격**:
   - **Conventional Commits**(`feat:`, `fix:`, `refactor:`, `docs:`, `chore:` 등) 및 **Chris Beams 7원칙**(영문 명령형, 50자 이하 제목, 마침표 생략) 엄격 준수
