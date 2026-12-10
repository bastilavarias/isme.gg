import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/runtime_lookup.dart';
import 'package:ismegg/media_identity.dart';

void main(){
  test('runtime lookup overlaps independent preparation and gates validation',()async{
    final metadata=Completer<Duration?>();
    var prepared=false;
    final pending=RuntimeLookup.start(()=>metadata.future);
    await Future<void>.value();
    prepared=true;
    expect(prepared,isTrue);
    metadata.complete(const Duration(hours:3));
    final expected=await pending.wait();
    expect(MediaIdentity.runtimeRejection(expected,const Duration(hours:1)),'Movie runtime mismatch');
    expect(MediaIdentity.runtimeRejection(expected,const Duration(hours:3)),isNull);
  });
  test('early identity errors survive deferred wait without becoming unknown',()async{
    final pending=RuntimeLookup.start(()=>Future<Duration?>.error(const FormatException('Movie metadata identity mismatch')));
    await Future<void>.delayed(Duration.zero);
    await expectLater(pending.wait(),throwsFormatException);
  });
  test('unavailable runtime retains the existing explicit unverified behavior',()async{
    final pending=RuntimeLookup.start(()=>Future<Duration?>.value(null));
    expect(await pending.wait(),isNull);
  });
}
