#!/usr/bin/env bash
# Serve the persistent mozillabitbar archive locally at http://127.0.0.1:8085.

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
archive_dir="${AJE_ARCHIVE_DIR:-${HOME}/.mozilla-slackdump/archives/mozillabitbar}"

if [[ -n "${SLACKDUMP_BIN:-}" ]]; then
  slackdump_bin="${SLACKDUMP_BIN}"
elif [[ -x "${script_dir}/slackdump" ]]; then
  slackdump_bin="${script_dir}/slackdump"
elif command -v slackdump >/dev/null 2>&1; then
  slackdump_bin="$(command -v slackdump)"
else
  echo "slackdump was not found. Build it with 'make all', add it to PATH, or set SLACKDUMP_BIN." >&2
  exit 1
fi

echo "Using slackdump binary: ${slackdump_bin}" >&2

if [[ ! -f "${archive_dir}/slackdump.sqlite" ]]; then
  echo "No archive database found at ${archive_dir}/slackdump.sqlite. Run ./aje_dump_mozillabitbar.sh first." >&2
  exit 1
fi

exec "${slackdump_bin}" view --listen 127.0.0.1:8085 "${archive_dir}"
