#!/usr/bin/env python3
"""
공통 AI 에이전트 라이프사이클 훅 (Claude, Gemini, Codex 공용)
1. PreToolUse: 파괴적 명령어, 민감 파일 접근, API 키 누출 차단
2. PostToolUse: 파일 수정 후 자동 코드 포매터 실행
3. Stop: 장시간 작업 완료 시 macOS 네이티브 알림
"""

from __future__ import annotations

import json
import os
import posixpath
import re
import shlex
import shutil
import subprocess
import sys


# ------------------------------------------------------------------------------
# 1. 차단 규칙 정의 (Guard Rules)
# ------------------------------------------------------------------------------

DOCKER_TIMEOUT_SECONDS = 8
LOCAL_TIMEOUT_SECONDS = 4

# 파괴적 명령어 패턴 (따옴표 불일치 폴백용)
DANGEROUS_COMMAND_PATTERNS = [
    (
        r"git\s+(?:-\S+(?:\s+\S+)?\s+)*push\s+.*(--force\b(?!-with-lease|-if-includes)|-f\b)",
        "강제 푸시(git push --force)는 원격 히스토리를 덮어쓸 수 있어 차단됩니다.",
    ),
    (
        r"git\s+(?:-\S+(?:\s+\S+)?\s+)*reset\s+.*--hard\b",
        "하드 리셋(git reset --hard)은 작업 내용을 영구 유실시킬 수 있어 차단됩니다.",
    ),
    (
        r"git\s+(?:-\S+(?:\s+\S+)?\s+)*clean\s+.*-[a-zA-Z]*f",
        "git clean -f 명령은 추적되지 않는 파일을 강제 삭제하므로 차단됩니다.",
    ),
    (
        r"git\s+(?:-\S+(?:\s+\S+)?\s+)*checkout\s+(?:\.|-f\b|--force\b)",
        "git checkout . / -f 명령은 수정사항을 되돌리므로 차단됩니다.",
    ),
    (r"\bmkfs(\.\w+)?\b", "파일 시스템 포맷(mkfs) 명령은 차단됩니다."),
    (r"\bdd\s+.*\bif=", "dd 저수준 디스크 덮어쓰기 명령은 차단됩니다."),
]

# 시스템 핵심 디렉터리 (전체 삭제 방지용, 정규화 경로 기준)
CRITICAL_SYSTEM_DIRS = {
    "/",
    "/system",
    "/library",
    "/usr",
    "/bin",
    "/sbin",
    "/etc",
    "/var",
    "/dev",
    "/opt",
    "/private",
    "/applications",
    "/home",
    "/users",
    "/root",
    "/boot",
    "/lib",
    "/lib64",
    "/proc",
    "/sys",
}

# 홈 디렉터리 전체 타겟 (리터럴)
CRITICAL_HOME_TARGETS = {
    "~",
    "~/",
    "~/*",
    "$home",
    "$home/",
    "$home/*",
    "${home}",
    "${home}/",
    "${home}/*",
}

_SUDO_ARG_FLAGS = {"-u", "-g", "-C", "-h", "-p", "-r", "-t", "-T", "-U"}
_GIT_ARG_FLAGS = {
    "-C",
    "-c",
    "--git-dir",
    "--work-tree",
    "--namespace",
    "--exec-path",
    "--super-prefix",
}
_CHMOD_777_MODES = {"777", "0777", "a+rwx", "a=rwx", "ugo+rwx", "ugo=rwx"}


def _split_subcommands(cmd: str) -> tuple[list[list[str]], bool]:
    """셸 명령 문자열을 따옴표와 제어 연산자 기준으로 서브커맨드 토큰 리스트로 분리합니다."""
    try:
        lexer = shlex.shlex(cmd, posix=True, punctuation_chars=True)
        lexer.whitespace_split = True
        lexer.whitespace = " \t\r"
        tokens = list(lexer)
        unbalanced = False
    except ValueError:
        sub_cmds = [
            re.split(r"\s+", sub.strip())
            for sub in re.split(r"[;&|\n]+", cmd)
            if sub.strip()
        ]
        return sub_cmds, True

    sub_cmds: list[list[str]] = []
    current: list[str] = []
    separators = {";", "&&", "||", "|", "&", "\n"}
    for tok in tokens:
        if tok in separators:
            if current:
                sub_cmds.append(current)
                current = []
        else:
            current.append(tok)
    if current:
        sub_cmds.append(current)
    return sub_cmds, unbalanced


