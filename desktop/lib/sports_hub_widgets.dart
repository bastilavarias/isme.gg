import 'package:flutter/material.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';

enum SportsHubFilter {
  all('All events'),live('Live now'),upcoming('Upcoming'),favorites('Favorites');
  const SportsHubFilter(this.label);
  final String label;
}

bool sportsIsLive(SportsEvent e)=>e.statusLabel=='Live (reported)';
bool sportsIsUpcoming(SportsEvent e)=>e.statusLabel=='Upcoming';

SportsEvent? featuredSportsEvent(List<SportsEvent> events){
  for(final e in events){if(sportsIsLive(e))return e;}
  for(final e in events){if(sportsIsUpcoming(e))return e;}
  return null;
}

/// A small, balanced preview rather than hundreds of cards from one league.
List<SportsEvent> featuredUpcoming(List<SportsEvent> events,{int limit=8}){
  final groups=<String,List<SportsEvent>>{};
  for(final event in events.where(sportsIsUpcoming)){
    final group=switch(event.league.sport){'MMA'||'Boxing'=>'Combat sports',_=>event.league.sport};
    groups.putIfAbsent(group,()=>[]).add(event);
  }
  final result=<SportsEvent>[];
  for(var index=0;result.length<limit;index++){
    var added=false;
    for(final rows in groups.values){
      if(index>=rows.length)continue;
      result.add(rows[index]);added=true;
      if(result.length>=limit)break;
    }
    if(!added)break;
  }
  return result..sort((a,b)=>(a.start??DateTime(9999)).compareTo(b.start??DateTime(9999)));
}

List<SportsEvent> filterSportsEvents(List<SportsEvent> events,SportsHubFilter filter,Set<String> favorites)=>
  events.where((e)=>switch(filter){
    SportsHubFilter.all=>true,
    SportsHubFilter.live=>sportsIsLive(e),
    SportsHubFilter.upcoming=>sportsIsUpcoming(e),
    SportsHubFilter.favorites=>favorites.contains(e.id),
  }).toList();

IconData sportIcon(SportLeague league)=>switch(league.sport){
  'Basketball'=>Icons.sports_basketball,
  'Football'=>Icons.sports_soccer,
  'American football'=>Icons.sports_football,
  'MMA'||'Boxing'=>Icons.sports_mma,
  'Motorsport'=>Icons.sports_motorsports,
  'Baseball'=>Icons.sports_baseball,
  'Ice hockey'=>Icons.sports_hockey,
  'Tennis'=>Icons.sports_tennis,
  'Volleyball'=>Icons.sports_volleyball,
  'Golf'=>Icons.sports_golf,
  _=>Icons.sports,
};

Color sportTint(SportLeague league)=>switch(league.sport){
  'Basketball'=>const Color(0xFF9B542B),
  'Football'||'Billiards'||'Snooker'=>const Color(0xFF276B52),
  'MMA'||'Boxing'=>const Color(0xFF873E46),
  _=>const Color(0xFF544987),
};

String sportsTime(BuildContext context,SportsEvent event){
  final date=event.calendarDate;
  if(date!=null)return '${MaterialLocalizations.of(context).formatMediumDate(date)} · Tournament date';
  final start=event.start;
  if(start==null)return 'Time to be confirmed';
  final local=MaterialLocalizations.of(context);
  return '${local.formatMediumDate(start)} · ${TimeOfDay.fromDateTime(start).format(context)}';
}

class _EventArt extends StatelessWidget {
  const _EventArt({required this.event,this.featured=false});
  final SportsEvent event;
  final bool featured;
  @override Widget build(BuildContext context)=>Stack(fit:StackFit.expand,children:[
    DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
      begin:Alignment.topRight,end:Alignment.bottomLeft,
      colors:[sportTint(event.league),DesktopStyle.panel]))),
    Align(alignment:Alignment.centerRight,child:Padding(
      padding:EdgeInsets.only(right:featured?42:16),
      child:Icon(sportIcon(event.league),size:featured?188:86,color:Colors.white.withValues(alpha:.15)))),
    if(event.artwork!=null)Image.network(event.artwork!,fit:BoxFit.cover,
      alignment:Alignment.centerRight,errorBuilder:(_,__,___)=>const SizedBox.shrink()),
  ]);
}

class SportsStatus extends StatelessWidget {
  const SportsStatus(this.event,{super.key});
  final SportsEvent event;
  @override Widget build(BuildContext context){
    final live=sportsIsLive(event);
    final color=live?const Color(0xFFFCA5A5):Colors.white;
    return DecoratedBox(decoration:BoxDecoration(
      color:live?const Color(0xFF6A2027):const Color(0xCC171719),borderRadius:BorderRadius.circular(6)),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),
        child:Row(mainAxisSize:MainAxisSize.min,children:[
          if(live)...[Icon(Icons.circle,size:7,color:color),const SizedBox(width:6)],
          Text(live?'LIVE · REPORTED':event.statusLabel.toUpperCase(),
            style:TextStyle(color:color,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:.5)),
        ])));
  }
}

