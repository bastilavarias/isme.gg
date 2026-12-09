import 'package:video_player/video_player.dart';

/// Shared SRT/WebVTT normalization, with explicit limits and cue validation.
String normalizeSubtitleText(String raw){
  if(raw.length>768*1024)throw const FormatException('Subtitle too large');
  var normalized=raw.replaceFirst('\uFEFF','').replaceAll('\r\n','\n').replaceAll('\r','\n').trim();
  if(!normalized.startsWith('WEBVTT')){
    normalized='WEBVTT\n\n'+normalized.replaceAllMapped(
      RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})'),(m)=>m[1]!+'.'+m[2]!);
  }
  normalized+='\n\n';
  if(WebVTTCaptionFile(normalized).captions.isEmpty)throw const FormatException('No readable subtitle cues');
  return normalized;
}
