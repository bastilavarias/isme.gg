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


def guide_state(db, event, channel_id, at):
    programmes = db.execute("""SELECT p.title,p.evidence FROM programmes p
        JOIN channel_aliases a ON a.provider=p.provider AND a.external_id=p.external_channel
        WHERE a.channel_id=? AND p.starts<=? AND p.ends>?""", (channel_id, at, at)).fetchall()
    matches = [p for p in programmes if team_match(p["title"], event["home"])
               and team_match(p["title"], event["away"])
               and not re.search(r"\b(replay|highlights|recap|classic|repeat)\b", norm(p["title"]))]
    status = ("guide_consistent" if len(programmes) == 1 and len(matches) == 1
              else "guide_conflict" if programmes else "guide_missing")
    return status, programmes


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
        status, programmes = guide_state(db, event, row["id"], at)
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


def audit_guide(db, provider):
    """Aggregate quality statistics for an imported guide, not a channel catalog."""
    provider = field(provider)
    rows = db.execute("""SELECT external_channel,starts,ends FROM programmes
        WHERE provider=? ORDER BY external_channel,starts,ends""", (provider,)).fetchall()
    channels, active_end = set(), None
    previous = None
    overlap_count = gap_count = gap_seconds = 0
    for row in rows:
        channel, start, end = row
        channels.add(channel)
        if channel != previous:
            previous, active_end = channel, end
            continue
        if start < active_end:
            overlap_count += 1
        elif start > active_end:
            gap_count += 1
            gap_seconds += start - active_end
        active_end = max(active_end, end)
    return {
        "provider": provider, "programme_count": len(rows),
        "channels_with_programmes": len(channels),
        "first_start": dt.datetime.fromtimestamp(min(r["starts"] for r in rows), UTC).isoformat() if rows else None,
        "last_end": dt.datetime.fromtimestamp(max(r["ends"] for r in rows), UTC).isoformat() if rows else None,
        "overlapping_records": overlap_count, "internal_gap_count": gap_count,
        "internal_gap_seconds": gap_seconds,
        "note": "Internal gaps exclude the time before a channel's first slot and after its last slot. Overlaps and gaps may be legitimate; neither proves actual broadcast health.",
    }


def benchmark(db):
    """Evaluate guide predictions against explicitly supplied observations.

    Each manually reviewed observation is one sample. Unavailable video is
    counted separately and never mislabeled as the wrong programme.
    Results use the currently imported guide, so retrospective schedule
    revisions are possible. This is not a prospective accuracy estimate.
    """
    rows = db.execute("""SELECT v.event_id,v.channel_id,v.observed,v.outcome,c.territory,c.name,
        e.starts,e.ends, EXISTS(SELECT 1 FROM event_broadcasts b
            WHERE b.event_id=v.event_id AND b.channel_id=v.channel_id) AS assigned
        FROM validation_results v JOIN channels c ON c.id=v.channel_id
        JOIN sports_events e ON e.id=v.event_id
        ORDER BY v.observed,v.event_id,v.channel_id""").fetchall()
    matrix = {status: {outcome: 0 for outcome in ("correct", "wrong", "unavailable")}
              for status in ("guide_consistent", "guide_conflict", "guide_missing")}
    skipped = {"outside_event_window": 0, "unassigned_channel": 0}
    # Use canonical IDs, never ambiguous presentation names, internally.
    for row in rows:
        if not row["starts"] <= row["observed"] < row["ends"]:
            skipped["outside_event_window"] += 1
            continue
        if not row["assigned"]:
            skipped["unassigned_channel"] += 1
            continue
        event = db.execute("SELECT * FROM sports_events WHERE id=?", (row["event_id"],)).fetchone()
        status, _ = guide_state(db, event, row["channel_id"], row["observed"])
        matrix[status][row["outcome"]] += 1
    tp = matrix["guide_consistent"]["correct"]
    fp = matrix["guide_consistent"]["wrong"]
    fn = matrix["guide_conflict"]["correct"] + matrix["guide_missing"]["correct"]
    total = sum(sum(counts.values()) for counts in matrix.values())
    unavailable = sum(counts["unavailable"] for counts in matrix.values())
    def ratio(a, b):
        return a / b if b else None
    return {"manual_observations": len(rows), "evaluated_observations": total,
            "excluded_observations": skipped, "unavailable_observations": unavailable,
            "matrix": matrix,
            "precision_among_viewable_consistent_samples": ratio(tp, tp + fp),
            "recall_among_observed_correct_programmes": ratio(tp, tp + fn),
            "note": "Descriptive retrospective metrics for manually observed samples only. No sample means no accuracy estimate. Missing guides are abstentions; unavailable video is excluded from precision/recall. Repeated observations are not necessarily independent. No playback inferred."}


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
    audit = sub.add_parser("audit-guide")
    audit.add_argument("--provider", required=True)
    sub.add_parser("benchmark")
    args = parser.parse_args()
    try:
        with connect(args.db) as db:
            if args.command == "import-registry":
                import_registry(db, json.loads(read_bounded(args.file)))
                print("Registry imported.")
            elif args.command == "import-xmltv":
                print("Programme records processed:", import_xmltv(db, read_bounded(args.file), args.provider, args.evidence))
            elif args.command == "audit-guide":
                print(json.dumps(audit_guide(db, args.provider), indent=2))
            elif args.command == "benchmark":
                print(json.dumps(benchmark(db), indent=2))
            else:
                print(json.dumps(report(db, args.event, stamp(args.at), args.territory), indent=2))
    except (ValueError, KeyError, TypeError, OSError, ET.ParseError, sqlite3.Error) as exc:
        parser.exit(1, "Input rejected: " + type(exc).__name__ + "\n")


if __name__ == "__main__":
    main()
