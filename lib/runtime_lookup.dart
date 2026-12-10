/// Holds a bounded metadata lookup without exposing an unhandled asynchronous
/// error while independent preparation is underway. Call wait before adoption.
class RuntimeLookup {
  final Future<({Duration? value, Object? error, StackTrace? stack})> _result;
  RuntimeLookup._(this._result);

  factory RuntimeLookup.start(Future<Duration?> Function() lookup) {
    return RuntimeLookup._(Future<Duration?>.sync(lookup)
      .then<({Duration? value, Object? error, StackTrace? stack})>(
        (value) => (value:value,error:null,stack:null),
        onError:(Object error,StackTrace stack) =>
          (value:null,error:error,stack:stack)));
  }

  Future<Duration?> wait() async {
    final result=await _result;
    if(result.error!=null)Error.throwWithStackTrace(result.error!,result.stack!);
    return result.value;
  }
}
