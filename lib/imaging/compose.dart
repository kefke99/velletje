import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../printer/protocol.dart';
import 'raster.dart';
import 'sources.dart';

enum Fit {
  contain('Passend'),
  cover('Vullend'),
  width('Op breedte'),
  real('Ware grootte');

  const Fit(this.label);
  final String label;
}

enum PaperLength {
  a4('A4', 297),
  a5('A5', 210),
  a6('A6', 148),
  auto('Inhoud', 0),
  custom('Eigen', -1);

  const PaperLength(this.label, this.mm);
  final String label;
  final double mm;
}

class PaperSetup {
  const PaperSetup({
    this.width = 210,
    this.length = PaperLength.a4,
    this.customLength = 150,
    this.margin = 4,
    this.trimBottom = false,
    this.cutLine = false,
  });
  final double width, customLength, margin;
  final PaperLength length;
  final bool trimBottom, cutLine;

  PaperSetup copyWith(
          {double? width, double? customLength, double? margin, PaperLength? length, bool? trimBottom, bool? cutLine}) =>
      PaperSetup(
        width: width ?? this.width,
        customLength: customLength ?? this.customLength,
        margin: margin ?? this.margin,
        length: length ?? this.length,
        trimBottom: trimBottom ?? this.trimBottom,
        cutLine: cutLine ?? this.cutLine,
      );

  double? get mm => switch (length) {
        PaperLength.auto => null,
        PaperLength.custom => customLength,
        _ => length.mm,
      };

  int get dots => min((width * dotsPerMm).round(), headDots);
  int? get rows => mm == null ? null : (mm! * dotsPerMm).round();
  int get marginDots => (margin * dotsPerMm).round();
  int get contentW => dots - 2 * marginDots;

  @override
  bool operator ==(Object other) =>
      other is PaperSetup &&
      other.width == width &&
      other.customLength == customLength &&
      other.margin == margin &&
      other.length == length &&
      other.trimBottom == trimBottom &&
      other.cutLine == cutLine;
  @override
  int get hashCode => Object.hash(width, customLength, margin, length, trimBottom, cutLine);
}

/// Bewerking van één pagina.
class Look {
  const Look({
    this.fit = Fit.contain,
    this.scale = 1,
    this.dx = 0,
    this.dy = 0,
    this.turns = 0,
    this.mirror = false,
    this.invert = false,
    this.light = 0,
    this.contrast = 0,
    this.sharpen = 0,
    this.threshold = 150,
    this.dpi = 203,
    this.dither = Dither.auto,
    this.crop = const Rect.fromLTWH(0, 0, 1, 1),
  });
  final Fit fit;
  final double scale;

  /// Verschuiving in mm vanaf het midden.
  final double dx, dy;

  /// Kwartslagen.
  final int turns;
  final bool mirror, invert;
  final double light, contrast, sharpen;
  final int threshold, dpi;
  final Dither dither;

  /// Uitsnede van de bron, 0 tot 1. Wordt gebruikt voor posters.
  final Rect crop;

  Look copyWith({
    Fit? fit,
    double? scale,
    double? dx,
    double? dy,
    int? turns,
    bool? mirror,
    bool? invert,
    double? light,
    double? contrast,
    double? sharpen,
    int? threshold,
    int? dpi,
    Dither? dither,
    Rect? crop,
  }) =>
      Look(
        fit: fit ?? this.fit,
        scale: scale ?? this.scale,
        dx: dx ?? this.dx,
        dy: dy ?? this.dy,
        turns: turns ?? this.turns,
        mirror: mirror ?? this.mirror,
        invert: invert ?? this.invert,
        light: light ?? this.light,
        contrast: contrast ?? this.contrast,
        sharpen: sharpen ?? this.sharpen,
        threshold: threshold ?? this.threshold,
        dpi: dpi ?? this.dpi,
        dither: dither ?? this.dither,
        crop: crop ?? this.crop,
      );
}

/// Waar het beeld op het papier komt, in punten.
class Placement {
  Placement(this.size, this.center, this.drawn);

  /// Papier.
  final Size size;
  final Offset center;

  /// Beeld na draaien en schalen.
  final Size drawn;
}

/// Langer dan dit past niet in één beeld op de grafische kaart.
const maxPageRows = 8000;

