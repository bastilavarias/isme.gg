import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Provider metadata is a hint, not a measured decoder resolution.
const qualityOrder=['4320p','2160p','1440p','1080p','720p','576p','540p','480p','360p','240p','144p','Unknown'];
String sourceQuality(Map row){
  final q=row['quality']?.toString().trim().toLowerCase()??'';
  if(q=='4k')return '2160p';
  if(q=='8k')return '4320p';
  return qualityOrder.contains(q)?q:'Unknown';
}
List<Map<String,dynamic>> qualityCandidates(Iterable<dynamic> rows,String? quality){
  return rows.whereType<Map>().map((r)=>Map<String,dynamic>.from(r))
    .where((r)=>r['index'] is int && (quality==null||sourceQuality(r)==quality)).toList();
}
String? sourceKey(Iterable<dynamic> rows,int index){
  final matches=qualityCandidates(rows,null).where((r)=>r['index']==index).toList();
  if(matches.length!=1)return null;
  final key=matches.single['downloadKey'];
  return key is String&&RegExp(r'^[a-f0-9]{40}:(?:-1|[0-9]{1,10})$').hasMatch(key)?key:null;
}
class QualityChoice{
  final String? quality;
  final int index;
  final bool exact;
  final String? key;
  const QualityChoice(this.quality,this.index,{this.exact=false,this.key});
  /// Never reinterpret a menu's old index against a different snapshot.
  int? indexIn(Iterable<dynamic> rows) {
    if(key==null)return null;
    final matches=qualityCandidates(rows,null).where((r)=>r['downloadKey']==key).toList();
    if(matches.length!=1)return null;
    if(quality!=null&&sourceQuality(matches.single)!=quality)return null;
    final index=matches.single['index'] as int;
    return sourceKey(rows,index)==key?index:null;
  }
}

/// The native ranking is retained within each group. Unknown is available
/// in the raw list only, never advertised as a known resolution.
List<QualityChoice> qualityOptions(Iterable<dynamic> rows)=>[
  for(final q in qualityOrder.where((q)=>q!='Unknown'))
    if(qualityCandidates(rows,q).firstOrNull case final Map<String,dynamic> row)
      QualityChoice(q,row['index'] as int,key:sourceKey(rows,row['index'] as int))
];

enum SourceBadgeTone { accent, positive, warning, neutral }

class SourceBadge {
  final String label;
  final SourceBadgeTone tone;
  const SourceBadge(this.label, [this.tone = SourceBadgeTone.neutral]);
}

String? formatSourceBytes(Object? rawBytes) {
  if (rawBytes is! num) return null;
  final bytes = rawBytes.toDouble();
  if (bytes <= 0) return null;
  const gib = 1024 * 1024 * 1024;
  const mib = 1024 * 1024;
  if (bytes >= gib) return '${(bytes / gib).toStringAsFixed(1)} GB';
  if (bytes >= mib) return '${(bytes / mib).round()} MB';
  return null;
}

final _lowAudioPattern = RegExp(
  r'(?<![a-z0-9])(?:hdtc|hdts|telesync|hdcam|cam|line|hi-ta-te)(?![a-z0-9])',
  caseSensitive: false,
);
final _cleanReleasePattern = RegExp(
  r'(?<![a-z0-9])(?:web-?dl|bluray|blu-?ray|bdrip|remux|dcrip|dcprip|hq-?clean)(?![a-z0-9])',
  caseSensitive: false,
);

/// Parse raw provider metadata into scannable, human-readable pills.
List<SourceBadge> sourceBadges(Map<String, dynamic> row, {bool recommended = false}) {
  final badges = <SourceBadge>[];
  if (recommended) badges.add(const SourceBadge('Recommended', SourceBadgeTone.accent));

  final name = row['name']?.toString() ?? '';
  final quality = sourceQuality(row);
  final qualityLabel = quality == '2160p' ? '4K' : quality == '4320p' ? '8K' : quality;

  if (_lowAudioPattern.hasMatch(name)) {
    badges.add(const SourceBadge('Cam / Low Audio', SourceBadgeTone.warning));
  } else if (_cleanReleasePattern.hasMatch(name)) {
    badges.add(SourceBadge(quality == 'Unknown' ? 'Clean' : 'Clean $qualityLabel', SourceBadgeTone.positive));
  } else if (quality != 'Unknown') {
    badges.add(SourceBadge(qualityLabel));
  }

  final seeders = (row['seeders'] as num?)?.toInt() ?? 0;
  if (seeders >= 25) {
    badges.add(SourceBadge('Fast · $seeders peers', SourceBadgeTone.positive));
  } else if (seeders > 0 && seeders < 5) {
    badges.add(SourceBadge('Slow · $seeders peers', SourceBadgeTone.warning));
  }

  final sizeLabel = formatSourceBytes(row['bytes']);
  if (sizeLabel != null) {
    badges.add(SourceBadge(sizeLabel));
  }
  return badges;
}

