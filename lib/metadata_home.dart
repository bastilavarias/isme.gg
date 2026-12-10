import 'dart:convert';
import 'catalog_region.dart';

/// Strict metadata-only contract for the future shared Home adapter.
/// No playback IDs are derived here. Fixture envelopes are never presented
/// as production catalog data.
class MetadataHome {
  final String region;
  final List<MetadataShelf> shelves;
  const MetadataHome._(this.region,this.shelves);

  static MetadataHome parse(String body,{required String expectedRegion,
      bool allowFixture=false}){
    if(!CatalogRegion.supported(expectedRegion)||utf8.encode(body).length>256*1024){
      throw const FormatException('Invalid metadata request or size');
    }
    final envelope=jsonDecode(body);
    if(envelope is! Map<String,dynamic>||envelope['schema']!=1||
        !(envelope['mode']=='live'||(allowFixture&&envelope['mode']=='fixture'))){
      throw const FormatException('Unsupported metadata envelope');
    }
    final data=envelope['data'];
    if(data is! Map<String,dynamic>||data['region']!=expectedRegion||data['rows'] is! List){
      throw const FormatException('Metadata region mismatch');
    }
    final seen=<String>{};
    final shelves=<MetadataShelf>[];
    final rows=data['rows'] as List;
    if(rows.length>12)throw const FormatException('Too many shelves');
    const allowed={'trending','popular_movies','popular_tv','regional_movies','regional_tv','new_releases'};
    for(final row in rows){
      if(row is! Map<String,dynamic>)throw const FormatException('Invalid metadata shelf');
      final key=row['key'],label=row['label'],items=row['items'];
      if(key is! String||!allowed.contains(key)||!seen.add(key)||
          label is! String||label.trim().isEmpty||label.length>100||items is! List||items.length>40||
          (expectedRegion=='GLOBAL'&&key.startsWith('regional_'))){
        throw const FormatException('Invalid metadata shelf');
      }
      final titles=<MetadataTitle>[];
      final identities=<String>{};
      for(final item in items){
        if(item is! Map<String,dynamic>)throw const FormatException('Invalid metadata item');
        final kind=item['media_type'],id=item['id'];
        if((kind!='movie'&&kind!='tv')||id is! int||id<1||id>2147483647||
            ((key.endsWith('_movies')||key=='new_releases')&&kind!='movie')||
            (key.endsWith('_tv')&&kind!='tv')){
          throw const FormatException('Invalid metadata identity');
        }
        final label=(kind=='movie'?item['title']:item['name'])??(kind=='movie'?item['original_title']:item['original_name']);
        if(label is! String||label.trim().isEmpty||label.length>500)continue;
        if(identities.add('$kind:$id')){
          titles.add(MetadataTitle(kind as String,id,label));
        }
      }
      shelves.add(MetadataShelf(key,label,List.unmodifiable(titles)));
    }
    return MetadataHome._(expectedRegion,List.unmodifiable(shelves));
  }
}
class MetadataShelf {
  final String key,label;
  final List<MetadataTitle> items;
  const MetadataShelf(this.key,this.label,this.items);
}
class MetadataTitle {
  final String kind,title;
  final int id;
  const MetadataTitle(this.kind,this.id,this.title);
}
