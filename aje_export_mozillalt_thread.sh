#!/usr/bin/env bash
# Save a Mozilla Slack thread transcript for pasting or attaching in Jira.

set -euo pipefail

to_stdout=false
if [[ "${1:-}" == --stdout ]]; then
  to_stdout=true
  shift
fi

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 [--stdout] '<Slack thread or reply link>'" >&2
  exit 2
fi

link="$1"
link_pattern='^https://[-a-zA-Z0-9.]+\.slack\.com/archives/([A-Z][A-Z0-9]+)/p([0-9]{7,})(\?.*)?$'
if [[ ! "${link}" =~ ${link_pattern} ]]; then
  echo "Expected a Slack message permalink ending in /archives/CHANNEL/pTIMESTAMP." >&2
  exit 2
fi
channel="${BASH_REMATCH[1]}"
stamp="${BASH_REMATCH[2]}"
message_ts="${stamp%??????}.${stamp: -6}"
parent_ts="${message_ts}"

# Slack reply links use thread_ts to identify the parent of the thread.
thread_pattern='[?&]thread_ts=([0-9]+\.[0-9]{6})(&|$)'
if [[ "${link}" =~ ${thread_pattern} ]]; then
  parent_ts="${BASH_REMATCH[1]}"
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
archive_dir="${AJE_ARCHIVE_DIR:-${HOME}/.mozilla-slackdump/archives/mozillalt}"
database="${archive_dir}/slackdump.sqlite"
if [[ ! -f "${database}" ]]; then
  echo "No archive database found at ${database}. Run the matching dump helper first." >&2
  exit 1
fi

# Resolve a reply without thread_ts through the archived message. The URL
# patterns above restrict the SQL inputs to a channel ID and numeric timestamps.
result="$(sqlite3 -batch -bail -noheader -init /dev/null -readonly "${database}" <<SQL
WITH parent AS (
  SELECT coalesce(nullif(THREAD_TS, ''), TS) AS ts
  FROM MESSAGE
  WHERE CHANNEL_ID = '${channel}' AND TS = '${parent_ts}'
  ORDER BY CHUNK_ID DESC
  LIMIT 1
), thread AS (
  SELECT m.TS, m.TXT, m.DATA, m.ID,
         row_number() OVER (PARTITION BY m.ID ORDER BY m.CHUNK_ID DESC) AS version
  FROM MESSAGE m JOIN parent p ON m.TS = p.ts OR m.THREAD_TS = p.ts
  WHERE m.CHANNEL_ID = '${channel}'
), messages AS (
  SELECT TS, TXT, ID, json_extract(CAST(DATA AS TEXT), '$.user') AS user_id,
         json_extract(CAST(DATA AS TEXT), '$.username') AS username
  FROM thread
  WHERE version = 1
)
SELECT CASE WHEN row_number() OVER (ORDER BY m.ID) = 1
            THEN (SELECT ts FROM parent) || char(10) ELSE '' END
       || printf('%s | %s%s%s%s',
              datetime(CAST(m.TS AS INTEGER), 'unixepoch') || ' UTC',
              coalesce(nullif((SELECT USERNAME FROM S_USER WHERE ID = m.user_id
                               ORDER BY CHUNK_ID DESC LIMIT 1), ''),
                       nullif(m.username, ''), nullif(m.user_id, ''), 'Unknown sender'),
              char(10), coalesce(nullif(m.TXT, ''), '[No message text]'), char(10))
FROM messages m
ORDER BY m.ID;
SQL
)"
if [[ -z "${result}" ]]; then
  echo "Thread not found in ${database}. Run the matching dump helper to update the archive." >&2
  exit 1
fi

parent_ts="${result%%$'\n'*}"
transcript="${result#*$'\n'}"

if [[ "${to_stdout}" == true ]]; then
  printf 'Slack thread (%s)\n%s\n\n%s\n' "${channel}" "${link}" "${transcript}"
  exit 0
fi

first_message="${transcript#*$'\n'}"
first_line="${first_message%%$'\n'*}"
title="$(printf '%s\n' "${first_line}" | LC_ALL=C tr '[:upper:]' '[:lower:]' |
  LC_ALL=C sed -E 's/[.!?][[:space:]].*//; s/[^a-z0-9]+/-/g; s/^-//; s/-$//')"
if [[ "${first_line}" == '[No message text]' ]]; then
  title=''
fi
if (( ${#title} > 60 )); then
  title="${title:0:60}"
  if [[ "${title}" == *-* ]]; then
    title="${title%-*}"
  fi
fi

if [[ -z "${USER_EXPORT_DIR:-}" && -f "${script_dir}/.env.mozilla" ]]; then
  source "${script_dir}/.env.mozilla"
fi
export_dir="${USER_EXPORT_DIR:-${HOME}/.mozilla-slackdump/jira-thread-exports}"
mkdir -p -- "${export_dir}"
export_dir="$(cd -- "${export_dir}" && pwd)"
output="${export_dir}/${title:-slack-thread}-${parent_ts/./}.txt"
tmp_file="$(mktemp "${export_dir}/.thread.XXXXXXXX")"
trap 'rm -f -- "${tmp_file}"' EXIT
printf 'Slack thread (%s)\n%s\n\n%s\n' "${channel}" "${link}" "${transcript}" > "${tmp_file}"
mv -f -- "${tmp_file}" "${output}"
printf '%s\n' "${output}"
