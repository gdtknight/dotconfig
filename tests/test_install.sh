#!/usr/bin/env bash
# ==============================================================================
# Bash 3.2+ unit tests for install.sh helpers (offline, zero side effects)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

DOTCONFIG_INSTALL_SOURCE_ONLY=1
export DOTCONFIG_INSTALL_SOURCE_ONLY
# shellcheck source=../install.sh
. "${REPO_ROOT}/install.sh"

TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/dotconfig_test_XXXXXX")"
trap 'rm -rf "$TEST_TMP"' EXIT

PASS_COUNT=0
FAIL_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  echo "FAIL: $*" >&2
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"
  if [ "$expected" = "$actual" ]; then
    pass
  else
    fail "${label} (expected='${expected}', actual='${actual}')"
  fi
}

assert_ok() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    pass
  else
    fail "${label} (expected exit 0)"
  fi
}

assert_fail() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    fail "${label} (expected non-zero exit)"
  else
    pass
  fi
}

# 1. detect_arch_pair
ARCH="x86_64";  assert_eq "amd64 x86_64" "$(detect_arch_pair)" "arch x86_64"
ARCH="amd64";   assert_eq "amd64 x86_64" "$(detect_arch_pair)" "arch amd64"
ARCH="aarch64"; assert_eq "arm64 aarch64" "$(detect_arch_pair)" "arch aarch64"
ARCH="arm64";   assert_eq "arm64 aarch64" "$(detect_arch_pair)" "arch arm64"
# shellcheck disable=SC2034
ARCH="riscv64"; assert_eq "riscv64 riscv64" "$(detect_arch_pair)" "arch riscv64"

# 2. version_ge
assert_ok   "version_ge 0.10.4 >= 0.10"      version_ge "0.10.4" "0.10"
assert_ok   "version_ge v0.10.0-dev >= 0.10" version_ge "v0.10.0-dev" "0.10"
assert_ok   "version_ge 0.10 >= 0.10"        version_ge "0.10" "0.10"
assert_fail "version_ge 0.9.9 < 0.10"        version_ge "0.9.9" "0.10"
assert_ok   "version_ge 0.48.0 >= 0.48"      version_ge "0.48.0" "0.48"
assert_fail "version_ge 0.47.9 < 0.48"       version_ge "0.47.9" "0.48"
assert_ok   "version_ge 1.0 >= 0.99.9"       version_ge "1.0" "0.99.9"

# 3. is_valid_git_username
for u in personal yong-dev user_1.0 a1; do
  assert_ok "valid git username '$u'" is_valid_git_username "$u"
done
for u in "" "../evil" "a/b" "-flag" "foo bar" '$(id)' "a..b" ".hidden"; do
  assert_fail "invalid git username '$u'" is_valid_git_username "$u"
done

# 4. is_valid_release_tag
for t in v0.10.4 0.58.0 v2.106.1; do
  assert_ok "valid release tag '$t'" is_valid_release_tag "$t"
done
for t in "" "." ".." "../x" 'v1$(id)' "v1.0?a=b"; do
  assert_fail "invalid release tag '$t'" is_valid_release_tag "$t"
done

# 5. format_sh_single_quoted & load_git_accounts_env (non-executing)
for sample in "plain" "Hong Gildong" "O'Reilly" 'a$(touch '"${TEST_TMP}"'/pwn)b' 'x`id`y'; do
  quoted="$(format_sh_single_quoted "$sample")"
  eval "roundtrip=${quoted}"
  # shellcheck disable=SC2154
  assert_eq "$sample" "$roundtrip" "format_sh_single_quoted roundtrip"
done
if [ -e "${TEST_TMP}/pwn" ]; then
  fail "format_sh_single_quoted executed injected command"
else
  pass
fi

