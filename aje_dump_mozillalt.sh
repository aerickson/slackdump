#!/usr/bin/env bash
# Archive Mozilla Slack channel configured by MOZILLALT_CHANNEL_ID in a persistent SQLite database.
# Later runs resume the archive and remove duplicate overlap.

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
archive_dir="${AJE_ARCHIVE_DIR:-${script_dir}/archives/mozillalt}"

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
  exec "${slackdump_bin}" resume -enterprise -workspace "${MOZILLA_WORKSPACE:?Set MOZILLA_WORKSPACE}" -channel-users -threads -dedupe "${archive_dir}"
fi

exec "${slackdump_bin}" archive -enterprise -workspace "${MOZILLA_WORKSPACE:?Set MOZILLA_WORKSPACE}" -channel-users -o "${archive_dir}" ${MOZILLALT_CHANNEL_ID:?Set MOZILLALT_CHANNEL_ID}
