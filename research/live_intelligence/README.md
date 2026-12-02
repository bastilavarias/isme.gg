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

## Phase 2: aggregate guide audit and retrospective benchmark

`python3 research/live_intelligence/lab.py --db /tmp/isme-live-research.sqlite audit-guide --provider demo-epg` reports the number of programme records, channels represented, time range, overlaps and internal gaps. It does not output a stream catalog.

`python3 research/live_intelligence/lab.py --db /tmp/isme-live-research.sqlite benchmark` compares guide consistency against independently supplied manual observations at their observation times. It counts correct, wrong and unavailable outcomes separately, excludes observations outside event windows or without explicit assignments, and reports precision and recall only when a denominator exists. These are descriptive retrospective metrics using the currently imported guide, not a prospective guarantee. Repeated samples can be correlated. Missing guides count as abstentions, and unavailable video is excluded from precision/recall.

### Real metadata smoke test, 2026-12-02

SEBASTECH requested the public Starlite TV developer page but received HTTP 403; no bypass attempted. A separate public third-party [BBC-EPG](https://github.com/dbghelp/BBC-EPG) XMLTV sample returned HTTP 200. In-memory import and aggregate guide audit succeeded: 557,531 bytes, 1,732 distinct programmes, 11 channels with programmes, zero overlapping records and zero internal gaps. The overall UTC schedule range was 2026-12-01 03:55 to 2026-12-06 18:58. Sample SHA-256: `85a5d68738f18cbb2ff7babbfcd38f87b6ac0c4708ae1eb4061f7395d3e1558b`. The sample was not committed, retained or turned into a channel inventory. Its metadata provenance is third-party, not independently verified against actual programming. Zero internal gaps do not establish complete temporal coverage or correctness. No manual observations were available, so real-world precision and recall remain undefined. This is a real format/ingestion test, not a sports mapping test.

## Phase 3: real sports metadata observations (2026-12-02)

These checks compare public programme metadata, not stream identifiers or actual video. SEBASTECH still has no Ace Stream engine listener, engine executable, ffmpeg or ffprobe on PATH. No engine or host dependencies were installed and no network inventory was collected.

- The public third-party BBC guide was imported in memory again (1,732 entries). Two UK Championship snooker programme blocks were present on December 2 UTC: afternoon and evening. The [official World Snooker Tour fixture schedule](https://www.wst.tv/match-centre/94fae9bf-0d43-4ea5-9b09-8bc3389f6c57) lists four individual matches, two concurrent per session. The guide titles contain none of the individual participant pairs. A check using the lab's existing exact participant predicate yields 0 of 4. This is a metadata scope mismatch, not four proven incorrect broadcasts or a live-playback benchmark. No channel-to-stream mappings are inferred.
- FIBA's [official coverage announcement](https://about.fiba.basketball/en/news/where-to-watch-the-fiba-u15-oceania-cups-2026) describes free official broadcasts of its 2026 U15 Oceania Cups. Its [official opening-day report](https://www.fiba.basketball/en/news/samoa-and-fiji-make-winning-starts-at-fiba-u15-oceania-cup) confirms Samoa versus Cook Islands concluded. A SEBASTECH request to the public YouTube oEmbed endpoint for that specific official broadcast returned HTTP 200, FIBA Basketball publisher name, a full-game title and iframe markup. Search metadata still showed a LIVE-prefixed title. The current publisher title and completed fixture report are consistent with a replay, not proof of current live playback.
- A separate oEmbed request for the scheduled Cook Islands versus Tonga broadcast also returned HTTP 200 and iframe markup, but the author and title were absent. This is insufficient evidence to verify publisher or programme identity. Neither video was decoded or independently observed on Windows, and regional playback availability was not tested.

Outcome: real schedule granularity and stale label limitations are demonstrated. Actual Ace channel observations, verified current programme playback, sports coverage accuracy and Windows integration remain unvalidated. A benchmark cannot report real-world precision/recall until independent manual outcomes exist. Do not treat HTTP success, iframe markup, or a title containing LIVE as playback evidence. No code or mapping rules changed in this phase.

## Phase 4: isolated runtime and transport checks (2026-12-02)

- The [official Linux distribution page](https://docs.acestream.net/products/) lists the Ubuntu 22.04/Python 3.10 archive. The official 3.2.11 amd64 archive returned HTTP 200, 77,019,795 bytes, SHA-256 `9b6bbd76a55e5a434641afae3b9cf8e6154ce1cf392152ec3aed5ac265432b2e` on two independent downloads. This is an observed digest, not a vendor-signed checksum. The compressed archive contained 408 members, 164,692,942 bytes of regular files. SEBASTECH is Ubuntu 24.04.4 with Python 3.12.3; no Python 3.10 executable was on PATH.
- A disposable official Python 3.10 Debian container was attempted with no network, non-root user, dropped capabilities, read-only root, bounded tmpfs, memory and CPU, no host mounts or ports. Docker rejected execution before Python started: `exec /usr/local/bin/python: operation not permitted`. The container never ran the Ace binary; no engine handshake or channel search was performed. The downloaded test image was removed, no persistent container or host package installed, and port 6878 remains unused. No security controls were disabled.
- The public test HLS URL in Ace's [broadcasting example](https://docs.acestream.net/broadcasting/get-started/) returned a master playlist (HTTP 200) with one variant. The referenced media playlist returned HTTP 404. This demonstrates why a master-playlist probe alone is insufficient, not a failure of the Ace P2P protocol itself.
- A legacy Apple HLS example hostname failed TLS hostname validation. No certificate bypass was attempted. A separate modern Apple Bip Bop developer test sample returned HTTP 200 for the master, media playlist, and first segment; the media playlist contained 181 segments and ENDLIST (VOD), and the first 65,536 bytes had valid MPEG-TS sync markers at offsets 0, 188, 376. This positive transport control proves delivery of media bytes, not decoded audio/video or live playback.

No actual Ace channel inventory, channel observations, or sports playback has been verified. Runtime validation remains blocked by the container launch failure; independent programme verification is still required. No new resolver or app changes.

## Validation gate

Before any integration, obtain a small permitted set of channel identity records and programme guides with documented provenance. Have a reviewer supply the exact event assignments and independently record actual programme outcomes. Compare guide consistency against those outcomes, track ambiguous/missing guide coverage and wrong matches, and measure changes across multiple times and regions. Do not use fixture test accuracy as evidence of production accuracy. Do not infer availability from an empty report or a listed channel.

## Limits at implementation

No real channel inventory or EPG partner has been provisioned. No running Ace engine or Windows playback test is available on SEBASTECH. No engine/API polling, network harvesting, automatic event discovery, live playback, UI, service deployment, or CI/release configuration is added. This lab is deliberately isolated from main and from Flutter. SQLite is local only. The current phase validates deterministic metadata handling and real XMLTV ingestion, not real-world channel mapping reliability. No live sports or Ace programme mapping has been validated.
