// QR dialog is kept independent from the full-screen layout.
part of 'holiday_screen.dart';

class _HolidayQrDialog extends StatefulWidget {
  final Uint8List qr;
  final bool canSave;
  final Widget Function(double) image;
  const _HolidayQrDialog({required this.qr,required this.canSave,required this.image});
  @override State<_HolidayQrDialog> createState()=>_HolidayQrDialogState();
}

class _HolidayQrDialogState extends State<_HolidayQrDialog> {
  bool saving=false,saved=false;
  String? status;
  Future<void> save() async {
    if(saving||saved)return;
    setState((){saving=true;status=null;});
    try{
      final result=await const MethodChannel('gg.isme/holiday_qr').invokeMethod<String>('save',widget.qr);
      if(!mounted)return;
      setState((){
        saved=result=='gallery'||result=='file';
        status=result=='gallery'?'Saved to gallery · Pictures/isme.gg':
          result=='file'?'QR saved.':result==null?null:'Could not save. Try again.';
      });
    }catch(_){
      if(mounted)setState(()=>status='Could not save QR. Please try again.');
    }finally{
      if(mounted)setState(()=>saving=false);
    }
  }
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Namamasko po!',textAlign:TextAlign.center),
    scrollable:true,
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      widget.image(math.min(440.0,math.min(MediaQuery.sizeOf(context).width-96,
        MediaQuery.sizeOf(context).height-(widget.canSave?260:200))).clamp(64.0,440.0).toDouble()),
      if(status!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(status!,
        textAlign:TextAlign.center,style:const TextStyle(fontSize:12))),
    ]),
    actions:[
      if(widget.canSave)TextButton.icon(onPressed:saving||saved?null:save,
        icon:Icon(saved?Icons.check:Icons.download_outlined),
        label:Text(saving?'Saving…':saved?'Saved':'Save QR')),
      FilledButton(autofocus:true,onPressed:()=>Navigator.pop(context),child:const Text('Close')),
    ],
  );
}
