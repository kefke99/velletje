import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../imaging/compose.dart';
import '../model.dart';
import 'printer_art.dart';
import 'theme.dart';

/// Het vel, op schaal. Slepen verplaatst het beeld; knijpen of scrollen maakt het groter.
class PagePreview extends StatefulWidget {
  const PagePreview(this.m, {super.key});
  final AppModel m;
  @override
  State<PagePreview> createState() => _PagePreviewState();
}

class _PagePreviewState extends State<PagePreview> {
  Look? _start;
  Offset _from = Offset.zero;
  Timer? _wheel;

  AppModel get m => widget.m;

  void _zoom(double f) {
    m.edit((l) => l.copyWith(scale: (l.scale * f).clamp(.1, 6)), settle: false);
    if (!m.interacting) m.interact(true);
    _wheel?.cancel();
    _wheel = Timer(const Duration(milliseconds: 260), () => m.interact(false));
  }

  @override
  void dispose() {
    _wheel?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = m.current;
    if (p == null) return const SizedBox();
    return LayoutBuilder(builder: (context, box) {
      final live = m.live;
      final at = live == null
          ? null
          : place(Size(live.width.toDouble(), live.height.toDouble()), p.look, m.paper, top: p.source.isText);
      final w = m.paper.dots.toDouble();
      var h = at?.size.height ?? (m.paper.rows ?? 1600).toDouble();
      final showLive = live != null && (m.interacting || !m.previewFresh && m.previewId != p.id);
      final img = m.preview;
      if (!showLive && img != null && m.previewId == p.id) h = img.height * w / img.width;
      const label = 30.0;
      final k = min(box.maxWidth / w, (box.maxHeight - label) / h);
      final size = Size(w * k, h * k);
      final cs = Theme.of(context).colorScheme;
      final cm = (h / 80).toStringAsFixed(1).replaceAll('.', ',');
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Semantics(
            image: true,
            label: 'Voorbeeld van ${p.source.label}. Sleep om te verplaatsen, knijp om te schalen.',
            child: Listener(
              onPointerSignal: (e) {
                if (e is PointerScrollEvent) _zoom(exp(-e.scrollDelta.dy / 700));
              },
              child: GestureDetector(
                onDoubleTap: () => m.edit((l) => l.copyWith(scale: 1, dx: 0, dy: 0)),
                onScaleStart: (d) {
                  _start = p.look;
                  _from = d.localFocalPoint;
                  m.interact(true);
                },
                onScaleUpdate: (d) {
                  final s = _start;
                  if (s == null) return;
                  final delta = (d.localFocalPoint - _from) / k / 8;
                  m.edit(
                      (l) => l.copyWith(
                          scale: (s.scale * d.scale).clamp(.1, 6), dx: s.dx + delta.dx, dy: s.dy + delta.dy),
                      settle: false);
                },
                onScaleEnd: (_) => m.interact(false),
                child: AnimatedContainer(
                  duration: Duration(milliseconds: m.interacting || calm(context) ? 0 : 320),
                  curve: smooth,
                  width: size.width,
                  height: size.height,
                  decoration: const BoxDecoration(boxShadow: [
                    BoxShadow(color: Color(0x33000000), blurRadius: 40, offset: Offset(0, 18)),
                    BoxShadow(color: Color(0x1F000000), blurRadius: 5, offset: Offset(0, 1)),
                  ]),
                  child: ClipPath(
                    clipper: const TornClipper(),
                    child: ColoredBox(
                      color: paperWhite,
                      child: showLive
                          ? CustomPaint(painter: _Live(live, p.look, m.paper, at!), size: size)
                          : m.previewError != null && m.previewFresh
                              ? Center(child: Text(m.previewError!, style: const TextStyle(color: Colors.black54)))
                              : img == null || m.previewId != p.id
                                  ? const Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)))
                                  : RawImage(
                                      image: k * MediaQuery.devicePixelRatioOf(context) > .75 ? img : m.previewHalf ?? img,
                                      fit: BoxFit.fill,
                                      filterQuality: FilterQuality.medium,
                                      color: paperWhite,
                                      colorBlendMode: BlendMode.multiply,
                                    ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: label,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Text(
                '${m.paper.width.round()} mm × $cm cm',
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant, fontFeatures: const [ui.FontFeature.tabularFigures()]),
              ),
            ),
          ),
        ]),
      );
    });
  }
}

class _Live extends CustomPainter {
  _Live(this.img, this.look, this.paper, this.at);
  final ui.Image img;
  final Look look;
  final PaperSetup paper;
  final Placement at;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / at.size.width, s.height / at.size.height);
    c.saveLayer(Offset.zero & at.size, Paint()
      ..colorFilter = const ColorFilter.matrix([.3, .59, .11, 0, 0, .3, .59, .11, 0, 0, .3, .59, .11, 0, 0, 0, 0, 0, 1, 0]));
    paintPage(c, img, look, paper, at);
    c.restore();
    final m = paper.marginDots.toDouble();
    c.drawRect(
        Rect.fromLTWH(m, m, at.size.width - 2 * m, at.size.height - 2 * m),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = const Color(0x40808080));
  }

  @override
  bool shouldRepaint(_Live o) => true;
}

/// Bekijk elk gedrukt puntje van dichtbij.
void showDots(BuildContext context, AppModel m) {
  final img = m.preview;
  if (img == null) return;
  showDialog<void>(
    context: context,
    builder: (context) => Dialog.fullscreen(
      backgroundColor: const Color(0xFF2A2B2F),
      child: Stack(children: [
        InteractiveViewer(
          maxScale: 24,
          minScale: .3,
          constrained: false,
          boundaryMargin: const EdgeInsets.all(600),
          child: ColoredBox(color: paperWhite, child: RawImage(image: img, filterQuality: FilterQuality.none)),
        ),
        Positioned(
          top: 20,
          right: 20,
          child: SafeArea(
            child: FilledButton.icon(
                onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded), label: const Text('Sluiten')),
          ),
        ),
      ]),
    ),
  );
}
