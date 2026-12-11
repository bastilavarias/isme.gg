import 'package:flutter/material.dart';
import 'design.dart';

/// Shared app wordmark. Keep the complete .gg suffix in the brand orange.
class Wordmark extends StatelessWidget {
  static const suffixColor=Color(0xFFFF8617);
  final double size;
  const Wordmark({super.key,this.size=24});
  @override Widget build(BuildContext context)=>Text.rich(
    TextSpan(style:TextStyle(fontFamily:'Poppins',fontSize:size,fontWeight:FontWeight.w800,
      letterSpacing:-size/40,color:CinemaColors.ink),children:const [
      TextSpan(text:'isme'),TextSpan(text:'.gg',style:TextStyle(color:suffixColor)),
    ]),textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis,
  );
}
