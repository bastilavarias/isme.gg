# isme Live Intelligence — offline research prototype

This is a standalone Python 3.12/SQLite lab, not a streaming service or source resolver. It tests whether reviewed channel and event metadata agree with a programme guide. It never discovers streams, exports content IDs or playback URLs, starts a playback engine, or connects to the desktop app. Use only known, permitted test broadcasts. All bundled examples are synthetic.

## Run the demonstration

From the repository root on SEBASTECH:

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s research/live_intelligence -v
python3 research/live_intelligence/lab.py --db /tmp/isme-live-research.sqlite import-registry research/live_intelligence/examples/registry.json
python3 research/live_intelligence/lab.py --db /tmp/isme-live-research.sqlite import-xmltv research/live_intelligence/examples/guide.xml --provider demo-epg --evidence "Synthetic demo guide"
python3 research/live_intelligence/lab.py --db /tmp/isme-live-research.sqlite report demo:1 --at 2026-12-02T02:00:00Z --territory PH
```

Expected demo result: one guide-consistent programme and one guide conflict (sports news). Neither constitutes verified playback. A fresh SQLite database is advisable for each separate research run; imports refuse contradictory records and rollback on error.

## Inputs and evidence model

Registry JSON version 1 accepts channels (canonical id, name, territory, evidence), channel_aliases (provider namespace, external ID, canonical ID, evidence), sports_events (exact event ID, participants, start/end with timezone, evidence), event_broadcasts (explicit reviewed event/channel assignments), observations (channel ID, observation timestamp, listed/missing/unknown, evidence), and validation_results (event/channel ID, timestamp, correct/wrong/unavailable, evidence).

Use descriptive evidence references, not credentials, stream URLs or content hashes. Guide input is bounded UTF-8 XMLTV with declared channel elements, full numeric timestamps with explicit UTC offsets, titles and stop times. DTD/entity declarations are rejected for safety; standard XMLTV feeds containing a DOCTYPE or partial time values are not accepted as-is. Provider/channel aliases must be manually reviewed; no name-based channel joins, no automatic inference of event assignments, and no cross-territory matches. The report evaluates a previously established relationship using the guide at the requested instant, not actual video content. Multiple simultaneous guide records are treated as conflicting. Exact normalized full participant names are required; generic programme titles, abbreviations and replays may produce false negatives. Matching titles may still produce false positives; manual viewing remains separate. An observation that a channel is listed is not playback proof.

## Validation gate

Before any integration, obtain a small permitted set of channel identity records and programme guides with documented provenance. Have a reviewer supply the exact event assignments and independently record actual programme outcomes. Compare guide consistency against those outcomes, track ambiguous/missing guide coverage and wrong matches, and measure changes across multiple times and regions. Do not use fixture test accuracy as evidence of production accuracy. Do not infer availability from an empty report or a listed channel.

## Limits at implementation

No real channel inventory or EPG partner has been provisioned. No running Ace engine or Windows playback test is available on SEBASTECH. No engine/API polling, network harvesting, automatic event discovery, live playback, UI, service deployment, or CI/release configuration is added. This lab is deliberately isolated from main and from Flutter. SQLite is local only. The current phase validates deterministic metadata handling, not real-world channel mapping reliability.