class SportsHero extends StatelessWidget {
  const SportsHero({super.key,required this.event,required this.onOpen,
    required this.onFavorite,required this.favorite,required this.onSearch});
  final SportsEvent? event;
  final VoidCallback? onOpen,onFavorite,onSearch;
  final bool favorite;
  @override Widget build(BuildContext context){
    final e=event;
    return LayoutBuilder(builder:(context,constraints){
      final compact=constraints.maxWidth<600;
      return ClipRRect(borderRadius:BorderRadius.circular(18),child:SizedBox(
        height:constraints.maxWidth<420?420:compact?370:350,width:double.infinity,
        child:Stack(fit:StackFit.expand,children:[
          if(e!=null)_EventArt(event:e,featured:true)
          else const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
            begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF573C2C),DesktopStyle.panel]))),
          if(e==null)Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.only(right:42),
            child:Icon(Icons.stadium_outlined,size:180,color:Colors.white.withValues(alpha:.10)))),
          const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
            begin:Alignment.centerLeft,end:Alignment.centerRight,
            colors:[Color(0xF90D0D0F),Color(0xE50D0D0F),Color(0x180D0D0F)],stops:[0,.52,1]))),
          const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
            begin:Alignment.bottomCenter,end:Alignment.topCenter,colors:[Color(0xBB0D0D0F),Colors.transparent]))),
          Padding(padding:EdgeInsets.all(compact?20:32),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.end,children:[
              Text(e==null?'SPORTS HUB':sportsIsLive(e)?'FEATURED LIVE EVENT':'NEXT UP',
                style:const TextStyle(color:DesktopStyle.accent,fontSize:12,fontWeight:FontWeight.w700,letterSpacing:2)),
              const SizedBox(height:10),
              if(e!=null)Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
                SportsStatus(e),Text(e.league.label,style:const TextStyle(color:Colors.white70,fontWeight:FontWeight.w600)),
              ]),
              const SizedBox(height:10),
              ConstrainedBox(constraints:const BoxConstraints(maxWidth:640),child:Text(
                e?.title??'Every game. One place.',
                maxLines:3,overflow:TextOverflow.ellipsis,
                style:TextStyle(fontSize:compact?26:36,height:1.12,fontWeight:FontWeight.w700,color:Colors.white))),
              const SizedBox(height:10),
              Text(e==null?'Explore schedules and discover available broadcasts.':sportsTime(context,e),
                maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white70,fontSize:14)),
              const SizedBox(height:20),
              Wrap(spacing:10,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
                if(e!=null)FilledButton.icon(onPressed:onOpen,icon:Icon(sportsIsLive(e)?Icons.play_arrow:Icons.info_outline),label:Text(sportsIsLive(e)?'Watch':'Event details')),
                if(e!=null)IconButton.filledTonal(tooltip:favorite?'Remove favorite':'Add favorite',
                  onPressed:onFavorite,icon:Icon(favorite?Icons.bookmark:Icons.bookmark_border)),
                if(e==null&&onSearch!=null)FilledButton.icon(onPressed:onSearch,icon:const Icon(Icons.search),label:const Text('Search live network')),
              ]),
            ],
          )),
        ]),
      ));
    });
  }
}

class SportsEventCard extends StatelessWidget {
  const SportsEventCard({super.key,required this.event,required this.favorite,required this.onOpen,
    required this.onFavorite,required this.onSources});
  final SportsEvent event;
  final bool favorite;
  final VoidCallback? onOpen,onFavorite,onSources;
  @override Widget build(BuildContext context)=>Material(
    color:DesktopStyle.panel,borderRadius:BorderRadius.circular(14),clipBehavior:Clip.antiAlias,
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      SizedBox(height:122,width:double.infinity,child:Stack(fit:StackFit.expand,children:[
        _EventArt(event:event),
        const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
          begin:Alignment.bottomCenter,end:Alignment.topCenter,colors:[Color(0xB30D0D0F),Colors.transparent]))),
        Positioned(left:12,top:12,child:SportsStatus(event)),
        Positioned(left:12,bottom:10,right:12,child:Text(event.league.label,
          maxLines:1,overflow:TextOverflow.ellipsis,
          style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w600,fontSize:12))),
        Material(color:Colors.transparent,child:InkWell(onTap:onOpen,
          focusColor:DesktopStyle.accent.withValues(alpha:.24),hoverColor:Colors.white.withValues(alpha:.08))),
      ])),
      Expanded(child:Padding(padding:const EdgeInsets.fromLTRB(14,12,14,0),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(event.title,maxLines:2,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontWeight:FontWeight.w600,fontSize:15,height:1.25)),
          const SizedBox(height:8),
          Text(sportsTime(context,event),maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(color:DesktopStyle.muted,fontSize:11)),
        ],
      ))),
      Padding(padding:const EdgeInsets.fromLTRB(8,0,8,7),child:Row(children:[
        Expanded(child:TextButton.icon(onPressed:onOpen,icon:Icon(sportsIsLive(event)?Icons.play_arrow:Icons.info_outline,size:18),
          label:Text(sportsIsLive(event)?'Watch':'Details',overflow:TextOverflow.ellipsis))),
        IconButton(tooltip:favorite?'Remove favorite':'Add favorite',onPressed:onFavorite,
          icon:Icon(favorite?Icons.bookmark:Icons.bookmark_border,size:20)),
        if(onSources!=null)IconButton(tooltip:'Choose stream source',onPressed:onSources,icon:const Icon(Icons.list,size:20)),
      ])),
    ]),
  );
}
