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
    const allowed={'trending','popular_movies','popular_tv','regional_movies','regional_tv','new_releases','weekly_movies','weekly_tv'};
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
          String text(Object? value,int max)=>value is String?String.fromCharCodes(value.runes.take(max)):'';
          String image(Object? value,{String size='w342'})=>value is String&&RegExp(r'^/[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp)$').hasMatch(value)
            ?'https://image.tmdb.org/t/p/$size$value':'';
          titles.add(MetadataTitle(kind as String,id,label,
            poster:image(item['poster_path']),backdrop:image(item['backdrop_path'],size:'w780'),overview:text(item['overview'],2000),
            date:text(item[kind=='movie'?'release_date':'first_air_date'],10)));
        }
      }
      // Never present an incomplete list as a Top 10 or a local viewing ranking.
      final safeLabel=key=='weekly_movies'?(titles.length==10?'Top 10 movies this week · TMDB':'Weekly trending movies · TMDB'):
        key=='weekly_tv'?(titles.length==10?'Top 10 TV shows this week · TMDB':'Weekly trending TV · TMDB'):
        key=='regional_movies'?'Movies from ${CatalogRegion.labels[expectedRegion]}':
        key=='regional_tv'?'TV from ${CatalogRegion.labels[expectedRegion]}':label;
      shelves.add(MetadataShelf(key,safeLabel,List.unmodifiable(titles)));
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
  final String poster,backdrop,overview,date;
  const MetadataTitle(this.kind,this.id,this.title,{this.poster='',this.backdrop='',this.overview='',this.date=''});
}
