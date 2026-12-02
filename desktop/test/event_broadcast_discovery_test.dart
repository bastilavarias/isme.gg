import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/ace_live.dart';
import 'package:ismegg_desktop/event_broadcast_discovery.dart';
import 'package:ismegg_desktop/sports_catalog.dart';

void main(){
  const listings=[
    BroadcasterListing(name:'Community Sports',provider:'Example',country:'US'),
    BroadcasterListing(name:'Community Sports',provider:'Other',market:'home'),
    BroadcasterListing(name:'Community Regional',provider:'Example',country:'Canada'),
  ];
  const channel=AceLiveResult(name:'Community Sports',infohash:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',status:2);
  const regional=AceLiveResult(name:'Community Regional',infohash:'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',status:2);

  test('queries use channel names, not display labels or event titles',(){
    expect(EventBroadcastDiscovery.queries(listings),['Community Sports','Community Regional']);
  });
  test('all scheduled names are checked and duplicate results removed',()async{
    final queries=<String>[];
    final result=await EventBroadcastDiscovery((term)async{
      queries.add(term);
      return term=='Community Sports'?[channel]:[channel,regional];
    }).discover(listings);
    expect(queries,['Community Sports','Community Regional']);
    expect(result,[channel,regional]);
  });
  test('no metadata means no automatic query',()async{
    final result=await EventBroadcastDiscovery((_)async=>throw StateError('unexpected query')).discover([]);
    expect(result,isEmpty);
  });
  test('partial failures do not discard successful results',()async{
    final result=await EventBroadcastDiscovery((term)async{
      if(term=='Community Sports')throw StateError('unavailable');
      return [regional];
    }).discover(listings);
    expect(result,[regional]);
  });
  test('invalid identifiers are discarded',(){
    expect(EventBroadcastDiscovery.uniqueResults([
      channel,const AceLiveResult(name:'Invalid',infohash:'bad',status:2),channel,
    ]),[channel]);
  });
}