ENV_SAMPLE="${TEST_TMP}/git-accounts.env"
cat > "$ENV_SAMPLE" << EOF
# comment
ACCOUNT1_USER=$(format_sh_single_quoted "gdtknight")
ACCOUNT1_NAME=$(format_sh_single_quoted "O'Reilly")
ACCOUNT1_EMAIL=$(format_sh_single_quoted 'a$(touch '"${TEST_TMP}"'/pwn_env)@example.com')
ACCOUNT2_USER=$(format_sh_single_quoted "work")
ACCOUNT2_NAME=$(format_sh_single_quoted 'Work `id` User')
export ACCOUNT2_EMAIL=$(format_sh_single_quoted "work@example.com")
IGNORED_VAR=$(format_sh_single_quoted "should_ignore")
EOF
load_git_accounts_env "$ENV_SAMPLE"
assert_eq "gdtknight" "$ACCOUNT1_USER" "load_git_accounts_env user1"
assert_eq "O'Reilly" "$ACCOUNT1_NAME" "load_git_accounts_env single quote unescape"
assert_eq 'a$(touch '"${TEST_TMP}"'/pwn_env)@example.com' "$ACCOUNT1_EMAIL" "load_git_accounts_env command sub literal"
assert_eq 'Work `id` User' "$ACCOUNT2_NAME" "load_git_accounts_env backtick literal"
assert_eq "work@example.com" "$ACCOUNT2_EMAIL" "load_git_accounts_env export prefix"
if [ -e "${TEST_TMP}/pwn_env" ]; then
  fail "load_git_accounts_env executed injected command"
else
  pass
fi

# 6. modules_need_sudo
MODULES=()
assert_fail "modules_need_sudo empty array" modules_need_sudo
for m in all packages brew zsh; do
  MODULES=("$m")
  assert_ok "modules_need_sudo '$m'" modules_need_sudo
done
for m in nvim tmux git agents fonts; do
  # shellcheck disable=SC2034
  MODULES=("$m")
  assert_fail "modules_need_sudo '$m' false" modules_need_sudo
done

# 7. normalize_terminal_choice
assert_eq "alacritty" "$(normalize_terminal_choice "alacritty")" "terminal alacritty"
assert_eq "alacritty" "$(normalize_terminal_choice "ALACRITTY")" "terminal ALACRITTY"
assert_eq "wezterm"   "$(normalize_terminal_choice "WezTerm")"   "terminal WezTerm"
assert_eq "none"      "$(normalize_terminal_choice "none")"      "terminal none"
assert_eq "none"      "$(normalize_terminal_choice "skip")"      "terminal skip"
assert_fail "terminal kitty invalid" normalize_terminal_choice "kitty"

# 8. validate_git_accounts
ACCOUNT1_USER="gdtknight"; ACCOUNT1_NAME="Yoshin"; ACCOUNT1_EMAIL="a@example.com"
ACCOUNT2_USER="work"; ACCOUNT2_NAME="Work"; ACCOUNT2_EMAIL="b@example.com"
assert_ok "validate_git_accounts dual" validate_git_accounts "test.env"
assert_eq "work" "$ACCOUNT2_USER" "dual preserves account 2"
assert_eq "b@example.com" "$ACCOUNT2_EMAIL" "dual preserves account 2 email"

ACCOUNT1_USER="gdtknight"; ACCOUNT1_NAME="Yoshin"; ACCOUNT1_EMAIL="a@example.com"
ACCOUNT2_USER=""; ACCOUNT2_NAME=""; ACCOUNT2_EMAIL=""
assert_ok "validate_git_accounts single" validate_git_accounts "test.env"

ACCOUNT1_USER="gdtknight"; ACCOUNT1_NAME=""; ACCOUNT1_EMAIL="a@example.com"
assert_fail "validate_git_accounts missing name" validate_git_accounts "test.env"

ACCOUNT1_USER="../bad"; ACCOUNT1_NAME="Yoshin"; ACCOUNT1_EMAIL="a@example.com"
assert_fail "validate_git_accounts bad user1" validate_git_accounts "test.env"

ACCOUNT1_USER="gdtknight"; ACCOUNT1_NAME="Yoshin"; ACCOUNT1_EMAIL="a@example.com"
ACCOUNT2_USER="../bad"; ACCOUNT2_NAME="Work"; ACCOUNT2_EMAIL="b@example.com"
assert_ok "validate_git_accounts bad user2 demotes" validate_git_accounts "test.env"
assert_eq "" "$ACCOUNT2_USER" "bad user2 cleared"