def _unwrap_sudo(tokens: list[str]) -> list[str]:
    i = 1
    while i < len(tokens):
        arg = tokens[i]
        if arg == "--":
            return tokens[i + 1 :]
        if arg in _SUDO_ARG_FLAGS:
            i += 2
            continue
        if arg.startswith("-"):
            i += 1
            continue
        break
    return tokens[i:]


def _unwrap_env(tokens: list[str]) -> list[list[str]]:
    i = 1
    while i < len(tokens):
        arg = tokens[i]
        if arg == "--":
            i += 1
            break
        if arg in ("-u", "-C"):
            i += 2
            continue
        if arg in ("-S", "--split-string") and i + 1 < len(tokens):
            split_str = tokens[i + 1]
            tail = tokens[i + 2 :]
            subs, _ = _split_subcommands(split_str)
            if subs and tail:
                subs[-1].extend(tail)
            return subs if subs else ([tail] if tail else [])
        if arg.startswith("--split-string="):
            split_str = arg.split("=", 1)[1]
            tail = tokens[i + 1 :]
            subs, _ = _split_subcommands(split_str)
            if subs and tail:
                subs[-1].extend(tail)
            return subs if subs else ([tail] if tail else [])
        if arg.startswith("-"):
            i += 1
            continue
        if "=" in arg and not arg.startswith("="):
            i += 1
            continue
        break
    return [tokens[i:]] if i < len(tokens) else []


def _unwrap_timeout(tokens: list[str]) -> list[str]:
    i = 1
    while i < len(tokens):
        arg = tokens[i]
        if arg == "--":
            i += 1
            break
        if arg in ("-s", "--signal", "-k", "--kill-after"):
            i += 2
            continue
        if arg.startswith("-"):
            i += 1
            continue
        # 첫 번째 비플래그 인자(duration) 건너뛰기
        i += 1
        break
    return tokens[i:]


def _unwrap_nice(tokens: list[str]) -> list[str]:
    i = 1
    while i < len(tokens):
        arg = tokens[i]
        if arg == "--":
            return tokens[i + 1 :]
        if arg == "-n":
            i += 2
            continue
        if arg.startswith("-"):
            i += 1
            continue
        break
    return tokens[i:]


def _unwrap_simple_wrapper(tokens: list[str]) -> list[str]:
    i = 1
    while i < len(tokens) and tokens[i].startswith("-"):
        if tokens[i] == "--":
            i += 1
            break
        i += 1
    return tokens[i:]


def _unwrap_shell_c(tokens: list[str], depth: int) -> list[list[str]] | None:
    base = os.path.basename(tokens[0]).lstrip("\\")
    if base not in ("sh", "bash", "zsh", "dash"):
        return None
    for idx, arg in enumerate(tokens[1:], start=1):
        if arg == "--":
            break
        if arg == "-c" or re.match(r"^-[a-zA-Z]*c$", arg):
            if idx + 1 >= len(tokens):
                break
            inner_subs, _ = _split_subcommands(tokens[idx + 1])
            expanded: list[list[str]] = []
            for sub in inner_subs:
                expanded.extend(_unwrap_command(sub, depth + 1))
            return expanded or [tokens]
    return None


