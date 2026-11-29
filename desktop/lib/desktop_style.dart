import 'package:flutter/material.dart';
import 'package:ismegg/design.dart';

/// Desktop-only palette: artwork remains the primary source of color.
abstract final class DesktopStyle {
  static const canvas=Color(0xFF0D0D0F);
  static const rail=Color(0xFF111113);
  static const panel=Color(0xFF1A1A1D);
  static const control=Color(0xFF232326);
  static const line=Color(0xFF2B2B30);
  static const ink=CinemaColors.ink;
  static const muted=Color(0xFFAAAAAA);
  static const accent=CinemaColors.accent;
  static const scrim=Color(0xCC080808);
  static const railWidth=64.0;
  static const sidebarWidth=224.0;
  static const gutter=28.0;
  static const radius=10.0;
  static const posterWidth=196.0;
  static const posterGap=18.0;
  static const posterHeight=294.0;
  static const shelfHeight=360.0;
  static Duration motion(BuildContext context,[int ms=220])=>
    MediaQuery.disableAnimationsOf(context)?Duration.zero:Duration(milliseconds:ms);
  static ThemeData theme(){
    final base=cinemaTheme();
    const shape=RoundedRectangleBorder(borderRadius:BorderRadius.all(Radius.circular(radius)));
    return base.copyWith(
      scaffoldBackgroundColor:canvas,canvasColor:canvas,
      visualDensity:VisualDensity.compact,materialTapTargetSize:MaterialTapTargetSize.shrinkWrap,
      colorScheme:const ColorScheme.dark(primary:accent,onPrimary:canvas,surface:panel,
        onSurface:ink,secondary:accent,onSecondary:canvas,secondaryContainer:control,onSecondaryContainer:ink),
      textTheme:base.textTheme.apply(fontFamily:'packages/ismegg/Poppins',bodyColor:ink,displayColor:ink),
      inputDecorationTheme:const InputDecorationTheme(
        filled:true,fillColor:control,isDense:true,contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:11),
        border:OutlineInputBorder(borderRadius:BorderRadius.all(Radius.circular(radius)),borderSide:BorderSide.none),
        focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.all(Radius.circular(radius)),borderSide:BorderSide(color:accent))),
      filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(shape:shape,minimumSize:const Size(0,46),
        padding:const EdgeInsets.symmetric(horizontal:20,vertical:12),textStyle:const TextStyle(fontSize:14,fontWeight:FontWeight.w600))),
      outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(shape:shape,
        foregroundColor:ink,side:const BorderSide(color:line),minimumSize:const Size(0,46),padding:const EdgeInsets.symmetric(horizontal:16,vertical:10))),
      tooltipTheme:const TooltipThemeData(waitDuration:Duration(milliseconds:450)),
      dividerTheme:const DividerThemeData(color:line,space:1),
      cardTheme:const CardThemeData(color:panel,elevation:0,margin:EdgeInsets.zero,shape:shape),
    );
  }
}

class DesktopTag extends StatelessWidget{
  final String text;
  final bool highlighted;
  const DesktopTag(this.text,{super.key,this.highlighted=false});
  @override Widget build(BuildContext context)=>DecoratedBox(
    decoration:BoxDecoration(color:highlighted?DesktopStyle.accent.withValues(alpha:.18):DesktopStyle.control,
      borderRadius:BorderRadius.circular(6)),
    child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
      child:Text(text,style:TextStyle(fontSize:12,fontWeight:FontWeight.w600,
        color:highlighted?DesktopStyle.accent:DesktopStyle.muted))));
}
class DesktopSkeleton extends StatelessWidget{
  final double? height,width;
  const DesktopSkeleton({super.key,this.height,this.width});
  @override Widget build(BuildContext context)=>Container(height:height,width:width,
    decoration:BoxDecoration(color:DesktopStyle.panel,borderRadius:BorderRadius.circular(DesktopStyle.radius)));
}
