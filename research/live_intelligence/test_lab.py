import copy
import sqlite3
import unittest
from lab import audit_guide, benchmark, connect, import_registry, import_xmltv, report, stamp


START = "2026-12-02T01:00:00Z"
END = "2026-12-02T03:00:00Z"
AT = stamp("2026-12-02T02:00:00Z")
REGISTRY = {
    "version": 1,
    "channels": [
        {"id": "community-ph", "name": "Community Sports PH", "territory": "PH",
         "evidence": "Synthetic publisher-approved identity fixture"},
        {"id": "community-gb", "name": "Community Sports GB", "territory": "GB",
         "evidence": "Synthetic separate regional service"},
    ],
    "channel_aliases": [
        {"provider": "fixture-guide", "external_id": "community.ph",
         "channel_id": "community-ph", "evidence": "Reviewed test crosswalk"},
        {"provider": "fixture-guide", "external_id": "community.gb",
         "channel_id": "community-gb", "evidence": "Reviewed test crosswalk"},
    ],
    "sports_events": [
        {"id": "fixture:1", "home": "Community Blue", "away": "Community Gold",
         "starts": START, "ends": END, "evidence": "Synthetic sports fixture"},
    ],
    "event_broadcasts": [
        {"event_id": "fixture:1", "channel_id": "community-ph",
         "evidence": "Explicit test broadcast assignment"},
        {"event_id": "fixture:1", "channel_id": "community-gb",
         "evidence": "Explicit test broadcast assignment"},
    ],
}


def xml(*titles):
    programmes = "".join(
        '<programme channel="community.ph" start="20261202090000 +0800" '
        'stop="20261202110000 +0800"><title>' + title + '</title></programme>'
        for title in titles
    )
    return ('<tv><channel id="community.ph"><display-name>Community Sports</display-name>'
            '</channel><channel id="community.gb"><display-name>Community Sports</display-name>'
            '</channel>' + programmes + '</tv>').encode()


