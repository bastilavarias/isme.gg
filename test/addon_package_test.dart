import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/addons/addon_package.dart';

void main(){
  test('numeric version ordering and unsafe versions',(){
    expect(compareAddonVersions('0.0.10','0.0.2'),greaterThan(0));
    expect(validAddonVersion('../a'),isFalse);
    expect(validAddonVersion('01.2.3'),isFalse);
  });
  test('reject invalid archive',(){
    expect(()=>readAddonHtml(Uint8List(120)),throwsFormatException);
  });
  test('reject unsigned registry',()async{
    await expectLater(AddonPackage.verifyRegistry(jsonEncode({'payload':base64Encode(utf8.encode('{}')),'signature':base64Encode(List.filled(64,0))})),throwsFormatException);
  });
}
