import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../holiday/holiday_screen.dart';
import '../../back_navigation.dart';

const holidayReleaseVersion='0.6.1';
const holidayReleaseCode=42;

/// Owner-approved holiday content. Debug previews use the same release widget;
/// regular startup is gated by the installation-wide calendar campaign.
Widget buildV061(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_HolidayReleasePreview(acknowledge:acknowledge);

class _HolidayReleasePreview extends StatefulWidget{
  final Future<void> Function() acknowledge;
  const _HolidayReleasePreview({required this.acknowledge});
  @override State<_HolidayReleasePreview> createState()=>_HolidayReleasePreviewState();
}
class _HolidayReleasePreviewState extends State<_HolidayReleasePreview>{
  late final Future<Uint8List?> qr=loadHolidayQr();
  @override Widget build(BuildContext context){
    if(!holidayActive(DateTime.now())){
      return BackNavigationScope(child:AlertDialog(
        title:const Text('isme.gg v0.6.1'),
        content:const Text('The seasonal greeting has ended.'),
        actions:[TextButton(onPressed:()async{
          await widget.acknowledge();
          if(context.mounted)popCurrentPage(context);
        },child:const Text('Close'))]));
    }
    return FutureBuilder<Uint8List?>(future:qr,builder:(context,snapshot)=>
      HolidayScreen(tv:false,qr:snapshot.data,acknowledge:widget.acknowledge));
  }
}