def _unwrap_command(tokens: list[str], depth: int = 0) -> list[list[str]]:
    """sudo/env/nohup/sh -c 등 중첩 실행 래퍼를 재귀적으로 벗겨 실제 명령을 추출합니다."""
    if not tokens:
        return []
    if depth > 5:
        return [tokens]

    cur = list(tokens)
    while cur:
        base = os.path.basename(cur[0]).lstrip("\\")
        if base == "sudo":
            cur = _unwrap_sudo(cur)
        elif base == "env":
            split_subs = _unwrap_env(cur)
            if not split_subs:
                return []
            if len(split_subs) > 1 or split_subs[0] != cur[1:]:
                expanded: list[list[str]] = []
                for sub in split_subs:
                    expanded.extend(_unwrap_command(sub, depth + 1))
                return expanded
            cur = split_subs[0]
        elif base in ("nohup", "time", "exec", "command"):
            cur = _unwrap_simple_wrapper(cur)
        elif base == "nice":
            cur = _unwrap_nice(cur)
        elif base == "timeout":
            cur = _unwrap_timeout(cur)
        else:
            break

    if not cur:
        return []

    shell_expanded = _unwrap_shell_c(cur, depth)
    return shell_expanded if shell_expanded is not None else [cur]


def _normalize_target_path(target: str) -> tuple[str, bool]:
    """삭제/권한 변경 대상 경로를 정규화하고 (정규화경로, 홈디렉터리여부)를 반환합니다."""
    clean = target.strip().strip("\"'`;")
    if not clean:
        return "", False

    lower_clean = clean.lower()
    if lower_clean in CRITICAL_HOME_TARGETS:
        return "~", True

    if clean.endswith("/*"):
        clean = clean[:-2] or "/"

    home_dir = posixpath.normpath(os.path.expanduser("~"))
    home_real = posixpath.normpath(os.path.realpath(home_dir))

    if clean == "~" or clean.startswith("~/"):
        clean = os.path.expanduser(clean)
    elif clean.lower().startswith("$home/"):
        clean = home_dir + "/" + clean[6:]
    elif clean.lower().startswith("${home}/"):
        clean = home_dir + "/" + clean[8:]

    if clean.startswith("/"):
        norm = posixpath.normpath(clean)
    else:
        norm = clean.rstrip("/") or "/"

    is_home = norm in (home_dir, home_real)
    return norm.lower(), is_home


def _extract_rm_targets(rm_args: list[str]) -> tuple[bool, list[str]]:
    has_recursive = False
    targets: list[str] = []
    after_double_dash = False
    for arg in rm_args:
        if not after_double_dash and arg == "--":
            after_double_dash = True
            continue
        if not after_double_dash and arg.startswith("-"):
            if arg == "--recursive" or re.match(r"^-[a-zA-Z]*[rR]", arg):
                has_recursive = True
            continue
        if arg.strip("\"'`;"):
            targets.append(arg)
    return has_recursive, targets


def is_dangerous_rm(cmd: str) -> bool:
    """rm 명령어의 타겟을 정밀 분석하여 루트, 홈, 시스템 주요 디렉터리 전체 삭제만 선별 차단합니다.

    /tmp/..., ~/.cache/..., 프로젝트 내부 서브디렉터리 등 안전한 하위 경로 삭제는 허용합니다.
    """
    sub_cmds, _ = _split_subcommands(cmd)
    for sub in sub_cmds:
        for tokens in _unwrap_command(sub):
            if not tokens:
                continue
            if os.path.basename(tokens[0]).lstrip("\\") != "rm":
                continue

            has_recursive, targets = _extract_rm_targets(tokens[1:])
            if not has_recursive:
                continue

            for target in targets:
                norm, is_home = _normalize_target_path(target)
                if is_home or norm in CRITICAL_SYSTEM_DIRS:
                    return True

    return False


def _parse_chmod_args(args: list[str]) -> tuple[bool, bool, list[str]]:
    has_recursive = False
    has_777 = False
    targets: list[str] = []
    after_double_dash = False

    for arg in args:
        if not after_double_dash and arg == "--":
            after_double_dash = True
            continue
        if not after_double_dash and arg.startswith("-"):
            if arg in ("-R", "-r", "--recursive") or re.match(r"^-[a-zA-Z]*R", arg):
                has_recursive = True
            continue
        if arg in _CHMOD_777_MODES:
            has_777 = True
            continue
        if arg.strip("\"'`;"):
            targets.append(arg)

    return has_recursive, has_777, targets


