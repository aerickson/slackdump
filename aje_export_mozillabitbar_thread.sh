#!/usr/bin/env bash
# Print a Bitbar Slack thread transcript for pasting or attaching in Jira.

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 '<Slack thread or reply link>'" >&2
  exit 2
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export AJE_ARCHIVE_DIR="${AJE_ARCHIVE_DIR:-${script_dir}/archives/mozillabitbar}"
exec "${script_dir}/aje_export_mozillalt_thread.sh" "$@"
