import 'ace_live.dart';
import 'sports_catalog.dart';

/// Schedule names are lookup hints, never proof of event coverage, regional
/// identity, playback availability or authorization.
class EventBroadcastDiscovery {
  const EventBroadcastDiscovery(this.search);
  final Future<List<AceLiveResult>> Function(String) search;

  static List<String> queries(Iterable<BroadcasterListing> listings){
    final seen=<String>{};
    return [
      for(final listing in listings)
        if(listing.isLinearCandidate&&listing.name.trim().isNotEmpty&&listing.name.trim().length<=120&&
          seen.add(listing.name.trim().toLowerCase()))listing.name.trim(),
    ];
  }

  static List<AceLiveResult> uniqueResults(Iterable<AceLiveResult> results){
    final rows=<String,AceLiveResult>{};
    for(final row in results){
      if(!AceLiveClient.validHash(row.infohash))continue;
      rows.update(row.infohash.toLowerCase(),(old)=>row.status==2?row:old,ifAbsent:()=>row);
    }
    return rows.values.take(100).toList(growable:false);
  }

  static String _name(String value)=>value.toLowerCase().trim().replaceAll(RegExp(r'\s+'),' ');
  static bool matchesIdentity(BroadcasterListing listing,AceLiveResult result){
    if(!listing.isLinearCandidate||_name(listing.name)!=_name(result.name))return false;
    // Compare ISO-style territory codes only when both providers supply them.
    // A missing region cannot establish a match; keep results unverified.
    final country=listing.country?.trim().toLowerCase();
    if(country!=null&&RegExp(r'^[a-z]{2}$').hasMatch(country)&&result.countries.isNotEmpty){
      if(!result.countries.contains(country))return false;
    }
    return true;
  }

  /// Use listed channel names exactly as supplied. Do not infer aliases,
  /// countries, or game coverage from a channel search result.
  Future<List<AceLiveResult>> discover(List<BroadcasterListing> listings,{bool Function()? cancelled})async{
    final terms=queries(listings).take(6).toList();
    if(terms.isEmpty)return [];
    final rows=<AceLiveResult>[];
    var completed=0;
    for(var i=0;i<terms.length;i+=2){
      if(cancelled?.call()==true)return [];
      final batch=await Future.wait(terms.skip(i).take(2).map((term)async{
        try{
          final found=await search(term);
          completed++;
          return found.where((row)=>listings.any((listing)=>matchesIdentity(listing,row))).toList(growable:false);
        }catch(_){return <AceLiveResult>[];}
      }));
      if(cancelled?.call()==true)return [];
      rows.addAll(batch.expand((items)=>items).where((row)=>
        !RegExp(r'\b(replay|highlights|recap|recorded)\b',caseSensitive:false).hasMatch(row.name)));
    }
    if(completed==0)throw StateError('Search unavailable');
    return uniqueResults(rows);
  }
}