def is_dangerous_chmod(cmd: str) -> bool:
    """루트, 홈, 시스템 핵심 디렉터리 전체에 chmod -R 777/a+rwx를 부여하는 명령만 선별 차단합니다."""
    sub_cmds, _ = _split_subcommands(cmd)
    for sub in sub_cmds:
        for tokens in _unwrap_command(sub):
            if not tokens or os.path.basename(tokens[0]).lstrip("\\") != "chmod":
                continue
            has_recursive, has_777, targets = _parse_chmod_args(tokens[1:])
            if not (has_recursive and has_777):
                continue
            for target in targets:
                norm, is_home = _normalize_target_path(target)
                if is_home or norm in CRITICAL_SYSTEM_DIRS:
                    return True

    return False


def _extract_git_subcommand(args: list[str]) -> tuple[str, list[str]]:
    i = 0
    while i < len(args):
        arg = args[i]
        if arg in _GIT_ARG_FLAGS:
            i += 2
            continue
        if any(arg.startswith(flag + "=") for flag in _GIT_ARG_FLAGS):
            i += 1
            continue
        if arg.startswith("-"):
            i += 1
            continue
        return arg, args[i + 1 :]
    return "", []


def _check_git_push(sub_args: list[str]) -> str | None:
    positional_count = 0
    after_double_dash = False
    for arg in sub_args:
        if not after_double_dash and arg == "--":
            after_double_dash = True
            continue
        if not after_double_dash and arg.startswith("-"):
            if arg == "--force" or re.match(r"^-[a-zA-Z]*f[a-zA-Z]*$", arg):
                return "강제 푸시(git push --force)는 원격 히스토리를 덮어쓸 수 있어 차단됩니다."
            continue
        positional_count += 1
        if positional_count >= 2 and arg.startswith("+"):
            return "강제 푸시(+refspec)는 원격 히스토리를 덮어쓸 수 있어 차단됩니다."
    return None


def _check_git_clean(sub_args: list[str]) -> str | None:
    for arg in sub_args:
        if arg == "--":
            break
        if arg == "--force" or re.match(r"^-[a-zA-Z]*f", arg):
            return "git clean -f 명령은 추적되지 않는 파일을 강제 삭제하므로 차단됩니다."
    return None


def _check_git_checkout(sub_args: list[str]) -> str | None:
    after_double_dash = False
    for arg in sub_args:
        if not after_double_dash and arg == "--":
            after_double_dash = True
            continue
        if not after_double_dash and (
            arg == "--force" or re.match(r"^-[a-zA-Z]*f", arg)
        ):
            return "git checkout -f 명령은 수정사항을 되돌리므로 차단됩니다."
        if arg == ".":
            return "git checkout . 명령은 수정사항을 되돌리므로 차단됩니다."
    return None


def _check_git_command(args: list[str]) -> str | None:
    subcmd, sub_args = _extract_git_subcommand(args)
    if subcmd == "push":
        return _check_git_push(sub_args)
    if subcmd == "reset":
        if "--hard" in sub_args:
            return "하드 리셋(git reset --hard)은 작업 내용을 영구 유실시킬 수 있어 차단됩니다."
        return None
    if subcmd == "clean":
        return _check_git_clean(sub_args)
    if subcmd == "checkout":
        return _check_git_checkout(sub_args)
    return None


def check_dangerous_command(cmd: str) -> str | None:
    """파괴적 git/mkfs/dd 명령어를 언래핑된 토큰 기준으로 검사해 차단 사유를 반환합니다."""
    sub_cmds, unbalanced = _split_subcommands(cmd)
    for sub in sub_cmds:
        for tokens in _unwrap_command(sub):
            if not tokens:
                continue
            base = os.path.basename(tokens[0]).lstrip("\\").lower()
            if base == "git":
                reason = _check_git_command(tokens[1:])
                if reason:
                    return reason
            elif base == "mkfs" or base.startswith("mkfs."):
                return "파일 시스템 포맷(mkfs) 명령은 차단됩니다."
            elif base == "dd" and any(
                arg.startswith("if=") or arg.startswith("of=/dev/")
                for arg in tokens[1:]
            ):
                return "dd 저수준 디스크 덮어쓰기 명령은 차단됩니다."

    if unbalanced:
        for pattern, msg in DANGEROUS_COMMAND_PATTERNS:
            if re.search(pattern, cmd, re.IGNORECASE):
                return msg

    return None