Placement place(Size source, Look l, PaperSetup p, {bool top = false}) {
  final sw = source.width * l.crop.width, sh = source.height * l.crop.height;
  final odd = l.turns.isOdd;
  final rw = odd ? sh : sw, rh = odd ? sw : sh;
  final m = p.marginDots.toDouble(), aw = p.contentW.toDouble();
  final fixed = p.rows;
  if (fixed == null) {
    final s = (l.fit == Fit.real ? 1.0 : aw / rw) * l.scale;
    final h = (rh * s + 2 * m).clamp(80, maxPageRows).toDouble();
    return Placement(Size(p.dots.toDouble(), h), Offset(p.dots / 2 + l.dx * dotsPerMm, h / 2 + l.dy * dotsPerMm),
        Size(rw * s, rh * s));
  }
  final ah = max(fixed - 2 * m, 1.0);
  final base = switch (l.fit) {
    Fit.contain => min(aw / rw, ah / rh),
    Fit.cover => max(aw / rw, ah / rh),
    Fit.width => aw / rw,
    Fit.real => 1.0,
  };
  final s = base * l.scale;
  final y = top ? m + rh * s / 2 : fixed / 2;
  return Placement(Size(p.dots.toDouble(), fixed.toDouble()),
      Offset(p.dots / 2 + l.dx * dotsPerMm, y + l.dy * dotsPerMm), Size(rw * s, rh * s));
}

const _negative = ColorFilter.matrix([-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0]);

void paintPage(Canvas c, ui.Image img, Look l, PaperSetup p, Placement at) {
  c.save();
  final m = p.marginDots.toDouble();
  c.clipRect(Rect.fromLTWH(m, m, at.size.width - 2 * m, at.size.height - 2 * m));
  c.translate(at.center.dx, at.center.dy);
  if (l.mirror) c.scale(-1, 1);
  c.rotate(l.turns * pi / 2);
  final odd = l.turns.isOdd;
  final w = odd ? at.drawn.height : at.drawn.width, h = odd ? at.drawn.width : at.drawn.height;
  final src = Rect.fromLTWH(l.crop.left * img.width, l.crop.top * img.height, l.crop.width * img.width,
      l.crop.height * img.height);
  // Bijna één op één: geen filter, dan blijven letters strak.
  final one = (w / src.width - 1).abs() < 0.002;
  c.drawImageRect(
      img,
      src,
      Rect.fromCenter(center: Offset.zero, width: w, height: h),
      Paint()
        ..filterQuality = one ? FilterQuality.none : FilterQuality.medium
        ..colorFilter = l.invert ? _negative : null);
  c.restore();
}

Future<RasterResult> renderPage(Source source, Look l, PaperSetup p) async {
  final img = await source.image(p.contentW);
  final at = place(Size(img.width.toDouble(), img.height.toDouble()), l, p, top: source.isText);
  final outW = at.size.width.round(), outH = at.size.height.round();
  final k = l.dpi >= 203 ? 1.0 : l.dpi / 203;
  final w = max(8, (outW * k).round()), h = max(8, (outH * k).round());
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFFFFFFFF));
  c.scale(w / outW, h / outH);
  paintPage(c, img, l, p, at);
  final pic = rec.endRecording();
  final flat = await pic.toImage(w, h);
  final data = await flat.toByteData(format: ui.ImageByteFormat.rawRgba);
  pic.dispose();
  flat.dispose();
  return compute(
      rasterize,
      RasterJob(
        rgba: data!.buffer.asUint8List(),
        w: w,
        h: h,
        outW: outW,
        outH: outH,
        dither: l.dither,
        light: l.light,
        contrast: l.contrast,
        sharpen: l.sharpen,
        threshold: l.threshold,
        trimBottom: p.trimBottom || p.length == PaperLength.auto,
        bottomMargin: p.marginDots,
        left: (headDots - outW) ~/ 2,
        cutLine: p.cutLine,
      ));
}

Future<ui.Image> imageFrom(Uint8List rgba, int w, int h) async {
  final b = await ui.ImmutableBuffer.fromUint8List(rgba);
  final d = ui.ImageDescriptor.raw(b, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
  final f = await (await d.instantiateCodec()).getNextFrame();
  d.dispose();
  b.dispose();
  return f.image;
}
