import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/catalog_region.dart';

void main(){
  test('locale is only a suggestion and unsupported locales fall back to Global',()async{
    SharedPreferences.setMockInitialValues({'isme-provider-country':'PH'});
    final prefs=await SharedPreferences.getInstance();
    expect(CatalogRegion.current(prefs,localeCountry:'jp'),'JP');
    expect(CatalogRegion.current(prefs,localeCountry:'XX'),'GLOBAL');
    expect(CatalogRegion.current(prefs),'GLOBAL');
    await CatalogRegion.choose(prefs,'KR');
    expect(CatalogRegion.current(prefs,localeCountry:'PH'),'KR');
    expect(prefs.getString('isme-provider-country'),'PH');
    await expectLater(CatalogRegion.choose(prefs,'XX'),throwsArgumentError);
    expect(CatalogRegion.current(prefs),'KR');
  });
}
