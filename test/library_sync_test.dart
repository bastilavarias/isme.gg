import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:ismegg/catalog_region.dart';
import 'package:ismegg/library_sync.dart';
import 'package:ismegg/profile_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('export/import merges bookmarks and watch history without wiping local items', () async {
    // Source device (Phone)
    SharedPreferences.setMockInitialValues({});
    final phonePrefs = await SharedPreferences.getInstance();
    final phoneStore = ProfileStore(phonePrefs);
    await phoneStore.initialize();
    final phoneProfile = await phoneStore.create('Basti', 'isme', 'PH');
    final phoneScoped = ProfilePreferences(phoneStore, phoneProfile.id);
    await phoneScoped.setString('bookmarks-v1', jsonEncode([
      {'id': 'imdb:tt21357150', 'title': 'Avengers: Doomsday'},
      {'id': 'imdb:tt0133093', 'title': 'The Matrix'},
    ]));
    await phoneScoped.setString('watch-v1', jsonEncode([
      {'id': 'imdb:tt21357150', 'position': 1800},
    ]));
    await phoneScoped.setBool(AppPreferences.autoplayKey, false);

    final snapshot = LibrarySyncSnapshot.exportFrom(phoneStore);
    final encoded = snapshot.encode();
    final decoded = LibrarySyncSnapshot.decode(encoded);
    expect(decoded.profiles.length, 1);
    expect(decoded.profiles.first.profile.name, 'Basti');

    // Target device (TV) already has the same profile with a local-only bookmark
    SharedPreferences.setMockInitialValues({
      ProfileStore.initializedKey: true,
      ProfileStore.registryKey: jsonEncode([
        {'id': phoneProfile.id, 'name': 'Basti Old', 'avatar': 'latte'},
      ]),
      'isme-profile-v2:${phoneProfile.id}:bookmarks-v1': jsonEncode([
        {'id': 'imdb:tt0468569', 'title': 'The Dark Knight'},
        {'id': 'imdb:tt21357150', 'title': 'Old Doomsday Title'},
      ]),
    });
    final tvPrefs = await SharedPreferences.getInstance();
    final tvStore = ProfileStore(tvPrefs);

    final res = await LibrarySync.importSnapshot(tvStore, decoded);
    expect(res.profilesImported, 1);
    expect(res.profilesSkipped, 0);
    expect(tvStore.profiles.single.name, 'Basti');
    expect(tvStore.profiles.single.avatar, 'isme');

    final tvScoped = ProfilePreferences(tvStore, phoneProfile.id);
    expect(tvScoped.getString(CatalogRegion.preferenceKey), 'PH');
    expect(tvScoped.getBool(AppPreferences.autoplayKey), isFalse);
    final bookmarks = (jsonDecode(tvScoped.getString('bookmarks-v1')!) as List)
        .cast<Map<String, dynamic>>();
    expect(bookmarks.map((b) => b['id']), [
      'imdb:tt21357150',
      'imdb:tt0133093',
      'imdb:tt0468569',
    ]);
    expect(bookmarks.first['title'], 'Avengers: Doomsday');
  });

  test('SyncPairCode validates LAN-only hosts and rejects public IPs', () {
    const valid = SyncPairCode(
      host: '192.168.1.42',
      port: 54321,
      pin: '123456',
      token: '0123456789abcdef0123456789abcdef',
    );
    final parsed = SyncPairCode.parse(valid.toQrUri().toString());
    expect(parsed.host, '192.168.1.42');
    expect(parsed.port, 54321);
    expect(parsed.pin, '123456');

    expect(
      () => SyncPairCode.parse(
        'isme-sync://v1?host=8.8.8.8&port=8080&pin=123456&token=0123456789abcdef0123456789abcdef',
      ),
      throwsFormatException,
    );
    expect(
      () => SyncPairCode.parse(
        'isme-sync://v1?host=192.168.1.42&port=8080&pin=abc&token=0123456789abcdef0123456789abcdef',
      ),
      throwsFormatException,
    );
  });

  test('LAN LibrarySyncServer accepts valid PIN/token and rejects wrong PIN', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = ProfileStore(prefs);
    await store.initialize();
    final profile = await store.create('Phone User', 'mocha', 'US');
    final snapshot = LibrarySyncSnapshot.exportFrom(store);

    // Clear target store before starting receiver
    SharedPreferences.setMockInitialValues({});
    final targetPrefs = await SharedPreferences.getInstance();
    final targetStore = ProfileStore(targetPrefs);
    await targetStore.initialize();

    LibrarySyncResult? received;
    final server = await LibrarySyncServer.start(
      targetStore,
      bindAddress: InternetAddress.loopbackIPv4,
      onReceived: (r) => received = r,
    );
    addTearDown(server.close);

    // Wrong PIN must be rejected with 401
    final wrongPin = SyncPairCode(
      host: server.pairCode.host,
      port: server.pairCode.port,
      pin: server.pairCode.pin == '000000' ? '111111' : '000000',
      token: server.pairCode.token,
    );
    await expectLater(
      LibrarySyncClient.pushSnapshot(wrongPin, snapshot),
      throwsA(isA<HttpException>()),
    );
    expect(targetStore.profiles, isEmpty);

    // Correct QR pair code succeeds
    final qrCode = SyncPairCode.parse(server.pairCode.toQrUri().toString());
    final pushRes = await LibrarySyncClient.pushSnapshot(qrCode, snapshot);
    expect(pushRes.profilesImported, 1);
    expect(received?.profilesImported, 1);
    expect(targetStore.profiles.single.id, profile.id);
    expect(targetStore.profiles.single.name, 'Phone User');
  });
}
