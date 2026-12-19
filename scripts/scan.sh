#!/usr/bin/env bash
# Secret and personal-data scan. Run before every commit and before publishing.
#
# Usage: scripts/scan.sh [DIR]          (default: the repository root)
#
# Uses gitleaks when it is installed, and always runs the pattern scan below.
# Put your own private words (real names, project names, chat ids, hostnames), one
# extended regex per line, into .scan-denylist in the repository root. That file is
# git-ignored on purpose: the list itself is personal data.
#
# Exit code: 0 = clean, 1 = findings.

set -uo pipefail

ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
cd "$ROOT" || exit 2
SELF="scripts/scan.sh"
findings=0

# Files to scan: everything except git internals and the scanner's own inputs.
files() {
  find . -type f \
    -not -path './.git/*' -not -name '.scan-denylist' -not -name '.DS_Store' \
    -not -path './.venv/*' -not -path '*/node_modules/*' -print0
}

check() { # check NAME REGEX [ALLOW_REGEX]
  local name="$1" regex="$2" allow="${3:-}" out
  out="$(files | xargs -0 grep -nIE -- "$regex" 2>/dev/null | grep -v "^./$SELF:" || true)"
  if [ -n "$allow" ] && [ -n "$out" ]; then
    out="$(printf '%s\n' "$out" | grep -vE -- "$allow" || true)"
  fi
  if [ -n "$out" ]; then
    printf 'FAIL  %s\n' "$name"
    printf '%s\n' "$out" | sed 's/^/      /'
    findings=$((findings + 1))
  else
    printf 'ok    %s\n' "$name"
  fi
}

echo "Scanning $ROOT"

if command -v gitleaks >/dev/null 2>&1; then
  if gitleaks detect --source . --no-banner --redact >/dev/null 2>&1; then
    echo "ok    gitleaks"
  else
    echo "FAIL  gitleaks (run: gitleaks detect --source . --redact -v)"
    findings=$((findings + 1))
  fi
else
  echo "skip  gitleaks (not installed)"
fi

check "API keys (sk-, xox, ghp_, github_pat_, AKIA, AIza)" \
  '(sk-[A-Za-z0-9_-]{20,}|xox[abposr]-[A-Za-z0-9-]{10,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{30,})'
check "Telegram bot tokens" \
  '(bot)?[0-9]{8,10}:AA[A-Za-z0-9_-]{30,}'
check "private keys" \
  'BEGIN [A-Z ]*PRIVATE KEY'
check "email addresses" \
  '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' \
  '(noreply@|@example\.(com|org)|@claude-plugins-official|git@github\.com)'
check "phone numbers" \
  '(^|[^0-9A-Za-z.:/_-])\+?[0-9]{1,3}[ (-]{1,2}[0-9]{3}[ )-]{1,2}[0-9]{3}[ -]?[0-9]{2}[ -]?[0-9]{2}($|[^0-9])'
check "long numeric ids (chat ids, account ids)" \
  '(^|[^0-9A-Za-z._-])[0-9]{9,}($|[^0-9A-Za-z._-])' \
  '(123456789|000000)'
check "home directory paths" \
  '(/Users/|/home/)[A-Za-z0-9._-]+' \
  '(/Users/\||/home/\)\[)'
check "session or object UUIDs" \
  '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'

if [ -f .scan-denylist ]; then
  n=0
  while IFS= read -r pattern || [ -n "$pattern" ]; do
    case "$pattern" in ''|'#'*) continue ;; esac
    n=$((n + 1))
    out="$(files | xargs -0 grep -nIiE -- "$pattern" 2>/dev/null | grep -v "^./$SELF:" || true)"
    if [ -n "$out" ]; then
      printf 'FAIL  denylist entry %d\n' "$n"
      printf '%s\n' "$out" | sed 's/^/      /'
      findings=$((findings + 1))
    fi
  done < .scan-denylist
  echo "done  private denylist ($n patterns)"
else
  echo "skip  private denylist (.scan-denylist not found)"
fi

if [ "$findings" -gt 0 ]; then
  echo "RESULT: $findings check(s) with findings"
  exit 1
fi
echo "RESULT: clean"
