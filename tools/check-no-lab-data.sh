#!/bin/bash
# Fail if a document contains things that belong to a real network, not a template:
# private IPv4 addresses (use 192.0.2.0/24, 198.51.100.0/24 or 203.0.113.0/24 from RFC 5737 instead),
# MAC addresses, and strings shaped like common tokens and keys.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
files=$(find . -name '*.md' -not -path './.git/*' -not -path './node_modules/*' | sort)
[ -n "$files" ] || { echo "no markdown files found"; exit 1; }
fail=0
check() { # check <description> <extended regex>
  local hits
  # shellcheck disable=SC2086  # word splitting of the file list is intended
  hits=$(grep -nEo -- "$2" $files </dev/null 2>/dev/null || true)
  if [ -n "$hits" ]; then echo "✗ $1:"; printf '    %s\n' "${hits//$'\n'/$'\n'    }"; fail=1; else echo "✓ no $1"; fi
}
check "private IPv4 addresses (RFC 1918)" '\b(10\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168)\.[0-9]{1,3}\.[0-9]{1,3}\b'
check "MAC addresses" '\b([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b'
check "GitHub tokens" '\b(ghp|gho|ghs|ghu|github_pat)_[A-Za-z0-9_]{20,}'
check "ntfy tokens" '\btk_[a-z0-9]{20,}'
check "Proxmox API token secrets" '[A-Za-z0-9._-]+@(pam|pve|pbs)![A-Za-z0-9._-]+[=:][0-9a-f]{8}-[0-9a-f]{4}-'
check "private keys" '-----BEGIN [A-Z ]*PRIVATE KEY-----'
check "AWS access keys" '\bAKIA[0-9A-Z]{16}\b'
exit $fail
