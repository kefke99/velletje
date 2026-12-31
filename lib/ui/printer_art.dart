import 'package:flutter/material.dart';

/// Eenvoudige tekening van een draagbare rolprinter, van voren.
class PrinterArt extends StatelessWidget {
  const PrinterArt({super.key, required this.width, this.led = const Color(0xFF39D98A)});
  final double width;
  final Color led;
  double get height => heightFor(width);
  static double heightFor(double w) => w * .19;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(width, height), painter: _Art(led));
}

class _Art extends CustomPainter {
  _Art(this.led);
  final Color led;
  @override
  void paint(Canvas c, Size s) {
    final u = s.width / 100;
    final body = Offset.zero & s;
    final shape = RSuperellipse.fromRectAndRadius(body, Radius.circular(6.5 * u));
    c.drawRSuperellipse(shape.shift(Offset(0, 1.6 * u)), Paint()
      ..color = const Color(0x40000000)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.4 * u));
    c.drawRSuperellipse(shape, Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0, .5, .82, 1],
        colors: [Color(0xFFFFFFFF), Color(0xFFF2F2EF), Color(0xFFDFDFDB), Color(0xFFC9C9C5)],
      ).createShader(body));
    // Klepnaad
    c.drawLine(Offset(4 * u, s.height * .46), Offset(96 * u, s.height * .46), Paint()
      ..color = const Color(0x1F000000)
      ..strokeWidth = .28 * u);
    // Uitvoersleuf
    c.drawRRect(RRect.fromLTRBR(8 * u, s.height * .80, 92 * u, s.height * .90, Radius.circular(u)),
        Paint()..color = const Color(0xFF26272A));
    // Knop met lampje
    final knob = Offset(9.5 * u, s.height * .25);
    c.drawCircle(knob, 2.1 * u, Paint()..color = const Color(0xFFDADAD6));
    c.drawCircle(knob, 1.7 * u, Paint()..color = const Color(0xFFF7F7F5));
    c.drawCircle(knob, 1.5 * u, Paint()
      ..color = led.withValues(alpha: .55)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.1 * u));
    c.drawCircle(knob, .6 * u, Paint()..color = led);
    for (final x in [14.0, 82.0]) {
      c.drawRRect(RRect.fromLTRBR(x * u, s.height * .58, (x + 4) * u, s.height * .68, Radius.circular(u)),
          Paint()..color = const Color(0xFFB4B5B7));
    }
  }

  @override
  bool shouldRepaint(_Art o) => o.led != led;
}

const paperWhite = Color(0xFFFDFDFB);

/// Gekartelde onderrand van gescheurd papier.
class TornClipper extends CustomClipper<Path> {
  const TornClipper({this.top = true, this.bottom = true});
  final bool top, bottom;
  @override
  Path getClip(Size s) {
    const t = 3.0;
    final n = (s.width / 5).floor();
    final step = s.width / n;
    final p = Path()..moveTo(0, top ? t : 0);
    if (top) {
      for (var i = 0; i < n; i++) {
        p
          ..lineTo(step * (i + .5), 0)
          ..lineTo(step * (i + 1), t);
      }
    } else {
      p.lineTo(s.width, 0);
    }
    p.lineTo(s.width, s.height - (bottom ? t : 0));
    if (bottom) {
      for (var i = n; i > 0; i--) {
        p
          ..lineTo(step * (i - .5), s.height)
          ..lineTo(step * (i - 1), s.height - t);
      }
    } else {
      p.lineTo(0, s.height);
    }
    return p..close();
  }

  @override
  bool shouldReclip(TornClipper o) => o.top != top || o.bottom != bottom;
}
