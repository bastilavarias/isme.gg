import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/subtitle_text.dart';

void main(){
  test('accepts SRT BOM and WebVTT, rejects malformed and oversized files',(){
    final srt=normalizeSubtitleText('\uFEFF1\r\n00:00:01,000 --> 00:00:04,000\r\nHello\r\n');
    expect(srt,startsWith('WEBVTT'));
    expect(srt,contains('00:00:01.000'));
    expect(normalizeSubtitleText(srt),contains('Hello'));
    expect(()=>normalizeSubtitleText('invalid'),throwsFormatException);
    expect(()=>normalizeSubtitleText('a'*(768*1024+1)),throwsFormatException);
  });
}
