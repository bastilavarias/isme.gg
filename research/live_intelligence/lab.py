"""Offline programme-guide research. No stream URLs, discovery or playback."""
import argparse
import datetime as dt
import json
import re
import sqlite3
import unicodedata
import xml.etree.ElementTree as ET
from pathlib import Path

UTC = dt.timezone.utc
LIMIT = 8 * 1024 * 1024
SCHEMA = """
PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS channels (
 id TEXT PRIMARY KEY, name TEXT NOT NULL, territory TEXT NOT NULL,
 evidence TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS channel_aliases (
 provider TEXT NOT NULL, external_id TEXT NOT NULL, channel_id TEXT NOT NULL REFERENCES channels(id),
 evidence TEXT NOT NULL, PRIMARY KEY(provider, external_id)
);
CREATE TABLE IF NOT EXISTS sports_events (
 id TEXT PRIMARY KEY, home TEXT NOT NULL, away TEXT NOT NULL,
 starts INTEGER NOT NULL, ends INTEGER NOT NULL, evidence TEXT NOT NULL, CHECK(ends>starts)
);
CREATE TABLE IF NOT EXISTS programmes (
 provider TEXT NOT NULL, external_channel TEXT NOT NULL, starts INTEGER NOT NULL,
 ends INTEGER NOT NULL, title TEXT NOT NULL, evidence TEXT NOT NULL,
 PRIMARY KEY(provider,external_channel,starts,ends,title), CHECK(ends>starts)
);
CREATE TABLE IF NOT EXISTS event_broadcasts (
 event_id TEXT NOT NULL REFERENCES sports_events(id),
 channel_id TEXT NOT NULL REFERENCES channels(id), evidence TEXT NOT NULL,
 PRIMARY KEY(event_id,channel_id)
);
CREATE TABLE IF NOT EXISTS observations (
 channel_id TEXT NOT NULL REFERENCES channels(id), observed INTEGER NOT NULL,
 outcome TEXT NOT NULL CHECK(outcome IN ('listed','missing','unknown')),
 evidence TEXT NOT NULL, PRIMARY KEY(channel_id,observed)
);
CREATE TABLE IF NOT EXISTS validation_results (
 event_id TEXT NOT NULL REFERENCES sports_events(id),
 channel_id TEXT NOT NULL REFERENCES channels(id), observed INTEGER NOT NULL,
 outcome TEXT NOT NULL CHECK(outcome IN ('correct','wrong','unavailable')),
 evidence TEXT NOT NULL, PRIMARY KEY(event_id,channel_id,observed)
);
"""


def require(ok, message):
    if not ok:
        raise ValueError(message)


def field(value):
    require(isinstance(value, str) and 0 < len(value.strip()) <= 300, "Invalid metadata field")
    # The lab accepts descriptive metadata, not playback references.
    require(not re.search(r"://|\b[0-9a-f]{40}\b", value, re.I), "Playback references are not accepted")
    return value.strip()


def stamp(value):
    require(isinstance(value, str), "Expected timestamp")
    date = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(date.tzinfo is not None, "Timezone required")
    return int(date.timestamp())


def xml_stamp(value):
    require(isinstance(value, str) and re.fullmatch(r"\d{14} [+-]\d{4}", value),
            "XMLTV timestamp must contain seconds and timezone")
    return int(dt.datetime.strptime(value, "%Y%m%d%H%M%S %z").timestamp())


def norm(value):
    return " ".join(re.findall(r"\w+", unicodedata.normalize("NFKC", value).casefold()))


def team_match(title, team):
    return (" " + norm(team) + " ") in (" " + norm(title) + " ")


def connect(path):
    db = sqlite3.connect(path)
    db.row_factory = sqlite3.Row
    db.executescript(SCHEMA)
    return db


def read_bounded(path):
    with Path(path).open("rb") as f:
        data = f.read(LIMIT + 1)
    require(len(data) <= LIMIT, "Input exceeds 8 MiB")
    return data


def put(db, table, values, key_count):
    # Only internal fixed table names are supplied. Refuse contradictory identity data.
    columns = [r[1] for r in db.execute("PRAGMA table_info(" + table + ")")]
    where = " AND ".join(c + "=?" for c in columns[:key_count])
    existing = db.execute("SELECT * FROM " + table + " WHERE " + where,
                          values[:key_count]).fetchone()
    if existing is not None:
        require(tuple(existing) == tuple(values), "Conflicting existing record: " + table)
        return
    db.execute("INSERT INTO " + table + " VALUES (" + ",".join("?" for _ in values) + ")", values)


