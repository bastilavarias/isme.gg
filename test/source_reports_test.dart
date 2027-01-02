import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/source_reports.dart';

void main() {
  test('extractImdbId and extractInfoHash normalize valid IDs and reject junk', () {
    expect(SourceReports.extractImdbId(stateImdbId: 'tt21357150', mediaId: 'tmdb:movie:123'), 'tt21357150');
    expect(SourceReports.extractImdbId(stateImdbId: 'imdb:tt21357150:1:2'), 'tt21357150');
    expect(SourceReports.extractImdbId(mediaId: 'imdb:tt0133093:s1:e2'), 'tt0133093');
    expect(SourceReports.extractImdbId(stateImdbId: null, mediaId: 'tmdb:tv:999:s1:e1'), isNull);
    expect(SourceReports.extractImdbId(stateImdbId: 'bad'), isNull);

    expect(
      SourceReports.extractInfoHash('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA:0'),
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    expect(SourceReports.extractInfoHash('short:0'), isNull);
    expect(SourceReports.extractInfoHash(null), isNull);
  });

  test('report posts anonymous JSON payload and fails open on errors or non-HTTPS', () async {
    Map<String, dynamic>? received;
    var statusToReturn = HttpStatus.accepted;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      received = jsonDecode(body) as Map<String, dynamic>;
      req.response.statusCode = statusToReturn;
      req.response.write('{"ok":true,"distinctVotes":1,"demoted":false}');
      await req.response.close();
    });

    final url = 'http://127.0.0.1:${server.port}/v1/source-reports';
    final hash = '0123456789abcdef0123456789abcdef01234567';

    // Non-HTTPS rejected unless allowLocalHttp is true
    expect(
      await SourceReports.report(imdbId: 'tt21357150', infoHash: hash, endpoint: url),
      isFalse,
    );
    expect(received, isNull);

    // Valid loopback POST succeeds with exact JSON fields
    expect(
      await SourceReports.report(
        imdbId: 'imdb:tt21357150',
        infoHash: '$hash:0',
        reason: 'wrong_audio',
        endpoint: url,
        allowLocalHttp: true,
      ),
      isTrue,
    );
    expect(received, {
      'imdbId': 'tt21357150',
      'infoHash': hash,
      'reason': 'wrong_audio',
    });

    // Rate-limited (429) fails open and returns false without throwing
    statusToReturn = HttpStatus.tooManyRequests;
    expect(
      await SourceReports.report(
        imdbId: 'tt21357150',
        infoHash: hash,
        endpoint: url,
        allowLocalHttp: true,
      ),
      isFalse,
    );
  });
}
