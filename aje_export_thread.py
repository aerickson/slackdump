#!/usr/bin/env python3
"""Export a Slack thread from a local Slackdump archive."""

import argparse
import os
import re
import sqlite3
import sys
from contextlib import closing
from pathlib import Path
from tempfile import NamedTemporaryFile
from urllib.parse import parse_qs

PERMALINK = re.compile(
    r"https://[-a-zA-Z0-9.]+\.slack\.com/archives/([A-Z][A-Z0-9]+)/p([0-9]{7,})(?:\?(.*))?"
)
TIMESTAMP = re.compile(r"[0-9]+\.[0-9]{6}")
MENTION = re.compile(r"<@([UW][A-Z0-9]+)(?:\|([^>\n]+))?>")

MESSAGES_SQL = """
WITH parent AS (
    SELECT coalesce(nullif(THREAD_TS, ''), TS) AS ts
    FROM MESSAGE
    WHERE CHANNEL_ID = ? AND TS = ?
    ORDER BY CHUNK_ID DESC
    LIMIT 1
), thread AS (
    SELECT p.ts AS parent_ts, m.TS, m.TXT, m.DATA, m.ID,
           row_number() OVER (PARTITION BY m.ID ORDER BY m.CHUNK_ID DESC) AS version
    FROM MESSAGE m JOIN parent p ON m.TS = p.ts OR m.THREAD_TS = p.ts
    WHERE m.CHANNEL_ID = ?
)
SELECT parent_ts, datetime(CAST(TS AS INTEGER), 'unixepoch') AS utc,
       TXT AS body, json_extract(CAST(DATA AS TEXT), '$.user') AS user_id,
       coalesce(nullif(json_extract(CAST(DATA AS TEXT), '$.username'), ''),
                nullif(json_extract(CAST(DATA AS TEXT), '$.bot_profile.name'), '')) AS username
FROM thread WHERE version = 1 ORDER BY ID
"""

NAMES_SQL = """
WITH profiles AS (
    SELECT ID, CHUNK_ID,
           nullif(trim(json_extract(CAST(DATA AS TEXT), '$.profile.display_name')), '') AS display_name,
           coalesce(nullif(trim(json_extract(CAST(DATA AS TEXT), '$.real_name')), ''),
                    nullif(trim(json_extract(CAST(DATA AS TEXT), '$.profile.real_name')), '')) AS real_name,
           nullif(trim(USERNAME), '') AS handle
    FROM S_USER
)
SELECT ID, coalesce(display_name, real_name, handle) AS name
FROM profiles WHERE name IS NOT NULL
ORDER BY CASE WHEN display_name IS NOT NULL THEN 2 WHEN real_name IS NOT NULL THEN 1 ELSE 0 END,
         CHUNK_ID
"""


def parse_permalink(link: str) -> tuple[str, str]:
    match = PERMALINK.fullmatch(link)
    if match is None:
        raise ValueError(
            "Expected a Slack message permalink ending in /archives/CHANNEL/pTIMESTAMP."
        )

    channel, stamp, query = match.groups()
    parent_ts = parse_qs(query or "").get("thread_ts", [""])[0]
    if TIMESTAMP.fullmatch(parent_ts):
        return channel, parent_ts
    return channel, f"{stamp[:-6]}.{stamp[-6:]}"


def format_transcript(
    channel: str, link: str, messages: list[sqlite3.Row], names: dict[str, str]
) -> str:
    def resolve_mention(match: re.Match[str]) -> str:
        user_id, label = match.groups()
        name = names.get(user_id) or label
        return f"@{name}" if name else match[0]

    blocks = [f"Slack thread ({channel})\n{link}"]
    for message in messages:
        user_id = message["user_id"]
        name = names.get(user_id) or message["username"] or user_id or "Unknown sender"
        body = MENTION.sub(resolve_mention, message["body"] or "[No message text]")
        blocks.append(f"{message['utc']} UTC | {name}\n{body}")
    return "\n\n".join(blocks).rstrip("\n") + "\n"


def export_filename(first_message: str, parent_ts: str) -> str:
    lines = MENTION.sub("", first_message).splitlines()
    title = next((line.strip() for line in lines if line.strip()), "")
    title = re.split(r"[.!?]\s", title, maxsplit=1)[0]
    title = re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")
    if len(title) > 60:
        prefix = title[:60]
        title = prefix.rpartition("-")[0] or prefix
    return f"{title or 'slack-thread'}-{parent_ts.replace('.', '')}.txt"


def save_transcript(output: Path, transcript: str) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
    file = NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=output.parent, prefix=".thread.", delete=False
    )
    temporary_path = Path(file.name)
    try:
        with file:
            file.write(transcript)
        temporary_path.replace(output)
    finally:
        temporary_path.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("link", help="Slack thread or reply permalink")
    parser.add_argument(
        "--stdout",
        action="store_true",
        help="print the transcript instead of saving it",
    )
    args = parser.parse_args()
    try:
        channel, requested_ts = parse_permalink(args.link)
    except ValueError as error:
        parser.error(str(error))

    data_dir = Path.home() / ".mozilla-slackdump"
    archive_dir = Path(
        os.environ.get("AJE_ARCHIVE_DIR") or data_dir / "archives/mozillalt"
    )
    database = archive_dir.expanduser().resolve() / "slackdump.sqlite"
    try:
        if not database.is_file():
            raise FileNotFoundError(
                f"No archive database found at {database}. Run the matching dump helper first."
            )
        with closing(sqlite3.connect(f"{database.as_uri()}?mode=ro", uri=True)) as db:
            db.row_factory = sqlite3.Row
            db.execute("BEGIN")
            messages = db.execute(
                MESSAGES_SQL, (channel, requested_ts, channel)
            ).fetchall()
            if not messages:
                raise ValueError(
                    f"Thread not found in {database}. Run the matching dump helper to update the archive."
                )
            # The query sorts handles first so names from archived profiles take precedence.
            names = dict(db.execute(NAMES_SQL))

        transcript = format_transcript(channel, args.link, messages, names)
        if args.stdout:
            sys.stdout.write(transcript)
            return 0

        parent_ts = messages[0]["parent_ts"]
        if not TIMESTAMP.fullmatch(parent_ts):
            raise ValueError("Invalid thread timestamp in the archive.")
        export_dir = Path(
            os.environ.get("USER_EXPORT_DIR") or data_dir / "jira-thread-exports"
        )
        output = export_dir.expanduser().resolve() / export_filename(
            messages[0]["body"] or "", parent_ts
        )
        save_transcript(output, transcript)
        print(output)
    except (OSError, sqlite3.Error, ValueError) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
