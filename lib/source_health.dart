/// Small, session-local reliability ledger. Keys are stable source identities,
/// not mutable indexes. Unknown or unreported seed counts are not hard failures.
class SourceHealth {
  final _scores=<String,int>{};
  void record(String? key,{required bool successful}){
    if(key==null)return;
    final old=_scores.remove(key)??0;
    _scores[key]=(old+(successful?2:-3)).clamp(-6,4).toInt();
    if(_scores.length>128)_scores.remove(_scores.keys.first);
  }
  int score(Map<String,dynamic> row){
    final observed=_scores[row['downloadKey']]??0;
    final seeders=(row['seeders'] as num?)?.toInt()??0;
    final limited=row['codecSupportHint']=='LIMITED';
    return observed*10+(seeders>0?8:0)-(limited?100:0);
  }
  List<Map<String,dynamic>> rank(Iterable<Map<String,dynamic>> rows,{bool preserveQuality=false}){
    final list=rows.toList();
    final original={for(var i=0;i<list.length;i++)list[i]:i};
    final qualityOrder=<Object?,int>{};
    for(final row in list){qualityOrder.putIfAbsent(row['quality'],()=>qualityOrder.length);}
    list.sort((a,b){
      if(preserveQuality){
        final q=qualityOrder[a['quality']]!.compareTo(qualityOrder[b['quality']]!);
        if(q!=0)return q;
      }
      final health=score(b).compareTo(score(a));
      return health!=0?health:original[a]!.compareTo(original[b]!);
    });
    return list;
  }
}
