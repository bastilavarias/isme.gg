import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/minimal_playback_loading.dart';
import 'package:ismegg/playback_loading_caption.dart';
import 'package:ismegg/playback_mascot.dart';

void main(){
  test('peer caption never uses seed estimates or stale status',(){
    expect(connectedPeerCaption({'status':'buffering','peers':0}),'0 peers connected');
    expect(connectedPeerCaption({'status':'loading','peers':1}),'1 peer connected');
    expect(connectedPeerCaption({'status':'ready','peers':24}),'24 peers connected');
    for(final state in <Map<String,dynamic>>[
      {},{'status':'loading','seeders':200},{'status':'loading','peers':-1},
      {'status':'resolving','peers':24},{'status':'error','peers':24},
      {'status':'ready','peers':'24'},
    ]){
      expect(connectedPeerCaption(state),'Connected peers unavailable');
    }
    expect(connectedPeerCaption({'status':'ready','peers':24},unavailable:true),'Connected peers unavailable');
  });

  testWidgets('minimal loader uses spinner, current phase and peers in order',(tester)async{
    Widget app(String caption,String peers,{bool reduced=true,bool large=false})=>MaterialApp(
      home:MediaQuery(data:MediaQueryData(disableAnimations:reduced),child:Scaffold(body:
        MinimalPlaybackLoading(caption:caption,peerCaption:peers,large:large))));
    await tester.pumpWidget(app('Getting your movie ready…','12 peers connected'));
    await tester.pumpAndSettle();
    expect(find.byType(TaperedPlaybackSpinner),findsOneWidget);
    expect(find.byType(PlaybackMascot),findsNothing);
    expect(find.byType(PlaybackLoadingBar),findsNothing);
    expect(find.byType(LinearProgressIndicator),findsNothing);
    expect(tester.getCenter(find.byType(TaperedPlaybackSpinner)).dy,
      lessThan(tester.getCenter(find.text('Getting your movie ready…')).dy));
    expect(tester.getCenter(find.text('Getting your movie ready…')).dy,
      lessThan(tester.getCenter(find.text('12 peers connected')).dy));
    await tester.pumpWidget(app('Checking playback…','1 peer connected',large:true));
    await tester.pumpAndSettle();
    expect(find.text('Checking playback…'),findsOneWidget);
    expect(find.text('1 peer connected'),findsOneWidget);
    expect(find.text('12 peers connected'),findsNothing);
    await tester.pump(const Duration(seconds:30));
    expect(find.text('Checking playback…'),findsOneWidget);
    await tester.pumpWidget(app('Retrying playback…','Connected peers unavailable',reduced:false));
    await tester.pump(const Duration(milliseconds:300));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(),isNull);
  });

  testWidgets('small display and large text do not overflow',(tester)async{
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Center(child:SizedBox(
      width:200,height:110,child:MediaQuery(
        data:MediaQueryData(disableAnimations:true,textScaler:TextScaler.linear(1.5)),
        child:MinimalPlaybackLoading(caption:'Establishing a connection…',peerCaption:'Connected peers unavailable'),
      ),
    )))));
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
  });
}
