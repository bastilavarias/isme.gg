import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'desktop_style.dart';

/// Historical category photographs, never presented as the current fixture.
class SportPhoto {
  const SportPhoto(this.file,this.path,this.author,this.license,this.licensePath);
  final String file,path,author,license,licensePath;
  String get url=>'https://upload.wikimedia.org/wikipedia/commons/$path/${Uri.encodeComponent(file)}';
  Uri get source=>Uri.parse('https://commons.wikimedia.org/wiki/File:${Uri.encodeComponent(file)}');
  Uri get licenseUrl=>Uri.parse('https://creativecommons.org/licenses/$licensePath/');
}

const sportPhotos=<String,SportPhoto>{
  'Basketball':SportPhoto('Detroit_Pistons_vs._Dallas_Mavericks_February_2022_05_(in-game_action).jpg','2/27','Michael Barera','CC BY-SA 4.0','by-sa/4.0'),
  'MMA':SportPhoto('UFC_74_Respect_Bout(cropped).jpg','b/b0','Lee Brimelow','CC BY 2.0','by/2.0'),
  'Football':SportPhoto('Soccer_match.jpg','d/d1','AngusConnaltyPhotos','CC BY-SA 4.0','by-sa/4.0'),
  'Billiards':SportPhoto('Efren_Reyes_in_the_World_9-Ball_Pool_Championship.jpg','0/05','Doha Stadium Plus Qatar / Vinod Divakaran','CC BY 2.0','by/2.0'),
  'Motorsport':SportPhoto('FIA_F1_Austria_2024_Nr._24_Zhou.jpg','a/a8','Lukas Raich','CC BY-SA 4.0','by-sa/4.0'),
};

SportPhoto? photoForSport(String sport)=>sportPhotos[sport];

class SportsArtwork extends StatelessWidget {
  const SportsArtwork({super.key,required this.sport,this.eventArtwork,this.hero=false});
  final String sport;
  final String? eventArtwork;
  final bool hero;
  @override Widget build(BuildContext context){
    final photo=photoForSport(sport);
    Widget placeholder()=>const ColoredBox(color:DesktopStyle.panel,child:Center(
      child:Icon(Icons.stadium_outlined,size:36,color:DesktopStyle.muted)));
    Widget category()=>photo==null?placeholder():Image.network(photo.url,
      fit:BoxFit.cover,cacheWidth:hero?1280:720,alignment:Alignment.center,
      headers:const {'User-Agent':'isme.gg desktop (https://github.com/bastilavarias/isme.gg)'},
      errorBuilder:(_,__,___)=>placeholder());
    return eventArtwork==null?category():Image.network(eventArtwork!,
      fit:BoxFit.cover,cacheWidth:hero?1280:720,errorBuilder:(_,__,___)=>category());
  }
}

class SportPoster extends StatefulWidget {
  const SportPoster({super.key,required this.title,required this.sport,required this.onTap,required this.portrait});
  final String title,sport;
  final VoidCallback onTap;
  final bool portrait;
  @override State<SportPoster> createState()=>_SportPosterState();
}
class _SportPosterState extends State<SportPoster>{
  bool _hover=false,_focus=false;
  @override Widget build(BuildContext context){
    final active=_hover||_focus;
    return AspectRatio(aspectRatio:widget.portrait?3/4:16/9,child:AnimatedContainer(
      duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:180),
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),
        border:Border.all(color:active?DesktopStyle.accent:Colors.transparent,width:2)),
      child:ClipRRect(borderRadius:BorderRadius.circular(12),child:Stack(fit:StackFit.expand,children:[
        AnimatedScale(scale:active?1.05:1,duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:180),
          child:SportsArtwork(sport:widget.sport)),
        const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,
          end:Alignment.bottomCenter,colors:[Colors.transparent,Color(0x22000000),Color(0xE6000000)],
          stops:[0,.45,1]))),
        Positioned(left:13,right:13,bottom:15,child:Text(widget.title,maxLines:2,overflow:TextOverflow.ellipsis,
          style:const TextStyle(color:Colors.white,fontSize:19,fontWeight:FontWeight.w700))),
        Material(color:Colors.transparent,child:InkWell(onTap:widget.onTap,
          onHover:(value)=>setState(()=>_hover=value),
          onFocusChange:(value)=>setState(()=>_focus=value))),
      ])),
    ));
  }
}

Future<void> showSportsPhotoCredits(BuildContext context)=>showDialog<void>(
  context:context,builder:(context)=>AlertDialog(
    title:const Text('Sports photo credits'),
    content:SizedBox(width:560,child:SingleChildScrollView(child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Historical sports photographs are illustrative, not current-event imagery. Images are cropped by the interface. No endorsement is implied.'),
        const SizedBox(height:12),
        const Text('Schedule data: TheSportsDB, WPA calendar and experimental ESPN scoreboards. Broadcast availability varies.'),
        for(final entry in sportPhotos.entries)Padding(padding:const EdgeInsets.only(top:14),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(entry.key,style:const TextStyle(fontWeight:FontWeight.w600)),
            Text(entry.value.author),
            Wrap(children:[
              TextButton(onPressed:()=>launchUrl(entry.value.source),child:const Text('Original photo')),
              TextButton(onPressed:()=>launchUrl(entry.value.licenseUrl),child:Text(entry.value.license)),
            ]),
          ],
        )),
      ],
    ))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  ));