def import_registry(db, data):
    require(isinstance(data, dict) and data.get("version") == 1, "Expected registry version 1")
    allowed = {"version", "channels", "channel_aliases", "sports_events",
               "event_broadcasts", "observations", "validation_results"}
    require(set(data) <= allowed, "Unexpected registry fields")
    with db:
        for row in data.get("channels", []):
            territory = field(row["territory"]).upper()
            require(re.fullmatch(r"[A-Z]{2}", territory), "Expected territory code")
            put(db, "channels", (field(row["id"]), field(row["name"]), territory, field(row["evidence"])), 1)
        for row in data.get("channel_aliases", []):
            put(db, "channel_aliases", tuple(field(row[k]) for k in
                ("provider", "external_id", "channel_id", "evidence")), 2)
        for row in data.get("sports_events", []):
            home, away = field(row["home"]), field(row["away"])
            require(norm(home) and norm(away) and norm(home) != norm(away), "Invalid participants")
            put(db, "sports_events", (field(row["id"]), home, away,
                stamp(row["starts"]), stamp(row["ends"]), field(row["evidence"])), 1)
        for row in data.get("event_broadcasts", []):
            put(db, "event_broadcasts", tuple(field(row[k]) for k in
                ("event_id", "channel_id", "evidence")), 2)
        for row in data.get("observations", []):
            put(db, "observations", (field(row["channel_id"]), stamp(row["observed"]),
                field(row["outcome"]), field(row["evidence"])), 2)
        for row in data.get("validation_results", []):
            put(db, "validation_results", (field(row["event_id"]), field(row["channel_id"]),
                stamp(row["observed"]), field(row["outcome"]), field(row["evidence"])), 3)


def import_xmltv(db, payload, provider, evidence):
    provider, evidence = field(provider), field(evidence)
    # Reject DTD/entities and non-UTF-8 encodings before parsing untrusted XML.
    raw = payload.decode("utf-8-sig")
    require(not re.search(r"<!\s*(DOCTYPE|ENTITY)", raw, re.I), "DTD/entities not supported")
    root = ET.fromstring(raw)
    require(root.tag == "tv", "Expected XMLTV tv root")
    declared = {field(c.attrib["id"]) for c in root.findall("channel")}
    count = 0
    with db:
        for p in root.findall("programme"):
            external = field(p.attrib["channel"])
            require(external in declared, "Programme refers to undeclared channel")
            start, end = xml_stamp(p.attrib["start"]), xml_stamp(p.attrib["stop"])
            title = field(p.findtext("title"))
            put(db, "programmes", (provider, external, start, end, title, evidence), 5)
            count += 1
    return count


def report(db, event_id, at, territory):
    """Compare an explicit, reviewed event/channel relationship with EPG evidence.

    This is a guide-consistency report, not a source resolver. Never returns
    stream identifiers, transport references, or claims of current playback.
    """
    event = db.execute("SELECT * FROM sports_events WHERE id=?", (event_id,)).fetchone()
    require(event is not None, "Unknown event")
    require(event["starts"] <= at < event["ends"], "Outside event window")
    territory = field(territory).upper()
    rows = db.execute("""SELECT c.id,c.name,b.evidence FROM event_broadcasts b
        JOIN channels c ON c.id=b.channel_id WHERE b.event_id=? AND c.territory=?
        ORDER BY c.id""", (event_id, territory)).fetchall()
    result = []
    for row in rows:
        programmes = db.execute("""SELECT p.title,p.evidence FROM programmes p
            JOIN channel_aliases a ON a.provider=p.provider AND a.external_id=p.external_channel
            WHERE a.channel_id=? AND p.starts<=? AND p.ends>?""", (row["id"], at, at)).fetchall()
        matches = [p for p in programmes if team_match(p["title"], event["home"])
                   and team_match(p["title"], event["away"])
                   and not re.search(r"\b(replay|highlights|recap|classic|repeat)\b", norm(p["title"]))]
        status = ("guide_consistent" if len(programmes) == 1 and len(matches) == 1
                  else "guide_conflict" if programmes else "guide_missing")
        validation = db.execute("""SELECT outcome,observed FROM validation_results
            WHERE event_id=? AND channel_id=? AND observed BETWEEN ? AND ?
            ORDER BY observed DESC LIMIT 1""",
            (event_id, row["id"], event["starts"], at)).fetchone()
        result.append({"channel": row["name"], "guide_status": status,
                       "programme_count": len(programmes),
                       "event_evidence": row["evidence"],
                       "guide_evidence": sorted({p["evidence"] for p in programmes}),
                       "manual_validation": dict(validation) if validation else None})
    return {"event": event_id, "territory": territory, "results": result,
            "note": "Guide consistency only; no live playback or current network availability inferred."}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", required=True)
    sub = parser.add_subparsers(dest="command", required=True)
    reg = sub.add_parser("import-registry")
    reg.add_argument("file")
    xml = sub.add_parser("import-xmltv")
    xml.add_argument("file")
    xml.add_argument("--provider", required=True)
    xml.add_argument("--evidence", required=True)
    check = sub.add_parser("report")
    check.add_argument("event")
    check.add_argument("--at", required=True)
    check.add_argument("--territory", required=True)
    args = parser.parse_args()
    try:
        with connect(args.db) as db:
            if args.command == "import-registry":
                import_registry(db, json.loads(read_bounded(args.file)))
                print("Registry imported.")
            elif args.command == "import-xmltv":
                print("Programme records processed:", import_xmltv(db, read_bounded(args.file), args.provider, args.evidence))
            else:
                print(json.dumps(report(db, args.event, stamp(args.at), args.territory), indent=2))
    except (ValueError, KeyError, TypeError, OSError, ET.ParseError, sqlite3.Error) as exc:
        parser.exit(1, "Input rejected: " + type(exc).__name__ + "\n")


if __name__ == "__main__":
    main()
