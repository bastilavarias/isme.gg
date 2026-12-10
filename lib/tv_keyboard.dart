import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'design.dart';

/// Shared grid extracted from the TV Search keyboard. Search retains its
/// native-keyboard shortcut and result focus; local name entry has neither.
class TvKeyboardGrid extends StatelessWidget {
  static const letters='ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  static const columns=6,keyCount=40;
  final TextEditingController controller;
  final List<FocusNode> keys;
  final ValueChanged<int> onFocused,onPressed;
  final KeyEventResult Function(FocusNode,KeyEvent) onKeyEvent;
  final FocusNode? nativeKey;
  final VoidCallback? onNative;
  final String placeholder,actionLabel,keyPrefix;
  final IconData fieldIcon,actionIcon;
  const TvKeyboardGrid({super.key,required this.controller,required this.keys,
    required this.onFocused,required this.onPressed,required this.onKeyEvent,
    this.nativeKey,this.onNative,this.placeholder='Find a movie...',
    this.actionLabel='Results',this.keyPrefix='search-key',this.fieldIcon=Icons.search,
    this.actionIcon=Icons.arrow_forward});

  /// Returns the neighboring grid index, -1 to leave upward, -2 to leave
  /// rightward, the same index at a closed edge, or null for other keys.
  static int? neighbor(int i,LogicalKeyboardKey k){
    final row=i~/columns,col=i%columns;
    if(k==LogicalKeyboardKey.arrowUp){
      if(row==0)return -1;
      return i>=36?30+((i-36)*6~/4):i-columns;
    }
    if(k==LogicalKeyboardKey.arrowDown){
      return i<30?i+columns:i<36?36+(col*4~/6):i;
    }
    if(k==LogicalKeyboardKey.arrowRight){
      return (i<36&&col==5)||i==39?-2:i+1;
    }
    if(k==LogicalKeyboardKey.arrowLeft){
      return (i<36&&col>0)||i>36?i-1:i;
    }
    return null;
  }
  Widget tile(int i,String label,{IconData? icon})=>RemoteTile(
    key:ValueKey('$keyPrefix-$i'),label:label,focusNode:keys[i],
    revealOnFocus:nativeKey==null,onFocused:()=>onFocused(i),onPressed:()=>onPressed(i),
    child:ColoredBox(color:CinemaColors.panel,child:Center(child:icon==null
      ?Text(label,style:TextStyle(fontSize:i<36?19:12,fontWeight:FontWeight.w600))
      :Icon(icon,size:20))));
  @override Widget build(BuildContext context)=>Focus(canRequestFocus:false,onKeyEvent:onKeyEvent,
    child:LayoutBuilder(builder:(context,box){
      final keyHeight=((box.maxHeight-(nativeKey==null?64:112))/7).clamp(30.0,52.0).toDouble();
      return SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        ValueListenableBuilder<TextEditingValue>(valueListenable:controller,builder:(_,value,__)=>Container(
          height:52,padding:const EdgeInsets.symmetric(horizontal:12),
          decoration:BoxDecoration(color:CinemaColors.panel,borderRadius:BorderRadius.circular(8)),
          child:Row(children:[Icon(fieldIcon,size:20),const SizedBox(width:8),
            Expanded(child:Text(value.text.isEmpty?placeholder:value.text,maxLines:1,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:18,color:value.text.isEmpty?CinemaColors.muted:CinemaColors.ink)))]))),
        const SizedBox(height:6),
        if(nativeKey!=null&&onNative!=null)SizedBox(height:40,child:RemoteTile(
          focusNode:nativeKey,label:'Use TV keyboard',revealOnFocus:false,onPressed:onNative!,
          child:const Center(child:Row(mainAxisSize:MainAxisSize.min,children:[
            Icon(Icons.keyboard_outlined,size:19),SizedBox(width:7),Text('Use TV keyboard',style:TextStyle(fontSize:12))])))),
        for(int row=0;row<6;row++)Row(children:[
          for(int col=0;col<6;col++)Expanded(child:SizedBox(height:keyHeight,child:tile(row*6+col,letters[row*6+col]))),
        ]),
        Row(children:[
          Expanded(child:SizedBox(height:keyHeight,child:tile(36,'Space'))),
          Expanded(child:SizedBox(height:keyHeight,child:tile(37,'Backspace',icon:Icons.backspace_outlined))),
          Expanded(child:SizedBox(height:keyHeight,child:tile(38,'Clear'))),
          Expanded(child:SizedBox(height:keyHeight,child:tile(39,actionLabel,icon:actionIcon))),
        ]),
      ]));
    }));
}
