import copy
import datetime as dt
import unittest
from build_live_catalog import compile_catalog

NOW = dt.datetime(2026, 12, 2, 1, tzinfo=dt.timezone.utc)
REF = "https://publisher.example/permissions"


def inventory():
    return {
        "version": 1,
        "channels": [
            {"id": "community", "label": "Community Sports", "protocol": "hls",
             "url": "https://publisher.example/live.m3u8", "nativePlayback": True,
             "authorizationReference": REF, "broadcasterKey": "thesportsdb-channel:12"},
            {"id": "community", "label": "Community P2P", "protocol": "ace",
             "infohash": "a" * 40, "nativePlayback": True,
             "peerRedistribution": True, "authorizationReference": REF},
        ],
        "broadcasts": [{
            "contentId": "fixture", "leagueId": "4387",
            "eventKeys": ["espn-nba:123", "thesportsdb:456"],
            "channelIds": ["community"], "startsAt": "2026-12-02T00:30:00Z",
            "endsAt": "2026-12-02T03:30:00Z", "expiresAt": "2026-12-02T04:00:00Z",
            "nativePlayback": True, "peerRedistribution": True,
            "authorizationReference": REF,
        }],
    }


class CatalogTests(unittest.TestCase):
    def test_compiles_existing_client_contract(self):
        result = compile_catalog(inventory(), NOW)
        self.assertEqual(result["version"], 3)
        self.assertIn('tvg-id="community" native-playback="true"', result["channelCatalog"])
        self.assertIn('broadcaster-key="thesportsdb-channel:12"', result["channelCatalog"])
        self.assertIn('peer-redistribution="true"', result["channelCatalog"])
        self.assertEqual(result["broadcasts"][0]["eventKeys"], ["espn-nba:123", "thesportsdb:456"])
        self.assertNotIn("authorizationReference", result["broadcasts"][0])

    def test_empty_inventory_rejected(self):
        for field in ("channels", "broadcasts"):
            data = inventory()
            data[field] = []
            with self.assertRaises(ValueError):
                compile_catalog(data, NOW)

    def test_rejects_bad_channel(self):
        for field, value in (
            ("nativePlayback", False), ("authorizationReference", None),
            ("url", "https://publisher.example/live.m3u8?token=private"),
            ("url", "http://publisher.example/live.m3u8"),
            ("url", "https://publisher.example/live.mpd"),
            ("label", "Bad\n#EXTINF"),
        ):
            with self.subTest(field=field, value=value):
                data = inventory()
                data["channels"][0][field] = value
                with self.assertRaises(ValueError):
                    compile_catalog(data, NOW)

    def test_rejects_unmapped_wrong_competition_or_expired_event(self):
        for field, value in (
            ("channelIds", ["unknown"]), ("eventKeys", ["espn-nfl:123"]),
            ("endsAt", "2026-12-02T00:59:00Z"),
            ("expiresAt", "2026-12-02T02:00:00Z"),
            ("nativePlayback", False), ("authorizationReference", None),
        ):
            with self.subTest(field=field, value=value):
                data = inventory()
                data["broadcasts"][0][field] = value
                with self.assertRaises(ValueError):
                    compile_catalog(data, NOW)

    def test_peer_opt_in_at_channel_and_event(self):
        data = inventory()
        data["channels"][1]["peerRedistribution"] = False
        with self.assertRaises(ValueError):
            compile_catalog(data, NOW)
        data = inventory()
        data["channels"].pop(0)
        data["broadcasts"][0]["peerRedistribution"] = False
        with self.assertRaises(ValueError):
            compile_catalog(data, NOW)

    def test_duplicate_content_or_source_rejected(self):
        data = inventory()
        data["broadcasts"].append(copy.deepcopy(data["broadcasts"][0]))
        with self.assertRaises(ValueError):
            compile_catalog(data, NOW)
        data = inventory()
        data["channels"].append(copy.deepcopy(data["channels"][0]))
        with self.assertRaises(ValueError):
            compile_catalog(data, NOW)


if __name__ == "__main__":
    unittest.main()
