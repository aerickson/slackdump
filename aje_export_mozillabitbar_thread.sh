#!/usr/bin/env bash
# Save a Bitbar Slack thread transcript for pasting or attaching in Jira.

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export AJE_ARCHIVE_DIR="${AJE_ARCHIVE_DIR:-${HOME}/.mozilla-slackdump/archives/mozillabitbar}"
exec "${script_dir}/aje_export_mozillalt_thread.sh" "$@"
