/// Van kleurenbeeld naar zwarte punten. Draait in een isolate.
library;

import 'dart:math';
import 'dart:typed_data';

import '../printer/protocol.dart';

enum Dither {
  auto('Automatisch', 'Tekst strak, foto\'s met raster'),
  smooth('Foto', 'Fijne, vloeiende grijstinten'),
  punchy('Contrastrijk', 'Helder, met diepe zwarten'),
  dots('Krant', 'Ronde rasterpunten'),
  pattern('Patroon', 'Regelmatig retro-raster'),
  sharp('Zwart-wit', 'Alleen puur zwart en wit'),
  sketch('Kleurplaat', 'Alleen de lijnen');

  const Dither(this.label, this.help);
  final String label, help;
}

class RasterJob {
  RasterJob({
    required this.rgba,
    required this.w,
    required this.h,
    required this.outW,
    required this.outH,
    this.dither = Dither.auto,
    this.light = 0,
    this.contrast = 0,
    this.sharpen = 0,
    this.threshold = 150,
    this.trimBottom = false,
    this.bottomMargin = 0,
    this.left = 0,
    this.cutLine = false,
  });

  /// Beeld op werkresolutie [w]×[h]; het papier is [outW]×[outH] punten.
  final Uint8List rgba;
  final int w, h, outW, outH;
  final Dither dither;

  /// -100 tot 100.
  final double light, contrast;

  /// 0 tot 100.
  final double sharpen;
  final int threshold;
  final bool trimBottom, cutLine;
  final int bottomMargin;

  /// Eerste punt van de printkop boven het papier.
  final int left;
}

class RasterResult {
  RasterResult(this.bits, this.rows, this.preview, this.previewW, this.half, this.thumb, this.thumbW, this.thumbH, this.black);
  final Uint8List bits;
  final int rows;

  /// RGBA van precies wat er gedrukt wordt, op papierbreedte.
  final Uint8List preview;
  final int previewW;
  /// Half formaat met grijzen: oogt op het scherm zoals het papier van een afstand.
  final Uint8List half;
  final Uint8List thumb;
  final int thumbW, thumbH;

  /// Aandeel zwart, 0 tot 1.
  final double black;
}

Uint8List toGray(RasterJob j) {
  final curve = Uint8List(256);
  final k = tan((j.contrast / 100 * 0.9 + 1) * pi / 4);
  for (var i = 0; i < 256; i++) {
    final v = i.toDouble();
    curve[i] = ((v - 128) * k + 128 + j.light * 1.28).round().clamp(0, 255);
  }
  final n = j.w * j.h;
  final out = Uint8List(n);
  final px = j.rgba;
  for (var i = 0, p = 0; i < n; i++, p += 4) {
    out[i] = curve[(px[p] * 77 + px[p + 1] * 150 + px[p + 2] * 29) >> 8];
  }
  return j.sharpen > 0 ? _sharpen(out, j.w, j.h, j.sharpen / 50) : out;
}

/// Gemiddelde over een vierkant met straal [r], via lopende sommen.
Uint8List boxBlur(Uint8List g, int w, int h, int r) {
  final mid = Uint8List(g.length), out = Uint8List(g.length);
  final n = 2 * r + 1;
  for (var y = 0; y < h; y++) {
    final o = y * w;
    var s = 0;
    for (var x = -r; x <= r; x++) {
      s += g[o + x.clamp(0, w - 1)];
    }
    for (var x = 0; x < w; x++) {
      mid[o + x] = s ~/ n;
      s += g[o + min(x + r + 1, w - 1)] - g[o + max(x - r, 0)];
    }
  }
  for (var x = 0; x < w; x++) {
    var s = 0;
    for (var y = -r; y <= r; y++) {
      s += mid[y.clamp(0, h - 1) * w + x];
    }
    for (var y = 0; y < h; y++) {
      out[y * w + x] = s ~/ n;
      s += mid[min(y + r + 1, h - 1) * w + x] - mid[max(y - r, 0) * w + x];
    }
  }
  return out;
}