class _SourceBadgeChip extends StatelessWidget {
  final SourceBadge badge;
  const _SourceBadgeChip(this.badge);
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (badge.tone) {
      SourceBadgeTone.accent => (const Color(0x33FF8617), const Color(0xFFFFA54D)),
      SourceBadgeTone.positive => (const Color(0x2E34D399), const Color(0xFF6EE7B7)),
      SourceBadgeTone.warning => (const Color(0x2EF59E0B), const Color(0xFFFCD34D)),
      SourceBadgeTone.neutral => (const Color(0x1FFFFFFF), const Color(0xFFD6D3D1)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(badge.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: fg)),
    );
  }
}

class PlayerQualityMenu extends StatefulWidget{
  final List<dynamic> rows;
  final int current;
  final String? requested;
  final String details;
  final bool exact;
  const PlayerQualityMenu({super.key,required this.rows,required this.current,
    this.requested,this.details='',this.exact=false});
  @override State<PlayerQualityMenu> createState()=>_PlayerQualityMenuState();
}
class _PlayerQualityMenuState extends State<PlayerQualityMenu>{
  bool advanced=false;
  @override Widget build(BuildContext context){
    final rows=qualityCandidates(widget.rows,null).where((r)=>sourceKey(widget.rows,r['index'] as int)!=null).toList();
    final options=qualityOptions(rows);
    return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(widget.details.isNotEmpty)Padding(padding:const EdgeInsets.fromLTRB(16,8,16,12),child:Text(widget.details,maxLines:4,overflow:TextOverflow.ellipsis)),
      if(!advanced)...[
        ListTile(autofocus:widget.requested==null&&!widget.exact,title:const Text('Automatic'),
          subtitle:const Text('Use the engine recommendation'),
          trailing:widget.requested==null&&!widget.exact?const Icon(Icons.check):null,
          onTap:rows.isEmpty?null:()=>Navigator.pop(context,QualityChoice(null,rows.first['index'] as int,key:sourceKey(rows,rows.first['index'] as int)))),
        for(final option in options)ListTile(
          autofocus:widget.requested==option.quality&&!widget.exact,
          title:Text(option.quality=='2160p'?'2160p · 4K':option.quality=='4320p'?'4320p · 8K':option.quality!),
          subtitle:Text('${qualityCandidates(rows,option.quality).length} sources'),
          trailing:widget.requested==option.quality&&!widget.exact?const Icon(Icons.check):null,
          onTap:()=>Navigator.pop(context,option)),
        ListTile(title:const Text('Advanced source selection'),trailing:const Icon(Icons.chevron_right),
          onTap:()=>setState(()=>advanced=true)),
      ]else...[
        ListTile(autofocus:true,leading:const Icon(Icons.arrow_back),title:const Text('Quality'),onTap:()=>setState(()=>advanced=false)),
        for(var i=0;i<rows.length;i++)Builder(builder:(ctx){
          final row=rows[i];
          final badges=sourceBadges(row,recommended:i==0);
          return ListTile(
            title:Text(row['name']?.toString()??'Source',maxLines:2,overflow:TextOverflow.ellipsis),
            subtitle:badges.isEmpty?null:Padding(
              padding:const EdgeInsets.only(top:6),
              child:Wrap(spacing:6,runSpacing:4,children:[for(final b in badges)_SourceBadgeChip(b)]),
            ),
            trailing:row['index']==widget.current?const Icon(Icons.check):null,
            onTap:()=>Navigator.pop(context,QualityChoice(null,row['index'] as int,exact:true,key:sourceKey(rows,row['index'] as int))));
        }),
      ],
      if(rows.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('No selectable sources available.')),
    ]);
  }
}
Future<T?> showPlayerPanel<T>(BuildContext context,{required String title,required Widget child,bool tv=false}) {
  final size=MediaQuery.sizeOf(context);
  final content=Shortcuts(shortcuts:const {
    SingleActivator(LogicalKeyboardKey.select):ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.enter):ActivateIntent(),
  },child:Material(color:const Color(0xFF242321),borderRadius:BorderRadius.circular(20),
    clipBehavior:Clip.antiAlias,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Row(children:[const SizedBox(width:16),Expanded(child:Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w600))),
        Builder(builder:(ctx)=>IconButton(tooltip:'Close',onPressed:()=>Navigator.of(ctx).pop(),icon:const Icon(Icons.close)))]),
      Flexible(child:SingleChildScrollView(child:child)),
    ])));
  if(!tv&&size.width<size.height){
    return showModalBottomSheet<T>(context:context,isScrollControlled:true,backgroundColor:Colors.transparent,
      builder:(ctx)=>SafeArea(child:ConstrainedBox(constraints:BoxConstraints(maxHeight:size.height*.8),child:content)));
  }
  return showDialog<T>(context:context,barrierColor:Colors.black38,builder:(ctx)=>Align(alignment:Alignment.centerRight,
    child:Padding(padding:const EdgeInsets.all(16),child:SizedBox(width:(size.width*.44).clamp(280.0,460.0).toDouble(),
      height:size.height*.88,child:content))));
}
