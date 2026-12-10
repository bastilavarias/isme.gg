import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_region.dart';
import 'local_profile.dart';
import 'profile_avatar.dart';
import 'tv_keyboard.dart';

const _remoteShortcuts=<ShortcutActivator,Intent>{
  SingleActivator(LogicalKeyboardKey.select,includeRepeats:false):ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.enter,includeRepeats:false):ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter,includeRepeats:false):ActivateIntent(),
};

/// Gate runs before Home, not before local engine/library initialization.
/// Upgrades receive a default local profile without a forced wizard.
class ProfileGate extends StatefulWidget {
  final SharedPreferences prefs;
  final bool tv,existingInstall;
  final Widget child;
  const ProfileGate({super.key,required this.prefs,required this.tv,
    required this.existingInstall,required this.child});
  @override State<ProfileGate> createState()=>_ProfileGateState();
}
class _ProfileGateState extends State<ProfileGate>{
  late bool complete=LocalProfile.read(widget.prefs)!=null||widget.existingInstall;
  @override Widget build(BuildContext context)=>complete?widget.child:
    ProfileSetup(prefs:widget.prefs,tv:widget.tv,onSaved:()=>setState(()=>complete=true));
}

Future<void> editLocalProfile(BuildContext context,SharedPreferences prefs,{required bool tv,bool setupAgain=false})=>
  Navigator.of(context).push<void>(MaterialPageRoute(builder:(ctx)=>ProfileSetup(
    prefs:prefs,tv:tv,editing:!setupAgain,canCancel:true,onSaved:()=>Navigator.of(ctx).pop())));

class ProfileSetup extends StatefulWidget{
  final SharedPreferences prefs;
  final bool tv,editing,canCancel;
  final VoidCallback onSaved;
  final LocalProfile? initialProfile;
  final Future<void> Function(String name,String avatar,String region)? saveProfile;
  const ProfileSetup({super.key,required this.prefs,required this.tv,required this.onSaved,this.editing=false,this.canCancel=false,this.initialProfile,this.saveProfile});
  @override State<ProfileSetup> createState()=>_ProfileSetupState();
}
class _ProfileSetupState extends State<ProfileSetup>{
  late final initial=widget.initialProfile??LocalProfile.draft(widget.prefs);
  late final name=TextEditingController(text:initial.name=='Guest'?'':initial.name);
  late String avatar=initial.avatar;
  late String avatarGroup=LocalProfile.groupFor(avatar);
  late String region=CatalogRegion.current(widget.prefs,localeCountry:WidgetsBinding.instance.platformDispatcher.locale.countryCode);
  final nameFocus=FocusNode(debugLabel:'Profile name');
  int step=0;
  bool saving=false;
  String? error;
  @override void dispose(){name.dispose();nameFocus.dispose();super.dispose();}
  Future<void> save({bool skip=false})async{
    if(saving)return;
    setState((){saving=true;error=null;});
    try{
      final chosenName=skip?initial.name:name.text,chosenAvatar=skip?initial.avatar:avatar;
      if(widget.saveProfile!=null){await widget.saveProfile!(chosenName,chosenAvatar,region);}
      else{await LocalProfile.save(widget.prefs,name:chosenName,avatar:chosenAvatar,region:region);}
      if(mounted)widget.onSaved();
    }catch(_){
      if(mounted)setState(()=>error='Could not save your local profile. Please try again.');
    }finally{if(mounted)setState(()=>saving=false);}
  }
  Future<void> editName()async{
    final value=await showDialog<String>(context:context,builder:(_)=>_TvNameDialog(initial:name.text));
    if(!mounted)return;
    if(value!=null){name.text=value;setState((){});}
    nameFocus.requestFocus();
  }
  Widget regionField()=>DropdownButtonFormField<String>(
    initialValue:region,isExpanded:true,autofocus:widget.tv&&step==0,
    decoration:const InputDecoration(labelText:'Content region',border:OutlineInputBorder()),
    items:[for(final entry in CatalogRegion.labels.entries)DropdownMenuItem(value:entry.key,child:Text(entry.value))],
    onChanged:saving?null:(value){if(value!=null)setState(()=>region=value);});
  Widget profileFields()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(widget.tv)OutlinedButton(focusNode:nameFocus,autofocus:!widget.editing,
      onPressed:saving?null:editName,child:Row(children:[
        const Icon(Icons.edit_outlined),const SizedBox(width:12),
        Expanded(child:Text(name.text.isEmpty?'Enter your name (optional)':name.text)),
      ]))
    else TextField(controller:name,maxLength:24,enabled:!saving,
      decoration:const InputDecoration(labelText:'Your name (optional)',hintText:'Guest',border:OutlineInputBorder())),
    const SizedBox(height:18),
    const Text('Choose an avatar',style:TextStyle(fontWeight:FontWeight.w600)),
    const SizedBox(height:8),
    Wrap(spacing:8,runSpacing:4,alignment:WrapAlignment.center,children:[
      for(final group in LocalProfile.avatarGroups.keys)
        ChoiceChip(label:Text(group),selected:avatarGroup==group,selectedColor:Theme.of(context).colorScheme.primary.withValues(alpha:.25),
          onSelected:saving?null:(_)=>setState(()=>avatarGroup=group)),
    ]),
    const SizedBox(height:12),
    Wrap(alignment:WrapAlignment.center,spacing:8,runSpacing:8,children:[
      for(final item in LocalProfile.avatars.entries.where((item)=>LocalProfile.avatarGroups[avatarGroup]!.contains(item.key)))
        TextButton(key:ValueKey('avatar-${item.key}'),
          style:ButtonStyle(padding:const WidgetStatePropertyAll(EdgeInsets.all(8)),
            shape:WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius:BorderRadius.circular(10))),
            backgroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.focused)?Theme.of(context).colorScheme.primary.withValues(alpha:.24):Colors.transparent)),
          onPressed:saving?null:()=>setState(()=>avatar=item.key),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            Stack(children:[ProfileAvatar(avatar:item.key,size:60),
              if(avatar==item.key)Positioned(right:0,bottom:0,child:Icon(Icons.check_circle,color:Theme.of(context).colorScheme.primary,size:18))]),
            const SizedBox(height:6),Text(item.value),
          ])),
    ]),
  ]);
  @override Widget build(BuildContext context){
    final showRegion=step==0||widget.editing;
    return Shortcuts(shortcuts:widget.tv?_remoteShortcuts:const <ShortcutActivator,Intent>{},
      child:Scaffold(appBar:widget.canCancel?AppBar(title:Text(widget.editing?'Local profile':'Profile setup')):null,
        body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),
          child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(
            crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
            if(!widget.editing)...[
              Text('isme.gg',textAlign:TextAlign.center,style:TextStyle(fontSize:32,fontWeight:FontWeight.w800,color:Theme.of(context).colorScheme.primary)),
              const SizedBox(height:12),
              Text('STEP ${step+1} OF 2',textAlign:TextAlign.center,style:Theme.of(context).textTheme.labelMedium),
              const SizedBox(height:8),
              Text(step==0?'Welcome to isme.gg':'Make it yours',textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height:12),
            ],
            if(showRegion)...[
              const Text('Choose how your catalog is organized. Search remains global.'),
              const SizedBox(height:12),regionField(),const SizedBox(height:20),
            ],
            if(step==1||widget.editing)...[
              const Text('Your profile is stored only on this device. No account is required.'),
              const SizedBox(height:16),profileFields(),const SizedBox(height:20),
            ],
            if(error!=null)Padding(padding:const EdgeInsets.only(bottom:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
            if(step==0&&!widget.editing)FilledButton(onPressed:saving?null:()=>setState(()=>step=1),child:const Text('Continue'))
            else FilledButton(onPressed:saving?null:()=>save(),child:Text(saving?'Saving…':widget.editing?'Save changes':'Start watching')),
            if(!widget.editing)...[
              if(step==1)TextButton(onPressed:saving?null:()=>setState(()=>step=0),child:const Text('Back')),
              TextButton(onPressed:saving?null:()=>save(skip:true),child:const Text('Skip setup')),
            ],
          ])))))));
  }
}

