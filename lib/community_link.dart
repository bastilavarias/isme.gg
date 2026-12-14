import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'design.dart';

const facebookUrl = 'https://www.facebook.com/profile.php?id=61597593624480';
const facebookLabel = 'Follow us on Facebook';

class FacebookIcon extends StatelessWidget {
  const FacebookIcon({super.key, this.size = 24});
  final double size;
  @override
  Widget build(BuildContext context) =>
      Icon(Icons.facebook, color: const Color(0xFF1877F2), size: size);
}

/// Android uses the native external intent; desktop supplies its existing
/// url_launcher callback. TV and failed launches show the offline QR.
Future<void> openFacebookPage(BuildContext context, {
  required bool tv, Future<bool> Function(Uri)? launch,
}) async {
  if (!tv) {
    try {
      if (launch != null) {
        if (await launch(Uri.parse(facebookUrl))) return;
      } else {
        await const MethodChannel('gg.isme/native').invokeMethod<void>(
          'openFacebookPage', facebookUrl);
        return;
      }
    } catch (_) {
      // No external handler: offer a scannable fallback.
    }
  }
  if (context.mounted) await showFacebookQr(context);
}

Future<void> showFacebookQr(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => Shortcuts(shortcuts: const {
    SingleActivator(LogicalKeyboardKey.select, includeRepeats: false): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false): ActivateIntent(),
  }, child: AlertDialog(
    title: const Row(children: [
      FacebookIcon(),
      SizedBox(width: 12),
      Expanded(child: Text(facebookLabel)),
    ]),
    scrollable: true,
    content: SizedBox(width: 340, child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Scan with your phone to follow isme.gg on Facebook.',
          textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Semantics(image: true, label: 'Facebook page QR code',
          child: const SizedBox.square(dimension: 246,
            child: CustomPaint(painter: FacebookQrPainter()))),
        const SizedBox(height: 12),
        const Text(facebookUrl, textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: CinemaColors.muted)),
      ],
    )),
    actions: [
      FilledButton(autofocus: true, onPressed: () => Navigator.pop(ctx),
        child: const Text('Close')),
    ],
  )),
);

// QR version 4, error correction M, including a four-module quiet zone.
// Encodes facebookUrl exactly. No additional dependency or network call.
const facebookQrModules = <String>[
  '00000000000000000000000000000000000000000',
  '00000000000000000000000000000000000000000',
  '00000000000000000000000000000000000000000',
  '00000000000000000000000000000000000000000',
  '00001111111001100100111111010011111110000',
  '00001000001000011111001000101010000010000',
  '00001011101010100100101111110010111010000',
  '00001011101011011011111110000010111010000',
  '00001011101010010101000101111010111010000',
  '00001000001010001001111001000010000010000',
  '00001111111010101010101010101011111110000',
  '00000000000010000011000011101000000000000',
  '00001011111001010111010000111011111000000',
  '00001111010001001000101101010011011110000',
  '00000101111100100001101011101100101100000',
  '00000010110010001010101101110000111010000',
  '00000111011010010000001110010001110110000',
  '00001001000111111111111101111110001110000',
  '00001011001111110010010000000110001100000',
  '00000111100001011010100011100111111000000',
  '00000011111010000010010000101101100010000',
  '00000001110110100000111110011111011010000',
  '00000110101000100111010011000111101000000',
  '00001011100101101010011111110101111100000',
  '00000010101101001011100110000001110100000',
  '00001000010101010001011101111110000010000',
  '00001010011101110101100001100100101100000',
  '00001001110100011101000101101110111010000',
  '00001000101010110101111000101111110100000',
  '00000000000010101010101111011000101010000',
  '00001111111001011011001010011010101100000',
  '00001000001010011001000111111000111000000',
  '00001011101011100101001110001111110110000',
  '00001011101010111011110101110100101110000',
  '00001011101011100000010000011111001000000',
  '00001000001000110110100111010100101000000',
  '00001111111011101000110000101011010100000',
  '00000000000000000000000000000000000000000',
  '00000000000000000000000000000000000000000',
  '00000000000000000000000000000000000000000',
  '00000000000000000000000000000000000000000',
];

class FacebookQrPainter extends CustomPainter {
  const FacebookQrPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final unit = size.shortestSide / facebookQrModules.length;
    final origin = Offset((size.width - unit * facebookQrModules.length)/2,
      (size.height - unit * facebookQrModules.length)/2);
    final ink = Paint()..color = Colors.black..isAntiAlias = false;
    for (var y = 0; y < facebookQrModules.length; y++) {
      for (var x = 0; x < facebookQrModules[y].length; x++) {
        if (facebookQrModules[y][x] == '1') {
          canvas.drawRect(Rect.fromLTWH(origin.dx+x*unit, origin.dy+y*unit,
            unit, unit), ink);
        }
      }
    }
  }
  @override
  bool shouldRepaint(FacebookQrPainter oldDelegate) => false;
}
