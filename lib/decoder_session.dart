import 'media_identity.dart';

/// Reuse only the exact ready engine generation and file.
class ReadyDecoderSession {
  final String path,fileIdentity;
  final int source;
  const ReadyDecoderSession._(this.path,this.fileIdentity,this.source);

  static ReadyDecoderSession? capture(Map<String,dynamic> state,String id,
      {required bool manual,required int source}){
    if(!MediaIdentity.readyFor(state,id,manual:manual)||state['selectedSource']!=source)return null;
    final path=state['streamUrl'],identity=state['fileIdentity'];
    if(path is! String||!RegExp(r'^/stream/video\?session=[0-9]+$').hasMatch(path)||
       identity is! String||!RegExp(r'^[a-fA-F0-9]{40}:[0-9]+:[1-9][0-9]*$').hasMatch(identity))return null;
    return ReadyDecoderSession._(path,identity,source);
  }

  bool matches(Map<String,dynamic> state,String id,{required bool manual,required bool direct}){
    final current=capture(state,id,manual:manual,source:source);
    if(current==null||current.path!=path||current.fileIdentity!=fileIdentity)return false;
    if(!direct)return true;
    final uri=Uri.tryParse(state['directUri']?.toString()??'');
    return uri!=null&&uri.scheme=='content'&&uri.host.endsWith('.directmedia')&&
      uri.pathSegments.length==2&&uri.pathSegments.first.isNotEmpty&&
      uri.pathSegments.last==Uri.parse(path).queryParameters['session'];
  }
}
