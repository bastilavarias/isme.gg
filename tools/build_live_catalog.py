"""Compile a publisher-approved channel schedule into isme.gg directory v3.

No discovery, scraping, source extraction or network requests. The maintainer
supplies the actual rights-approved endpoints and exact event identifiers.
Print the public directory to stdout only after the entire input validates.
"""
import argparse
import datetime as dt
import json
import re
import sys
from pathlib import Path
from urllib.parse import urlsplit

UTC = dt.timezone.utc
ID = re.compile(r"[A-Za-z0-9_.-]{1,80}")
CONTENT_ID = re.compile(r"[A-Za-z0-9_-]{1,80}")
HASH = re.compile(r"[0-9a-fA-F]{40}")
LEAGUES = {
    "4387": "espn-nba", "4328": "espn-epl", "4443": None, "4370": None,
    "ncaa-men": "espn-ncaam", "ncaa-women": "espn-ncaaw",
    "ncaa-football": "espn-ncaaf", "nfl": "espn-nfl", "wnba": "espn-wnba",
    "ucl": "espn-ucl", "laliga": "espn-laliga", "serie-a": "espn-serie-a",
    "bundesliga": "espn-bundesliga", "4495": None, "5430": None,
    "4445": None, "wpa-pool": None, "4555": None, "mlb": "espn-mlb",
    "nhl": "espn-nhl", "4464": None, "5083": None, "4407": None,
    "4393": None, "4425": None,
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def public_https(value, suffix=None):
    require(isinstance(value, str) and len(value) <= 4096
            and not any(c.isspace() for c in value), "Invalid public HTTPS URL")
    url = urlsplit(value)
    require(url.scheme == "https" and bool(url.hostname) and not url.username
            and not url.password and not url.query and not url.fragment,
            "Public HTTPS URLs must not contain credentials, queries or fragments")
    if suffix:
        require(url.path.lower().endswith(suffix), "Manifest suffix does not match protocol")
    return value


def timestamp(value):
    require(isinstance(value, str) and value.endswith("Z"), "Expected UTC timestamp")
    return dt.datetime.fromisoformat(value[:-1] + "+00:00")


def accepts_key(league, key):
    if not isinstance(key, str):
        return False
    if league.isdigit() and re.fullmatch(r"thesportsdb:[0-9]{1,20}", key):
        return True
    if league == "wpa-pool":
        return re.fullmatch(r"wpa:[a-f0-9]{32}", key) is not None
    prefix = LEAGUES[league]
    return bool(prefix and re.fullmatch(re.escape(prefix) + r":[0-9]{1,20}", key))


def compile_catalog(data, now=None):
    now = now or dt.datetime.now(UTC)
    require(isinstance(data, dict) and data.get("version") == 1, "Expected input version 1")
    channels, broadcasts = data.get("channels"), data.get("broadcasts")
    require(isinstance(channels, list) and 0 < len(channels) <= 500, "Supply 1–500 channel entries")
    require(isinstance(broadcasts, list) and 0 < len(broadcasts) <= 500, "Supply 1–500 event mappings")
    lines, channel_types, identities = ["#EXTM3U"], {}, set()
    for row in channels:
        require(isinstance(row, dict), "Invalid channel entry")
        cid, label, proto = row.get("id"), row.get("label"), row.get("protocol")
        require(isinstance(cid, str) and ID.fullmatch(cid), "Invalid channel ID")
        require(isinstance(label, str) and 0 < len(label.strip()) <= 80
                and not any(ord(c) < 32 or ord(c) == 127 for c in label),
                "Invalid channel label")
        require(row.get("nativePlayback") is True, "Native playback permission must be explicit")
        # A reference is required for operator review; it is not automated
        # proof of the right to distribute or receive the broadcast.
        public_https(row.get("authorizationReference"))
        if proto == "ace":
            require(row.get("peerRedistribution") is True, "Peer redistribution permission required")
            h = row.get("infohash")
            require(isinstance(h, str) and HASH.fullmatch(h), "Invalid Ace identifier")
            source = "acestream://" + h.lower()
        else:
            require(proto in ("hls", "dash"), "Unsupported protocol")
            source = public_https(row.get("url"), ".m3u8" if proto == "hls" else ".mpd")
        require((cid, source) not in identities, "Duplicate channel source")
        identities.add((cid, source))
        types = channel_types.setdefault(cid, [])
        require(len(types) < 12, "Too many sources for one channel")
        types.append(proto)
        attrs = f'tvg-id="{cid}" native-playback="true"'
        key = row.get("broadcasterKey")
        if key is not None:
            require(isinstance(key, str) and re.fullmatch(r"thesportsdb-channel:[0-9]{1,20}", key),
                    "Invalid broadcaster key")
            attrs += f' broadcaster-key="{key}"'
        if proto == "ace":
            attrs += ' peer-redistribution="true"'
        lines.extend((f"#EXTINF:-1 {attrs},{label.strip()}", source))

    schedule, seen = [], set()
    for row in broadcasts:
        require(isinstance(row, dict), "Invalid schedule entry")
        content, league = row.get("contentId"), row.get("leagueId")
        keys, ids = row.get("eventKeys"), row.get("channelIds")
        require(isinstance(content, str) and CONTENT_ID.fullmatch(content)
                and content not in seen, "Invalid or duplicate content ID")
        seen.add(content)
        require(isinstance(league, str) and league in LEAGUES, "Unknown competition")
        require(isinstance(keys, list) and 0 < len(keys) <= 8
                and all(accepts_key(league, k) for k in keys), "Invalid competition-specific event keys")
        require(isinstance(ids, list) and 0 < len(ids) <= 12
                and all(isinstance(k, str) and k in channel_types for k in ids),
                "Unknown channel ID in schedule")
        require(row.get("nativePlayback") is True, "Event native playback permission required")
        public_https(row.get("authorizationReference"))
        start, end, expiry = (timestamp(row.get(k)) for k in ("startsAt", "endsAt", "expiresAt"))
        require(start < end and end - start <= dt.timedelta(days=2) and end > now,
                "Invalid or ended coverage window")
        require(now < expiry <= now + dt.timedelta(days=7) and expiry >= end,
                "Invalid directory expiry")
        peer = row.get("peerRedistribution") is True
        unique_ids = list(dict.fromkeys(ids))
        eligible = sum(p != "ace" or peer for k in unique_ids for p in channel_types[k])
        require(0 < eligible <= 12, "Event must have 1–12 permitted sources")
        schedule.append({
            "contentId": content, "leagueId": league, "eventKeys": list(dict.fromkeys(keys)),
            "channelIds": unique_ids, "startsAt": row["startsAt"], "endsAt": row["endsAt"],
            "expiresAt": row["expiresAt"], "nativePlayback": True, "peerRedistribution": peer,
        })
    playlist = "\n".join(lines) + "\n"
    require(len(playlist.encode()) <= 192 * 1024, "Channel catalog exceeds client limit")
    result = {"version": 3, "channelCatalog": playlist, "broadcasts": schedule}
    require(len(json.dumps(result, ensure_ascii=True).encode()) <= 256 * 1024 - 2,
            "Directory exceeds client response limit")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path, help="Publisher-approved source inventory JSON")
    args = parser.parse_args()
    try:
        require(args.input.stat().st_size <= 1024 * 1024, "Input exceeds 1 MiB")
        result = compile_catalog(json.loads(args.input.read_text(encoding="utf-8")))
    except (ValueError, OSError, TypeError) as error:
        # Do not echo input URLs, tokens or source payloads to logs.
        print("Catalog rejected: " + (str(error) if type(error) is ValueError else type(error).__name__),
              file=sys.stderr)
        return 1
    print(json.dumps(result, ensure_ascii=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
