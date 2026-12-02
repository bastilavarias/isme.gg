import 'package:flutter/material.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';
import 'sports_artwork.dart';

enum SportsHubFilter {
  all('All events'),live('Live now'),upcoming('Upcoming');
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

List<SportsEvent> filterSportsEvents(List<SportsEvent> events,SportsHubFilter filter)=>
  events.where((e)=>switch(filter){
    SportsHubFilter.all=>true,
    SportsHubFilter.live=>sportsIsLive(e),
    SportsHubFilter.upcoming=>sportsIsUpcoming(e),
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
          Text(live?'Live':event.statusLabel.toUpperCase(),
            style:TextStyle(color:color,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:.5)),
        ])));
  }
}

class SportsHero extends StatelessWidget {
  const SportsHero({super.key,required this.event,required this.onOpen,required this.onSearch});
  final SportsEvent? event;
  final VoidCallback? onOpen,onSearch;
  @override Widget build(BuildContext context){
    final e=event;
    return LayoutBuilder(builder:(context,constraints){
      final compact=constraints.maxWidth<600;
      // Content determines the actual height; backgrounds fill the resulting
      // bounds. A minimum height preserves the hero without clipping wrapped titles.
      return ClipRRect(borderRadius:BorderRadius.circular(18),child:ConstrainedBox(
        constraints:BoxConstraints(minHeight:compact?240:260),
        child:Stack(alignment:Alignment.bottomLeft,children:[
          Positioned.fill(child:e!=null?const ColoredBox(color:DesktopStyle.panel):
            const SportsArtwork(sport:'Basketball',hero:true)),
          const Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
            begin:Alignment.centerLeft,end:Alignment.centerRight,
            colors:[Color(0xF90D0D0F),Color(0xE50D0D0F),Color(0x180D0D0F)],stops:[0,.52,1])))),
          const Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
            begin:Alignment.bottomCenter,end:Alignment.topCenter,colors:[Color(0xBB0D0D0F),Colors.transparent])))),
          SizedBox(width:double.infinity,child:Padding(padding:EdgeInsets.all(compact?20:32),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
              Text(e==null?'SPORTS HUB':sportsIsLive(e)?'FEATURED LIVE EVENT':'NEXT UP',
                style:const TextStyle(color:DesktopStyle.accent,fontSize:12,fontWeight:FontWeight.w700,letterSpacing:2)),
              const SizedBox(height:10),
              if(e!=null)Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
                SportsStatus(e),Text(e.league.label,style:const TextStyle(color:Colors.white70,fontWeight:FontWeight.w600)),
              ]),
              const SizedBox(height:10),
              ConstrainedBox(constraints:const BoxConstraints(maxWidth:640),child:Text(
                e?.title??'Your front row to the action.',
                maxLines:3,overflow:TextOverflow.ellipsis,
                style:TextStyle(fontSize:compact?26:40,height:1.12,fontWeight:FontWeight.w700,color:Colors.white))),
              const SizedBox(height:10),
              Text(e==null?'Explore sports, schedules and broadcasts.':sportsTime(context,e),
                maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white70,fontSize:14)),
              const SizedBox(height:20),
              Wrap(spacing:10,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
                if(e!=null)FilledButton.icon(onPressed:onOpen,icon:Icon(sportsIsLive(e)?Icons.play_arrow:Icons.info_outline),label:Text(sportsIsLive(e)?'Watch':'Event details')),
                if(e==null&&onSearch!=null)FilledButton.icon(onPressed:onSearch,icon:const Icon(Icons.search),label:const Text('Discover sports')),
              ]),
            ],
          ))),
        ]),
      ));
    });
  }
}

/// Title-led fixture cards deliberately omit cover images.
class SportsEventCard extends StatelessWidget {
  const SportsEventCard({super.key,required this.event,required this.onOpen,this.onSources});
  final SportsEvent event;
  final VoidCallback? onOpen,onSources;
  @override Widget build(BuildContext context){
    final live=sportsIsLive(event);
    final action=live?'Watch':'Details';
    return Material(color:DesktopStyle.panel,borderRadius:BorderRadius.circular(DesktopStyle.radius),
      clipBehavior:Clip.antiAlias,child:InkWell(onTap:onOpen,
        hoverColor:Colors.white.withValues(alpha:.045),
        focusColor:DesktopStyle.accent.withValues(alpha:.10),
        child:Padding(padding:const EdgeInsets.all(16),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[
              Icon(sportIcon(event.league),size:17,color:DesktopStyle.accent),
              const SizedBox(width:7),
              Expanded(child:Text(event.league.label,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:DesktopStyle.muted,fontSize:12,fontWeight:FontWeight.w600))),
              const SizedBox(width:6),Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:SportsStatus(event))),
            ]),
            const SizedBox(height:10),
            Expanded(child:Align(alignment:Alignment.centerLeft,child:Text(event.title,
              maxLines:3,overflow:TextOverflow.ellipsis,
              style:const TextStyle(fontSize:20,height:1.24,fontWeight:FontWeight.w700)))),
            const SizedBox(height:10),
            Text(sportsTime(context,event),maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(color:DesktopStyle.muted,fontSize:12)),
            const SizedBox(height:8),
            SizedBox(width:double.infinity,child:live?
              FilledButton.icon(onPressed:onOpen,icon:const Icon(Icons.play_arrow,size:19),label:Text(action)):
              OutlinedButton.icon(onPressed:onOpen,icon:const Icon(Icons.info_outline,size:17),label:Text(action))),
            if(onSources!=null)TextButton(onPressed:onSources,child:const Text('Choose stream source')),
          ],
        )),
      ));
  }
}
