#!/usr/bin/env bash
# Archive the mozillabitbar Slack workspace into one persistent SQLite archive.
#
# First run: creates ~/.mozilla-slackdump/archives/mozillabitbar/slackdump.sqlite.
# Later runs: resumes that archive and removes duplicate overlap.

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
archive_dir="${AJE_ARCHIVE_DIR:-${HOME}/.mozilla-slackdump/archives/mozillabitbar}"

if [[ -f "${script_dir}/.env.mozilla" ]]; then
  source "${script_dir}/.env.mozilla"
fi
: "${MOZILLABITBAR_WORKSPACE:?Set MOZILLABITBAR_WORKSPACE in .env.mozilla}"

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

mkdir -p "${archive_dir}"

if [[ -f "${archive_dir}/slackdump.sqlite" ]]; then
  exec "${slackdump_bin}" resume -workspace "${MOZILLABITBAR_WORKSPACE}" -threads -dedupe "${archive_dir}"
fi

exec "${slackdump_bin}" archive -workspace "${MOZILLABITBAR_WORKSPACE}" -o "${archive_dir}"