Uint8List _sharpen(Uint8List g, int w, int h, double amount) {
  final soft = boxBlur(g, w, h, 2);
  for (var i = 0; i < g.length; i++) {
    soft[i] = (g[i] + (g[i] - soft[i]) * amount).round().clamp(0, 255);
  }
  return soft;
}

Uint8List _threshold(Uint8List g, int limit) {
  final out = Uint8List(g.length);
  for (var i = 0; i < g.length; i++) {
    if (g[i] < limit) out[i] = 1;
  }
  return out;
}

/// Floyd-Steinberg, heen en weer om strepen te vermijden.
Uint8List _floyd(Uint8List g, int w, int h) {
  final out = Uint8List(g.length);
  var now = Float32List(w + 2), next = Float32List(w + 2);
  for (var y = 0; y < h; y++) {
    final dir = y.isOdd ? -1 : 1;
    var x = dir > 0 ? 0 : w - 1;
    final o = y * w;
    for (var n = 0; n < w; n++, x += dir) {
      final v = g[o + x] + now[x + 1];
      final black = v < 128;
      if (black) out[o + x] = 1;
      final e = (v - (black ? 0 : 255)) / 16;
      now[x + 1 + dir] += e * 7;
      next[x + 1 - dir] += e * 3;
      next[x + 1] += e * 5;
      next[x + 1 + dir] += e;
    }
    final t = now;
    now = next;
    next = t..fillRange(0, w + 2, 0);
  }
  return out;
}

/// Atkinson: geeft een deel van de fout weg, daardoor meer contrast.
Uint8List _atkinson(Uint8List g, int w, int h) {
  final out = Uint8List(g.length);
  final rows = List.generate(3, (_) => Float32List(w + 4));
  for (var y = 0; y < h; y++) {
    final a = rows[y % 3], b = rows[(y + 1) % 3], c = rows[(y + 2) % 3];
    final o = y * w;
    for (var x = 0; x < w; x++) {
      final i = x + 1;
      final v = g[o + x] + a[i];
      final black = v < 128;
      if (black) out[o + x] = 1;
      final e = (v - (black ? 0 : 255)) / 8;
      a[i + 1] += e;
      a[i + 2] += e;
      b[i - 1] += e;
      b[i] += e;
      b[i + 1] += e;
      c[i] += e;
    }
    a.fillRange(0, w + 4, 0);
  }
  return out;
}

const _bayer = [
  0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26, //
  12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20, 62, 30, 54, 22,
  3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25,
  15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21,
];

Uint8List _ordered(Uint8List g, int w, int h) {
  final out = Uint8List(g.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (g[y * w + x] < _bayer[(y & 7) * 8 + (x & 7)] * 4 + 2) out[y * w + x] = 1;
    }
  }
  return out;
}

/// Ronde punten onder 45 graden, zoals in de krant.
Uint8List _halftone(Uint8List g, int w, int h) {
  const cell = 16;
  final screen = Uint8List(cell * cell);
  for (var y = 0; y < cell; y++) {
    for (var x = 0; x < cell; x++) {
      final a = cos((x + y + 1) * pi / 8), b = cos((x - y) * pi / 8);
      screen[y * cell + x] = ((a + b) * 0.25 * 250 + 127.5).round().clamp(1, 254);
    }
  }
  final out = Uint8List(g.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (g[y * w + x] < screen[(y % cell) * cell + x % cell]) out[y * w + x] = 1;
    }
  }
  return out;
}

/// Lijnen: plekken die duidelijk donkerder zijn dan hun omgeving.
Uint8List _sketch(Uint8List g, int w, int h, int limit) {
  final fine = boxBlur(g, w, h, 1), wide = boxBlur(boxBlur(g, w, h, 4), w, h, 4);
  final cut = 1 - (limit / 255) * 0.14;
  final out = Uint8List(g.length);
  for (var i = 0; i < g.length; i++) {
    if (fine[i] + 6 < (wide[i] + 6) * cut) out[i] = 1;
  }
  return out;
}

