import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'local_profile.dart';
import 'profile_avatar.dart';
import 'profile_setup.dart';
import 'profile_store.dart';

class ProfileSession {
  final Widget child;
  final Future<void> Function() reset;
  final Future<void> Function() close;
  const ProfileSession({required this.child,required this.reset,required this.close});
}

/// Every cold launch starts here. A session is opened only after selection.
class ProfileSelector extends StatefulWidget {
  final SharedPreferences prefs;
  final bool tv;
  final Future<ProfileSession> Function(ProfilePreferences prefs) open;
  final Future<void> Function(String profileId) deleteData;
  const ProfileSelector({super.key,required this.prefs,required this.tv,required this.open,required this.deleteData});
  @override State<ProfileSelector> createState()=>_ProfileSelectorState();
}

class _ProfileSelectorState extends State<ProfileSelector>{
  late final store=ProfileStore(widget.prefs);
  ProfileSession? session;
  ProfilePreferences? activePrefs;
  String? active,error;
  bool busy=false,managing=false;
  int generation=0;
  Future<void> select(LocalProfile profile)async{
    if(busy)return;
    setState((){busy=true;error=null;});
    final run=++generation;
    final scoped=ProfilePreferences(store,profile.id,onSwitch:()=>unawaited(leave()),onReset:reset);
    try{
      final next=await widget.open(scoped);
      if(!mounted||run!=generation){await next.close();return;}
      setState((){session=next;active=profile.id;activePrefs=scoped;});
    }catch(_){if(mounted)setState(()=>error='Could not open this profile. Try again.');}
    finally{if(mounted&&run==generation)setState(()=>busy=false);}
  }
  Future<void> leave()async{
    if(busy||session==null)return;
    final old=session!;
    activePrefs?.retire();
    setState((){session=null;active=null;activePrefs=null;busy=true;managing=false;});
    ++generation;
    try{await old.close();}
    catch(_){if(mounted)setState(()=>error='Could not finish closing the profile.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> reset()async{
    final id=active,old=session;
    if(id==null||old==null||busy)return;
    final profile=store.profiles.firstWhere((p)=>p.id==id);
    activePrefs?.retire();
    setState(()=>busy=true);
    try{
      await old.reset();
      final scoped=ProfilePreferences(store,id);
      await scoped.clearPersonal();
      await scoped.markRecovery(DateTime.now());
      if(!mounted)return;
      setState((){session=null;active=null;activePrefs=null;});
      await old.close();
      if(mounted){setState(()=>busy=false);await select(profile);}
    }catch(_){
      if(mounted)setState((){session=null;active=null;activePrefs=null;error='Could not finish clearing this profile. Select it again to retry.';});
      try{await old.close();}catch(_){}
      rethrow;
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> createOrEdit([LocalProfile? profile])async{
    if(busy)return;
    final scoped=profile==null?widget.prefs:ProfilePreferences(store,profile.id);
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(ctx)=>ProfileSetup(
      prefs:scoped,tv:widget.tv,editing:profile!=null,canCancel:true,
      initialProfile:profile??const LocalProfile(id:'',name:'Guest',avatar:'isme'),
      saveProfile:(name,avatar,region)async{
        if(profile==null){await store.create(name,avatar,region);}
        else{await LocalProfile.save(scoped,name:name,avatar:avatar,region:region);}
      },
      onSaved:()=>Navigator.pop(ctx))));
    if(mounted)setState(()=>error=null);
  }
  Future<void> manage(LocalProfile profile)async{
    final action=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(profile.name),actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,'edit'),child:const Text('Edit profile')),
        if(store.profiles.length>1)TextButton(onPressed:()=>Navigator.pop(ctx,'delete'),child:const Text('Delete profile')),
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
      ]));
    if(!mounted)return;
    if(action=='edit'){await createOrEdit(profile);return;}
    if(action!='delete')return;
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('Delete ${profile.name}?'),content:const Text('This removes this profile and its personal viewing data. Other profiles and shared downloads will remain.'),
      actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Delete profile'))]));
    if(confirmed!=true||!mounted)return;
    setState(()=>busy=true);
    try{await widget.deleteData(profile.id);await store.delete(profile.id);}
    catch(_){if(mounted)setState(()=>error='Could not delete the profile. Try again.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override void dispose(){generation++;activePrefs?.retire();final old=session;if(old!=null)unawaited(old.close().catchError((Object _){}));super.dispose();}
  Widget tile(BuildContext context,{required String name,required Widget art,required VoidCallback action,bool autofocus=false}){
    final accent=Theme.of(context).colorScheme.primary;
    return TextButton(autofocus:autofocus,onPressed:busy?null:action,
      style:ButtonStyle(padding:const WidgetStatePropertyAll(EdgeInsets.all(10)),
        shape:WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),
        backgroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.focused)?accent.withValues(alpha:.25):Colors.transparent)),
      child:Column(mainAxisSize:MainAxisSize.min,children:[art,const SizedBox(height:8),
        SizedBox(width:widget.tv?132:104,child:Text(name,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis))]));
  }
  @override Widget build(BuildContext context){
    if(session!=null)return KeyedSubtree(key:ValueKey('session:$generation:$active'),child:session!.child);
    final rows=store.profiles;
    if(rows.isEmpty&&!busy)return ProfileSetup(prefs:widget.prefs,tv:widget.tv,
      initialProfile:const LocalProfile(id:'',name:'Guest',avatar:'isme'),
      saveProfile:(name,avatar,region)async{await store.create(name,avatar,region);},
      onSaved:()=>setState((){}));
    final size=widget.tv?132.0:104.0;
    return Shortcuts(shortcuts:const {
      SingleActivator(LogicalKeyboardKey.select,includeRepeats:false):ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.enter,includeRepeats:false):ActivateIntent(),
    },child:Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(
      padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1050),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('isme.gg',style:TextStyle(fontSize:32,fontWeight:FontWeight.w800,color:Theme.of(context).colorScheme.primary)),
        const SizedBox(height:32),
        Text(managing?'Manage profiles':"Who's watching?",style:Theme.of(context).textTheme.headlineMedium,textAlign:TextAlign.center),
        const SizedBox(height:24),
        if(busy)const Padding(padding:EdgeInsets.all(12),child:CircularProgressIndicator()),
        if(error!=null)Padding(padding:const EdgeInsets.all(8),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
        Wrap(alignment:WrapAlignment.center,spacing:16,runSpacing:12,children:[
          for(var i=0;i<rows.length;i++)tile(context,name:rows[i].name,autofocus:widget.tv&&i==0,
            art:Stack(children:[ProfileAvatar(avatar:rows[i].avatar,size:size),
              if(managing)const Positioned(right:4,bottom:4,child:Icon(Icons.edit,size:24))]),
            action:()=>managing?unawaited(manage(rows[i])):unawaited(select(rows[i]))),
          if(rows.length<ProfileStore.limit)tile(context,name:'Add Profile',action:()=>unawaited(createOrEdit()),
            art:Container(width:size,height:size,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(size*.12)),
              child:const Icon(Icons.add,size:44))),
        ]),
        const SizedBox(height:24),
        OutlinedButton(onPressed:busy?null:()=>setState(()=>managing=!managing),child:Text(managing?'Done':'Manage Profiles')),
      ])))))));
  }
}