# 민감 파일 패턴 (example, sample, template 은 허용)
SENSITIVE_FILE_PATTERN = re.compile(
    r"(^|/)(?!\.(?:env|netrc|npmrc)\.(?:example|sample|template)$)"
    r"(\.env(\..+)?|git-accounts\.env"
    r"|id_(?:rsa|ed25519|ecdsa|dsa)(?:[._-][a-zA-Z0-9._-]+)?"
    r"|.*\.pem|.*\.key|credentials\.json|oauth_creds\.json|auth\.json"
    r"|\.(?:netrc|npmrc)(\..+)?)$",
    re.IGNORECASE,
)

# API 키 및 시크릿 토큰 패턴
SECRET_PATTERNS = [
    (re.compile(r"gh[opusr]_[a-zA-Z0-9]{36}"), "GitHub Token"),
    (re.compile(r"github_pat_[a-zA-Z0-9_]{82}"), "GitHub Fine-Grained Token"),
    (re.compile(r"sk-ant-[a-zA-Z0-9_-]{20,}"), "Anthropic API Key"),
    (re.compile(r"sk-(?:proj|svcacct)-[a-zA-Z0-9_-]{20,}"), "OpenAI Project/Service Key"),
    (re.compile(r"sk-[a-zA-Z0-9]{48}"), "OpenAI API Key"),
    (re.compile(r"AIzaSy[a-zA-Z0-9_-]{33}"), "Google API Key"),
    (re.compile(r"AKIA[0-9A-Z]{16}"), "AWS Access Key"),
    (re.compile(r"xox[baprs]-[0-9a-zA-Z]{10,48}"), "Slack Token"),
]


# ------------------------------------------------------------------------------
# 2. 페이로드 파서 (Claude / Gemini / Codex 공통)
# ------------------------------------------------------------------------------


def parse_input() -> tuple[dict | None, str | None]:
    """stdin에서 JSON을 읽어 (payload, error_msg)를 반환합니다."""
    try:
        raw = sys.stdin.read()
        if not raw.strip():
            return {}, None
        data = json.loads(raw)
        if not isinstance(data, dict):
            return None, "payload must be a JSON object"
        return data, None
    except Exception as exc:
        return None, str(exc)


def extract_tool_info(payload: dict) -> tuple[str, dict]:
    """플랫폼별 페이로드 차이를 흡수하여 (tool_name, args) 추출"""
    # Gemini / Antigravity 포맷
    if "toolCall" in payload:
        tc = payload.get("toolCall")
        if not isinstance(tc, dict):
            return "", {}
        args = tc.get("args")
        return str(tc.get("name") or ""), args if isinstance(args, dict) else {}

    # Claude / Codex 포맷
    tool_name = payload.get("tool_name") or payload.get("name") or ""
    tool_args = (
        payload.get("tool_input") or payload.get("args") or payload.get("input") or {}
    )
    if not isinstance(tool_args, dict):
        tool_args = {}
    return str(tool_name), tool_args


# ------------------------------------------------------------------------------
# 3. PreToolUse 핸들러 (차단 가드 & 시크릿 검사)
# ------------------------------------------------------------------------------


def _is_sensitive_path(candidate: str) -> bool:
    stripped = candidate.strip("\"'")
    if not stripped:
        return False
    checks = [stripped, os.path.basename(stripped)]
    expanded = os.path.expanduser(stripped)
    if os.path.isabs(expanded) or os.path.exists(expanded) or os.path.islink(expanded):
        checks.append(os.path.realpath(expanded))
    return any(SENSITIVE_FILE_PATTERN.search(item) for item in checks if item)


def _iter_write_contents(tool_args: dict):
    for key in ("Content", "content", "Replacement", "new_string", "new_str"):
        val = tool_args.get(key)
        if isinstance(val, str) and val:
            yield val

    for edits_key in ("Edits", "edits"):
        edits = tool_args.get(edits_key)
        if isinstance(edits, list):
            for item in edits:
                if isinstance(item, dict):
                    for key in ("Replacement", "new_string", "new_str"):
                        val = item.get(key)
                        if isinstance(val, str) and val:
                            yield val


