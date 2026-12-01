/// Classify native player diagnostics without retaining potentially private
/// media URLs, credentials, or the raw engine response.
String describeLiveMediaError(String message){
  final lower=message.toLowerCase();
  if(RegExp(r'\b(?:401|403)\b|unauthorized|forbidden|access denied').hasMatch(lower)){
    return 'The media request was denied.';
  }
  if(RegExp(r'\b404\b|not found').hasMatch(lower))return 'The media or a segment was not found.';
  if(RegExp(r'\b(?:500|502|503|504)\b|server error').hasMatch(lower))return 'The media endpoint returned a server error.';
  if(RegExp(r'timed?\s*out|timeout').hasMatch(lower))return 'The media request timed out.';
  if(RegExp(r'connection refused|connection reset|broken pipe|network unreachable').hasMatch(lower)){
    return 'The media connection failed.';
  }
  if(RegExp(r'decoder|decoding|codec').hasMatch(lower))return 'The player reported a codec or decoding error.';
  if(RegExp(r'no video|no audio|no streams|no tracks|invalid data|demux|unrecognized file format').hasMatch(lower)){
    return 'The player could not identify or read a media track.';
  }
  if(RegExp(r'end of file|unexpected eof|\beof\b').hasMatch(lower))return 'The media stream ended.';
  if(RegExp(r'failed to open|error opening|could not open').hasMatch(lower))return 'The player could not open the media endpoint.';
  return 'The native media player reported an error.';
}

/// A play request or a single initial timestamp is not evidence of playback.
class LivePlaybackProgress {
  Duration? _previous;
  bool advanced=false;
  bool observe(Duration position){
    final previous=_previous;
    _previous=position;
    if(previous!=null&&position>previous)advanced=true;
    return advanced;
  }
  void reset(){_previous=null;advanced=false;}
}
