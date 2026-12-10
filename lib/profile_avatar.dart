import 'dart:convert';
import 'package:flutter/material.dart';
import 'dicebear_avatar_assets.dart';

/// Fixed CC0 DiceBear artwork generated offline; never transmits profile names.
class ProfileAvatar extends StatelessWidget {
  final String avatar;
  final double size;
  const ProfileAvatar({super.key,required this.avatar,this.size=72});
  static final _images=<String,MemoryImage>{};
  static MemoryImage imageFor(String avatar){
    final key=diceBearAvatarPng.containsKey(avatar)?avatar:'isme';
    return _images.putIfAbsent(key,()=>MemoryImage(base64Decode(diceBearAvatarPng[key]!)));
  }
  @override Widget build(BuildContext context)=>ClipRRect(borderRadius:BorderRadius.circular(size*.12),child:Image(
    image:imageFor(avatar),width:size,height:size,fit:BoxFit.cover,
    excludeFromSemantics:true,filterQuality:FilterQuality.medium));
}
