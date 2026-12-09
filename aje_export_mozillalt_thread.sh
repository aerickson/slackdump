#!/usr/bin/env bash
# Save a Mozilla Slack thread transcript for pasting or attaching in Jira.

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ "${1:-}" != --stdout && -z "${USER_EXPORT_DIR:-}" && -f "${script_dir}/.env.mozilla" ]]; then
  source "${script_dir}/.env.mozilla"
fi
export USER_EXPORT_DIR
exec python3 "${script_dir}/aje_export_thread.py" "$@"