ACCOUNT1_USER="gdtknight"; ACCOUNT1_NAME="Yoshin"; ACCOUNT1_EMAIL="a@example.com"
ACCOUNT2_USER="work"; ACCOUNT2_NAME=""; ACCOUNT2_EMAIL="b@example.com"
assert_ok "validate_git_accounts incomplete user2 demotes" validate_git_accounts "test.env"
assert_eq "" "$ACCOUNT2_USER" "incomplete user2 cleared"

# 9. compute_sha256 & extract_sha256_from_manifest
SAMPLE_ARCHIVE="${TEST_TMP}/tool_1.0.0_linux_amd64.tar.gz"
printf 'dotconfig-sample-payload\n' > "$SAMPLE_ARCHIVE"
ACTUAL_HASH="$(compute_sha256 "$SAMPLE_ARCHIVE" | tr '[:upper:]' '[:lower:]')"
ACTUAL_UPPER="$(printf '%s' "$ACTUAL_HASH" | tr '[:lower:]' '[:upper:]')"
MANIFEST_FILE="${TEST_TMP}/checksums.txt"
cat > "$MANIFEST_FILE" << EOF
deadbeef  not-a-valid-sha256.tar.gz
${ACTUAL_UPPER}  *./dist/tool_1.0.0_linux_amd64.tar.gz
0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  other.tar.gz
EOF
assert_eq "$ACTUAL_HASH" "$(extract_sha256_from_manifest "$MANIFEST_FILE" "tool_1.0.0_linux_amd64.tar.gz")" "extract manifest normalized"
assert_eq "" "$(extract_sha256_from_manifest "$MANIFEST_FILE" "missing.tar.gz")" "extract manifest missing"

# 10. verify_github_release_archive (offline via file:// manifest + stubbed API)
extract_sha256_from_github_api() { return 1; }

assert_ok "verify valid archive via manifest" \
  verify_github_release_archive "$SAMPLE_ARCHIVE" "owner/repo" "v1.0.0" "tool_1.0.0_linux_amd64.tar.gz" "file://${MANIFEST_FILE}"

TAMPERED_ARCHIVE="${TEST_TMP}/tampered.tar.gz"
printf 'tampered-payload\n' > "$TAMPERED_ARCHIVE"
assert_fail "verify tampered archive fails" \
  verify_github_release_archive "$TAMPERED_ARCHIVE" "owner/repo" "v1.0.0" "tool_1.0.0_linux_amd64.tar.gz" "file://${MANIFEST_FILE}"

run_verify_with_require() {
  DOTCONFIG_REQUIRE_CHECKSUM="$1" verify_github_release_archive "$2" "$3" "$4" "$5" "$6"
}

assert_fail "missing checksum fails by default (fail-closed)" \
  verify_github_release_archive "$SAMPLE_ARCHIVE" "owner/repo" "v1.0.0" "missing.tar.gz" "file://${MANIFEST_FILE}"
assert_ok "missing checksum allowed when DOTCONFIG_REQUIRE_CHECKSUM=0" \
  run_verify_with_require 0 "$SAMPLE_ARCHIVE" "owner/repo" "v1.0.0" "missing.tar.gz" "file://${MANIFEST_FILE}"
assert_fail "missing checksum fails when DOTCONFIG_REQUIRE_CHECKSUM=1" \
  run_verify_with_require 1 "$SAMPLE_ARCHIVE" "owner/repo" "v1.0.0" "missing.tar.gz" "file://${MANIFEST_FILE}"

# 11. has_control_chars in validate_git_accounts
ACCOUNT1_USER="gdtknight"; ACCOUNT1_NAME=$'Bad\nName'; ACCOUNT1_EMAIL="a@example.com"
ACCOUNT2_USER=""; ACCOUNT2_NAME=""; ACCOUNT2_EMAIL=""
assert_fail "validate_git_accounts rejects newline in name1" validate_git_accounts "test.env"

echo "Unit test summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
[ "$FAIL_COUNT" -eq 0 ]
