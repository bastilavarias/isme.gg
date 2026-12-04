class DesktopEpisode {
  final int season,number;
  final String title,id,thumbnail,description,airDate;
  const DesktopEpisode(this.season,this.number,this.title,this.id,
    {this.thumbnail='',this.description='',this.airDate=''});
}

/// Use the catalog's explicit episode order, never invent an episode number.
/// Specials are not inserted between regular seasons.
DesktopEpisode? nextDesktopEpisode(List<DesktopEpisode> episodes,String current){
  final ordered=episodes.where((e)=>e.season>0&&e.number>0).toList()
    ..sort((a,b)=>a.season==b.season?a.number.compareTo(b.number):a.season.compareTo(b.season));
  final index=ordered.indexWhere((e)=>e.id==current);
  if(index<0)return null;
  final now=ordered[index];
  for(final e in ordered.skip(index+1)){
    if(e.season>now.season||e.season==now.season&&e.number>now.number)return e;
  }
  return null;
}