class _TvNameDialog extends StatefulWidget {
  final String initial;
  const _TvNameDialog({required this.initial});
  @override State<_TvNameDialog> createState()=>_TvNameDialogState();
}
class _TvNameDialogState extends State<_TvNameDialog>{
  late final controller=TextEditingController(text:widget.initial);
  final keys=List.generate(TvKeyboardGrid.keyCount,(i)=>FocusNode(debugLabel:'Profile key $i'));
  final cancel=FocusNode(debugLabel:'Cancel name entry');
  @override void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)keys[0].requestFocus();});}
  @override void dispose(){controller.dispose();for(final key in keys)key.dispose();cancel.dispose();super.dispose();}
  void append(String ch){if(controller.text.runes.length+ch.runes.length<=24)controller.text+=ch;}
  void erase(){final runes=controller.text.runes.toList();if(runes.isNotEmpty)controller.text=String.fromCharCodes(runes.take(runes.length-1));}
  void activateKey(int i){
    if(i<36)append(TvKeyboardGrid.letters[i]);
    else if(i==36)append(' ');
    else if(i==37)erase();
    else if(i==38)controller.clear();
    else Navigator.pop(context,controller.text);
  }
  KeyEventResult navigate(FocusNode _,KeyEvent event){
    if(event is! KeyDownEvent&&event is! KeyRepeatEvent)return KeyEventResult.ignored;
    final i=keys.indexWhere((node)=>node.hasFocus);
    if(i<0)return KeyEventResult.ignored;
    final next=TvKeyboardGrid.neighbor(i,event.logicalKey);
    if(next!=null){
      if(next==-1||next==-2||(i>=36&&event.logicalKey==LogicalKeyboardKey.arrowDown))cancel.requestFocus();
      else if(next!=i)keys[next].requestFocus();
      return KeyEventResult.handled;
    }
    if(event.logicalKey==LogicalKeyboardKey.backspace){erase();return KeyEventResult.handled;}
    return KeyEventResult.ignored;
  }
  @override Widget build(BuildContext context)=>Shortcuts(shortcuts:_remoteShortcuts,child:AlertDialog(
    title:const Text('Your name'),
    content:SizedBox(width:350,height:(MediaQuery.sizeOf(context).height-180).clamp(240.0,400.0).toDouble(),
      child:TvKeyboardGrid(controller:controller,keys:keys,onFocused:(_){},onPressed:activateKey,onKeyEvent:navigate,
        placeholder:'Guest',fieldIcon:Icons.person_outline,actionLabel:'Done',actionIcon:Icons.check,keyPrefix:'profile-key')),
    actions:[
      TextButton(focusNode:cancel,onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(context,controller.text),child:const Text('Done')),
    ],
  ));
}
