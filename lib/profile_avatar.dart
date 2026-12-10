import 'package:flutter/material.dart';

/// Original, bundled vector mascots. No downloads, external artwork or fonts.
class ProfileAvatar extends StatelessWidget {
  final String avatar;
  final double size;
  const ProfileAvatar({super.key,required this.avatar,this.size=72});
  @override Widget build(BuildContext context)=>SizedBox.square(dimension:size,
    child:CustomPaint(painter:_AvatarPainter(avatar)));
}
class _AvatarPainter extends CustomPainter {
  final String avatar;
  const _AvatarPainter(this.avatar);
  @override void paint(Canvas c,Size size){
    c.save();
    c.scale(size.width/100,size.height/100);
    final palette=switch(avatar){
      'latte'=>(const Color(0xFF7D9AA1),const Color(0xFFF7E4CF),const Color(0xFFB98568)),
      'mocha'=>(const Color(0xFF8474A6),const Color(0xFF9B6448),const Color(0xFF533A32)),
      'milo'=>(const Color(0xFF769C78),const Color(0xFFF2D394),const Color(0xFFCB874D)),
      _=>(const Color(0xFFFF8617),const Color(0xFFE0B38A),const Color(0xFF604337)),
    };
    final paint=Paint()..isAntiAlias=true;
    void oval(double x,double y,double w,double h,Color color){
      paint.color=color;c.drawOval(Rect.fromLTWH(x,y,w,h),paint);
    }
    oval(0,0,100,100,palette.$1);
    c.clipPath(Path()..addOval(const Rect.fromLTWH(0,0,100,100)));
    oval(15,18,25,39,palette.$3);
    oval(60,18,25,39,palette.$3);
    oval(19,22,62,67,palette.$2);
    oval(30,46,12,13,const Color(0xFF251C1B));
    oval(58,46,12,13,const Color(0xFF251C1B));
    oval(33,48,4,4,Colors.white);
    oval(61,48,4,4,Colors.white);
    oval(32,59,36,26,palette.$3);
    oval(43,61,14,9,const Color(0xFF251C1B));
    oval(45,74,10,7,const Color(0xFFFFA4A4));
    paint.color=palette.$3;paint.strokeWidth=2;paint.style=PaintingStyle.stroke;
    c.drawArc(const Rect.fromLTWH(37,32,26,10),3.4,2.6,false,paint);
    c.restore();
  }
  @override bool shouldRepaint(covariant _AvatarPainter old)=>old.avatar!=avatar;
}
