import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/playback_recovery.dart';

void main(){
  test('storage rejection tries a smaller source without repeating attempts',(){
    final budget=RecoveryBudget()..record(0);
    final candidates=<Map<String,dynamic>>[
      {'index':0,'bytes':3000},
      {'index':1,'bytes':2500},
      {'index':2,'bytes':800},
      {'index':3,'bytes':500},
    ];
    int? next({bool manual=false})=>budget.nextForStorage(current:0,availableBytes:1000,
      candidates:candidates,manualSource:manual);
    expect(next(manual:true),isNull);
    expect(next(),2);
    budget.record(2);
    expect(next(),3);
    budget.record(3);
    expect(next(),isNull);
  });
  test('unknown storage and unverified size hints do not trigger automatic retries',(){
    final budget=RecoveryBudget()..record(0);
    expect(budget.nextForStorage(current:0,availableBytes:0,
      candidates:[{'index':1,'bytes':500}],manualSource:false),isNull);
    expect(budget.nextForStorage(current:0,availableBytes:1000,
      candidates:[{'index':1,'bytes':null}],manualSource:false),isNull);
  });
}