class ResearchTests(unittest.TestCase):
    def setUp(self):
        self.db = connect(":memory:")
        self.addCleanup(self.db.close)
        import_registry(self.db, REGISTRY)

    def load(self, *titles):
        return import_xmltv(self.db, xml(*titles), "fixture-guide", "Synthetic programme guide")

    def outcome(self, territory="PH"):
        return report(self.db, "fixture:1", AT, territory)["results"][0]["guide_status"]

    def test_valid_guide_and_timezone_conversion(self):
        self.assertEqual(self.load("Community Blue vs Community Gold"), 1)
        self.assertEqual(self.outcome(), "guide_consistent")
        self.assertEqual(self.outcome("GB"), "guide_missing")

    def test_missing_epg(self):
        self.assertEqual(self.outcome(), "guide_missing")

    def test_wrong_programme(self):
        self.load("Community Sports News")
        self.assertEqual(self.outcome(), "guide_conflict")

    def test_replay_not_live_coverage(self):
        self.load("Replay: Community Blue vs Community Gold")
        self.assertEqual(self.outcome(), "guide_conflict")

    def test_overlapping_programmes_are_ambiguous(self):
        self.load("Community Blue vs Community Gold", "Community Sports News")
        self.assertEqual(self.outcome(), "guide_conflict")

    def test_partial_team_name_not_match(self):
        self.load("Community Blueberry vs Community Gold")
        self.assertEqual(self.outcome(), "guide_conflict")

    def test_outside_event_window(self):
        with self.assertRaises(ValueError):
            report(self.db, "fixture:1", stamp(END), "PH")

    def test_unknown_territory_no_assignment(self):
        self.assertEqual(report(self.db, "fixture:1", AT, "US")["results"], [])

    def test_duplicate_import_is_idempotent(self):
        import_registry(self.db, REGISTRY)
        self.load("Community Blue vs Community Gold")
        self.load("Community Blue vs Community Gold")
        self.assertEqual(self.db.execute("SELECT count(*) FROM programmes").fetchone()[0], 1)

    def test_alias_conflict_atomic(self):
        broken = copy.deepcopy(REGISTRY)
        broken["channels"].append({"id": "new", "name": "New", "territory": "PH", "evidence": "Test"})
        broken["channel_aliases"][0]["channel_id"] = "community-gb"
        with self.assertRaises(ValueError):
            import_registry(self.db, broken)
        self.assertIsNone(self.db.execute("SELECT id FROM channels WHERE id='new'").fetchone())

    def test_invalid_xmltv_and_dtd(self):
        with self.assertRaises(ValueError):
            import_xmltv(self.db, b'<!DOCTYPE tv [<!ENTITY x "bad">]><tv/>', "fixture-guide", "test")
        with self.assertRaises(ValueError):
            import_xmltv(self.db, xml("Event").replace(b" +0800", b""), "fixture-guide", "test")

    def test_undeclared_channel_rejected(self):
        with self.assertRaises(ValueError):
            import_xmltv(self.db, xml("Event").replace(b'channel="community.ph"', b'channel="unknown"'),
                         "fixture-guide", "test")

    def test_observation_not_proof_of_playback(self):
        import_registry(self.db, {"version": 1, "observations": [{
            "channel_id": "community-ph", "observed": START, "outcome": "listed", "evidence": "Synthetic observation"
        }]})
        self.load("Community Blue vs Community Gold")
        self.assertIsNone(report(self.db, "fixture:1", AT, "PH")["results"][0]["manual_validation"])

    def test_manual_validation_separate_from_guide(self):
        import_registry(self.db, {"version": 1, "validation_results": [{
            "event_id": "fixture:1", "channel_id": "community-ph", "observed": START,
            "outcome": "wrong", "evidence": "Synthetic manual viewing result"
        }]})
        self.load("Community Blue vs Community Gold")
        row = report(self.db, "fixture:1", AT, "PH")["results"][0]
        self.assertEqual(row["guide_status"], "guide_consistent")
        self.assertEqual(row["manual_validation"]["outcome"], "wrong")

    def test_invalid_time_and_playback_reference_rejected(self):
        with self.assertRaises(ValueError):
            stamp("2026-12-02T01:00:00")
        with self.assertRaises(ValueError):
            import_registry(self.db, {"version": 1, "channels": [{
                "id": "test", "name": "https://example.invalid/live.m3u8", "territory": "PH", "evidence": "test"
            }]})

    def test_empty_benchmark_has_no_accuracy_estimate(self):
        result = benchmark(self.db)
        self.assertEqual(result["evaluated_observations"], 0)
        self.assertIsNone(result["precision_among_viewable_consistent_samples"])
        self.assertIsNone(result["recall_among_observed_correct_programmes"])

    def test_benchmark_uses_manual_outcomes_and_separates_unavailable(self):
        self.load("Community Blue vs Community Gold")
        def sample(channel, time, outcome):
            return {"event_id": "fixture:1", "channel_id": channel,
                    "observed": time, "outcome": outcome, "evidence": "Synthetic review"}
        import_registry(self.db, {"version": 1, "validation_results": [
            sample("community-ph", "2026-12-02T01:10:00Z", "correct"),
            sample("community-ph", "2026-12-02T01:20:00Z", "wrong"),
            sample("community-ph", "2026-12-02T01:30:00Z", "unavailable"),
            sample("community-gb", "2026-12-02T01:10:00Z", "correct"),
            sample("community-ph", END, "correct"),
        ]})
        result = benchmark(self.db)
        self.assertEqual(result["manual_observations"], 5)
        self.assertEqual(result["evaluated_observations"], 4)
        self.assertEqual(result["excluded_observations"]["outside_event_window"], 1)
        self.assertEqual(result["unavailable_observations"], 1)
        self.assertEqual(result["precision_among_viewable_consistent_samples"], 0.5)
        self.assertEqual(result["recall_among_observed_correct_programmes"], 0.5)

    def test_guide_audit_counts_overlap_and_internal_gap(self):
        self.load("Community Blue vs Community Gold", "Community Sports News")
        self.db.execute("INSERT INTO programmes VALUES (?,?,?,?,?,?)",
                        ("fixture-guide", "community.ph", stamp(END)+60,
                         stamp(END)+120, "Later programme", "Synthetic test"))
        result = audit_guide(self.db, "fixture-guide")
        self.assertEqual(result["programme_count"], 3)
        self.assertEqual(result["channels_with_programmes"], 1)
        self.assertEqual(result["overlapping_records"], 1)
        self.assertEqual(result["internal_gap_count"], 1)
        self.assertEqual(result["internal_gap_seconds"], 60)

    def test_missing_channel_foreign_key(self):
        with self.assertRaises(sqlite3.IntegrityError):
            import_registry(self.db, {"version": 1, "event_broadcasts": [{
                "event_id": "fixture:1", "channel_id": "absent", "evidence": "test"
            }]})


if __name__ == "__main__":
    unittest.main()