def _collect_command_tokens(cmd: str) -> list[str]:
    sub_cmds, _ = _split_subcommands(cmd)
    if not sub_cmds:
        return re.split(r"\s+", cmd)
    collected: list[str] = []
    for sub in sub_cmds:
        collected.extend(sub)
        for unwrapped in _unwrap_command(sub):
            collected.extend(unwrapped)
    return collected


def _check_command_tool(cmd: str) -> None:
    danger_reason = check_dangerous_command(cmd)
    if danger_reason:
        deny(f"위험한 명령어 차단: {danger_reason} (명령: '{cmd[:80]}...')")

    if is_dangerous_rm(cmd):
        deny(
            f"위험한 명령어 차단: 루트(/), 홈(~), 또는 시스템 핵심 디렉터리 전체 삭제 명령은 차단됩니다. (명령: '{cmd[:80]}...')"
        )

    if is_dangerous_chmod(cmd):
        deny(
            f"위험한 명령어 차단: 루트(/), 홈(~), 또는 시스템 핵심 디렉터리 전체에 777 권한 부여는 보안상 차단됩니다. (명령: '{cmd[:80]}...')"
        )

    for token in _collect_command_tokens(cmd):
        for part in re.split(r"[\s=:<>\(\)\"',;]+", token):
            if part and _is_sensitive_path(part):
                deny(f"민감한 시크릿 파일 직접 접근 차단: '{part}'")

    for pattern, secret_type in SECRET_PATTERNS:
        if pattern.search(cmd):
            deny(f"명령어 내 민감 정보({secret_type}) 노출 차단")


def _check_file_path_tool(file_path: str) -> None:
    norm_path = os.path.basename(file_path.strip("\"'"))
    if _is_sensitive_path(file_path):
        deny(
            f"민감한 시크릿 파일({norm_path or file_path}) 접근 또는 수정 시도가 차단되었습니다."
        )


def _check_write_contents(tool_args: dict) -> None:
    for content in _iter_write_contents(tool_args):
        for pattern, secret_type in SECRET_PATTERNS:
            if pattern.search(content):
                deny(f"파일 작성 내용 내 민감 정보({secret_type}) 하드코딩 차단")


def handle_pre_tool():
    payload, parse_error = parse_input()
    if parse_error or payload is None:
        deny(f"훅 입력 JSON 파싱 실패로 안전상 차단되었습니다: {parse_error}")

    _, tool_args = extract_tool_info(payload)

    cmd = (
        tool_args.get("CommandLine")
        or tool_args.get("command")
        or tool_args.get("cmd")
        or ""
    )
    if isinstance(cmd, str) and cmd:
        _check_command_tool(cmd)

    file_path = (
        tool_args.get("Path")
        or tool_args.get("path")
        or tool_args.get("file_path")
        or tool_args.get("file")
        or ""
    )
    if isinstance(file_path, str) and file_path:
        _check_file_path_tool(file_path)

    _check_write_contents(tool_args)
    allow()


def deny(reason: str):
    """차단 응답 출력 및 종료 (exit 2: Claude Code / Gemini / AGY 공통 차단 코드)"""
    sys.stderr.write(f"\n[Security Guard] {reason}\n")
    print(json.dumps({"decision": "deny", "reason": reason}))
    sys.exit(2)


def allow():
    """허용 응답 출력 및 종료"""
    print(json.dumps({"decision": "allow"}))
    sys.exit(0)


# ------------------------------------------------------------------------------
# 4. PostToolUse 핸들러 (단발성 Docker 컨테이너 기반 코드 포매터 실행)
# ------------------------------------------------------------------------------

DOCKER_IMAGE = "dotconfig-formatter:latest"