/// Tekst scherp, foto's gerasterd. Een foto heeft zachte, doorlopende grijzen; tekst alleen aan de randen.
Uint8List _auto(Uint8List g, int w, int h, int limit) {
  const r = 12;
  final soft = Uint8List(g.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x, v = g[i];
      if (v > 24 &&
          v < 236 &&
          (v - g[x + 1 < w ? i + 1 : i]).abs() < 26 &&
          (v - g[y + 1 < h ? i + w : i]).abs() < 26) {
        soft[i] = 255;
      }
    }
  }
  final share = boxBlur(soft, w, h, r);
  final sharp = _threshold(g, limit), photo = _floyd(g, w, h);
  for (var i = 0; i < sharp.length; i++) {
    if (share[i] > 100) sharp[i] = photo[i];
  }
  return sharp;
}

Uint8List dither(Uint8List g, int w, int h, Dither mode, int limit) => switch (mode) {
      Dither.auto => _auto(g, w, h, limit),
      Dither.smooth => _floyd(g, w, h),
      Dither.punchy => _atkinson(g, w, h),
      Dither.dots => _halftone(g, w, h),
      Dither.pattern => _ordered(g, w, h),
      Dither.sharp => _threshold(g, limit),
      Dither.sketch => _sketch(g, w, h, limit),
    };

RasterResult rasterize(RasterJob j) {
  final low = dither(toGray(j), j.w, j.h, j.dither, j.threshold);

  var rows = j.outH;
  final mapY = Int32List(j.outH), mapX = Int32List(j.outW);
  for (var y = 0; y < j.outH; y++) {
    mapY[y] = min(y * j.h ~/ j.outH, j.h - 1) * j.w;
  }
  for (var x = 0; x < j.outW; x++) {
    mapX[x] = min(x * j.w ~/ j.outW, j.w - 1);
  }
  if (j.trimBottom) {
    var end = 0;
    for (var i = low.length - 1; i >= 0; i--) {
      if (low[i] != 0) {
        end = ((i ~/ j.w + 1) * j.outH / j.h).ceil();
        break;
      }
    }
    rows = min(j.outH, max(end + j.bottomMargin, 80));
  }

  const ink = 0xFF1B1A19, paper = 0xFFFFFFFF; // ABGR
  final bits = Uint8List(rows * rowBytes);
  final px = Uint32List(rows * j.outW)..fillRange(0, rows * j.outW, paper);
  var count = 0;
  for (var y = 0; y < rows; y++) {
    final from = mapY[y], to = y * j.outW, row = y * rowBytes;
    final line = j.cutLine && y >= rows - 3;
    for (var x = 0; x < j.outW; x++) {
      if (line ? (x ~/ 16).isEven : low[from + mapX[x]] != 0) {
        px[to + x] = ink;
        count++;
        final d = x + j.left;
        if (d >= 0 && d < headDots) bits[row + (d >> 3)] |= 0x80 >> (d & 7);
      }
    }
  }

  Uint8List shrink(int t) {
    final tw = max(1, j.outW ~/ t), th = max(1, rows ~/ t);
    final out = Uint32List(tw * th);
    for (var y = 0; y < th; y++) {
      for (var x = 0; x < tw; x++) {
        var s = 0;
        for (var dy = 0; dy < t; dy++) {
          final o = (y * t + dy) * j.outW + x * t;
          for (var dx = 0; dx < t; dx++) {
            if (px[o + dx] == ink) s++;
          }
        }
        final v = 255 - s * 228 ~/ (t * t);
        out[y * tw + x] = 0xFF000000 | v << 16 | v << 8 | v;
      }
    }
    return out.buffer.asUint8List();
  }

  return RasterResult(bits, rows, px.buffer.asUint8List(), j.outW, shrink(2), shrink(8), j.outW ~/ 8, rows ~/ 8,
      count / max(1, rows * j.outW));
}