# 지원 언어 확장자별 포매터 및 실행 명령어
FORMATTER_COMMANDS = {
    # JS / TS / JSON / Markdown / CSS / SCSS -> Prettier
    ".js": ["prettier", "--write"],
    ".jsx": ["prettier", "--write"],
    ".ts": ["prettier", "--write"],
    ".tsx": ["prettier", "--write"],
    ".json": ["prettier", "--write"],
    ".md": ["prettier", "--write"],
    ".css": ["prettier", "--write"],
    ".scss": ["prettier", "--write"],
    # Python -> ruff
    ".py": ["ruff", "format"],
    # C / C++ -> clang-format
    ".c": ["clang-format", "-i"],
    ".cpp": ["clang-format", "-i"],
    ".cc": ["clang-format", "-i"],
    ".h": ["clang-format", "-i"],
    ".hpp": ["clang-format", "-i"],
    # Lua -> stylua
    ".lua": ["stylua"],
    # Java -> google-java-format
    ".java": ["google-java-format", "--replace"],
}


def handle_post_tool():
    payload, parse_error = parse_input()
    if parse_error or payload is None:
        print(json.dumps({}))
        sys.exit(0)
    tool_name, tool_args = extract_tool_info(payload)

    # 파일 생성/수정 도구인 경우에만 포매터 실행
    write_tools = {"write_file", "edit_file", "Write", "Edit", "str_replace_editor"}
    if tool_name not in write_tools:
        print(json.dumps({}))
        sys.exit(0)

    file_path = (
        tool_args.get("Path")
        or tool_args.get("path")
        or tool_args.get("file_path")
        or ""
    )
    if not isinstance(file_path, str) or not file_path or not os.path.isfile(file_path):
        print(json.dumps({}))
        sys.exit(0)

    format_file(file_path)
    print(json.dumps({}))
    sys.exit(0)


def _build_docker_format_cmd(
    docker_bin: str, file_dir: str, file_name: str, cmd_prefix: list[str]
) -> list[str]:
    container_target = f"/workspace/{file_name}"
    docker_cmd = [
        docker_bin,
        "run",
        "--rm",
        "--network=none",
        "--cap-drop=ALL",
        "--security-opt=no-new-privileges",
    ]
    if hasattr(os, "getuid") and hasattr(os, "getgid"):
        docker_cmd.extend(["--user", f"{os.getuid()}:{os.getgid()}"])
    docker_cmd.extend(
        [
            "-e",
            "HOME=/tmp",
            "-v",
            f"{file_dir}:/workspace",
            "-w",
            "/workspace",
            DOCKER_IMAGE,
        ]
    )
    target_args = (
        [container_target]
        if cmd_prefix[0] == "google-java-format"
        else ["--", container_target]
    )
    docker_cmd.extend(cmd_prefix + target_args)
    return docker_cmd


def _run_local_formatter(abs_path: str, ext: str, cmd_prefix: list[str]) -> None:
    local_tool = cmd_prefix[0]
    local_bin = shutil.which(local_tool)
    if local_bin:
        target_args = (
            [abs_path] if local_tool == "google-java-format" else ["--", abs_path]
        )
        local_cmd = [local_bin] + cmd_prefix[1:] + target_args
        subprocess.run(
            local_cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=LOCAL_TIMEOUT_SECONDS,
        )
        return
    if ext == ".py":
        black_bin = shutil.which("black")
        if black_bin:
            subprocess.run(
                [black_bin, "-q", "--", abs_path],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=LOCAL_TIMEOUT_SECONDS,
            )


def format_file(file_path: str):
    """단발성 Docker 컨테이너(docker run --rm) 기반 포매터 실행 (실패 시 로컬 폴백)"""
    # Obsidian Excalidraw(.excalidraw.md)는 %% 주석·JSON 블록이 Prettier에 의해 손상되므로 자동 포매팅 제외
    lower_path = file_path.lower()
    if lower_path.endswith(".excalidraw.md") or lower_path.endswith(".excalidraw"):
        return

    ext = os.path.splitext(file_path)[1].lower()
    cmd_prefix = FORMATTER_COMMANDS.get(ext)
    if not cmd_prefix:
        return

    # 심볼릭 링크 해석을 포함한 정규 절대 경로 (단일 상위 디렉터리만 /workspace에 마운트)
    abs_path = os.path.realpath(os.path.abspath(file_path))
    if not os.path.isfile(abs_path):
        return
    file_dir = os.path.dirname(abs_path)
    file_name = os.path.basename(abs_path)
    if os.path.commonpath([file_dir, abs_path]) != file_dir:
        return

    # 1) Docker 단발성 컨테이너 실행 시도 (무네트워크·최소권한·비루트·단일 디렉터리 마운트)
    docker_bin = shutil.which("docker")
    if docker_bin:
        try:
            docker_cmd = _build_docker_format_cmd(
                docker_bin, file_dir, file_name, cmd_prefix
            )
            res = subprocess.run(
                docker_cmd,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=DOCKER_TIMEOUT_SECONDS,
            )
            if res.returncode == 0:
                return
        except Exception:
            pass

    # 2) Docker 미가동 또는 실패 시 로컬 포매터 폴백
    try:
        _run_local_formatter(abs_path, ext, cmd_prefix)
    except Exception:
        pass


# ------------------------------------------------------------------------------
# 5. Stop 핸들러 (macOS 네이티브 알림)
# ------------------------------------------------------------------------------


def get_target_app():
    """알림 클릭 시 포커스할 대상 애플리케이션 및 번들 ID를 감지합니다."""
    # 1. Antigravity 환경 감지
    if "ANTIGRAVITY_AGENT" in os.environ or "ANTIGRAVITY_APP_DATA_DIR" in os.environ:
        return "Antigravity IDE", "com.google.antigravity-ide"

    # 2. WezTerm 환경 감지
    if "WEZTERM_EXECUTABLE" in os.environ:
        return "WezTerm", "com.github.wez.wezterm"

    # 3. Alacritty 환경 감지
    if "ALACRITTY_LOG" in os.environ or "ALACRITTY_SOCKET" in os.environ:
        return "Alacritty", "org.alacritty"

    # 4. 기타 터미널 및 VS Code 감지
    term_prog = os.environ.get("TERM_PROGRAM", "").lower()
    if "vscode" in term_prog:
        return "Antigravity IDE", "com.google.antigravity-ide"
    elif "iterm" in term_prog:
        return "iTerm2", "com.googlecode.iterm2"
    elif "apple_terminal" in term_prog:
        return "Terminal", "com.apple.Terminal"

    # 5. 기본값: Antigravity IDE
    return "Antigravity IDE", "com.google.antigravity-ide"


def handle_stop():
    # macOS 환경 알림 전송
    if sys.platform == "darwin":
        try:
            msg = "에이전트 작업이 완료되었습니다."
            title = "AI Agent"
            app_name, bundle_id = get_target_app()

            # 1. terminal-notifier 우선 시도 (클릭 시 해당 앱 활성화)
            notified = False
            if shutil.which("terminal-notifier"):
                res = subprocess.run(
                    [
                        "terminal-notifier",
                        "-title",
                        title,
                        "-message",
                        msg,
                        "-sound",
                        "Glass",
                        "-activate",
                        bundle_id,
                        "-group",
                        "ai-agent-stop",
                    ],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=3,
                )
                if res.returncode == 0:
                    notified = True

            # 2. terminal-notifier 실패/미설치 시 AppleScript tell application 폴백
            # (발신자 앱을 Antigravity IDE/WezTerm 등으로 귀속시켜 클릭 시 스크립트 편집기 대신 해당 창 활성화)
            if not notified:
                script = (
                    f'tell application "{app_name}" to display notification "{msg}" '
                    f'with title "{title}" sound name "Glass"'
                )
                subprocess.run(
                    ["osascript", "-e", script],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=3,
                )
        except Exception:
            pass

    print(json.dumps({}))
    sys.exit(0)


# ------------------------------------------------------------------------------
# 메인 엔트리포인트
# ------------------------------------------------------------------------------


def main():
    if len(sys.argv) < 2:
        print(json.dumps({}))
        sys.exit(0)

    action = sys.argv[1].lower()
    if action in {"pre-tool", "pretooluse", "pre_tool"}:
        handle_pre_tool()
    elif action in {"post-tool", "posttooluse", "post_tool"}:
        handle_post_tool()
    elif action in {"stop", "session-end", "sessionend"}:
        handle_stop()
    else:
        print(json.dumps({}))
        sys.exit(0)


if __name__ == "__main__":
    main()
