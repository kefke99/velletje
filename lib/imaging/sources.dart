import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:qr/qr.dart';

/// Waar een pagina vandaan komt. [image] levert het beeld, op verzoek ongeveer [width] punten breed.
abstract class Source {
  String get label;
  bool get isText => false;
  Future<ui.Image> image(int width);
}

ui.Image? _lastPdf;
Object? _lastPdfKey;

class PdfSource extends Source {
  PdfSource(this.doc, this.index);
  final PdfDocument doc;
  final int index;

  @override
  String get label => 'Pagina ${index + 1}';

  @override
  Future<ui.Image> image(int width) async {
    // Vast formaat: anderhalf keer de printkop geeft strakke letters, ook bij wat vergroten.
    const target = 2472.0;
    final key = (doc, index);
    if (_lastPdfKey == key && _lastPdf != null) return _lastPdf!;
    final p = doc.pages[index];
    final s = min(target / min(p.width, p.height), 5200 / max(p.width, p.height));
    final r = await p.render(
      fullWidth: p.width * s,
      fullHeight: p.height * s,
      backgroundColor: 0xFFFFFFFF,
    );
    if (r == null) throw Exception('Pagina ${index + 1} kan niet worden gelezen');
    final img = await r.createImage();
    r.dispose();
    _lastPdf = img;
    _lastPdfKey = key;
    return img;
  }
}

class ImageSource extends Source {
  ImageSource(this.name, this._image);
  final String name;
  final ui.Image _image;

  static Future<ImageSource> decode(String name, Uint8List data) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(data);
    final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
      final k = 4096 / max(w, h);
      return k >= 1 ? ui.TargetImageSize(width: w, height: h) : ui.TargetImageSize(width: (w * k).round());
    });
    return ImageSource(name, (await codec.getNextFrame()).image);
  }

  @override
  String get label => name;
  @override
  Future<ui.Image> image(int width) async => _image;
}

enum TextFace {
  clean('Strak', 'Inter'),
  book('Boek', 'Lora'),
  mono('Typemachine', 'JetBrainsMono');

  const TextFace(this.label, this.family);
  final String label, family;
}

class TextSpec {
  const TextSpec(this.text,
      {this.size = 12, this.bold = false, this.align = TextAlign.left, this.face = TextFace.clean});
  final String text;

  /// In punten, zoals in een tekstverwerker.
  final double size;
  final bool bold;
  final TextAlign align;
  final TextFace face;

  TextSpec copyWith({String? text, double? size, bool? bold, TextAlign? align, TextFace? face}) => TextSpec(
        text ?? this.text,
        size: size ?? this.size,
        bold: bold ?? this.bold,
        align: align ?? this.align,
        face: face ?? this.face,
      );

  TextPainter painter(double width) => TextPainter(
        text: TextSpan(
          text: text.isEmpty ? ' ' : text,
          style: TextStyle(
            fontFamily: face.family,
            fontSize: size * 203 / 72,
            height: 1.38,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: const Color(0xFF000000),
          ),
        ),
        textAlign: align,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: width, maxWidth: width);

  /// Verdeelt lange tekst over vellen van [height] punten hoog.
  List<TextSpec> paginate(double width, double height) {
    final p = painter(width);
    final pages = <TextSpec>[];
    var top = 0.0, start = 0, y = 0.0;
    for (final l in p.computeLineMetrics()) {
      if (y + l.height - top > height && y > top) {
        final cut = p.getPositionForOffset(Offset(0, y + l.height / 2)).offset;
        final from = p.getLineBoundary(TextPosition(offset: cut)).start;
        pages.add(copyWith(text: text.substring(start, from).trimRight()));
        start = from;
        top = y;
      }
      y += l.height;
    }
    pages.add(copyWith(text: text.substring(start)));
    p.dispose();
    return pages;
  }
}

class TextSource extends Source {
  TextSource(this.spec);
  final TextSpec spec;

  @override
  bool get isText => true;
  @override
  String get label {
    final s = spec.text.trim().split('\n').first;
    return s.isEmpty ? 'Tekst' : s;
  }

  @override
  Future<ui.Image> image(int width) async {
    final p = spec.painter(width.toDouble());
    final rec = ui.PictureRecorder();
    p.paint(Canvas(rec), Offset.zero);
    final h = p.height.ceil().clamp(1, 12000);
    p.dispose();
    return rec.endRecording().toImage(width, h);
  }
}

class QrSource extends Source {
  QrSource(this.data, this.caption);
  final String data, caption;

  static String wifi(String name, String password) {
    String esc(String s) => s.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');
    return password.isEmpty ? 'WIFI:T:nopass;S:${esc(name)};;' : 'WIFI:T:WPA;S:${esc(name)};P:${esc(password)};;';
  }

  @override
  String get label => caption.isEmpty ? 'QR-code' : caption;

  @override
  Future<ui.Image> image(int width) async {
    final payload = QrPayload.fromString(data);
    final qr = QrImage(QrCode(payload: payload, errorCorrectLevel: QrErrorCorrectLevel.medium));
    final n = qr.moduleCount;
    final cell = 1200 ~/ (n + 8);
    final side = cell * (n + 8);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final ink = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (qr.isDark(y, x)) {
          c.drawRect(Rect.fromLTWH((x + 4.0) * cell, (y + 4.0) * cell, cell.toDouble(), cell.toDouble()), ink);
        }
      }
    }
    var h = side;
    if (caption.isNotEmpty) {
      final p = TextSpec(caption, size: 24, bold: true, align: TextAlign.center).painter(side.toDouble());
      p.paint(c, Offset(0, side.toDouble()));
      h += p.height.ceil() + cell;
      p.dispose();
    }
    return rec.endRecording().toImage(side, h);
  }
}

/// Proefstrook: liniaal van 100 mm, grijsverloop en kleine letters.
class TestSource extends Source {
  TestSource(this.title);
  final String title;
  @override
  String get label => title;

  @override
  Future<ui.Image> image(int width) async {
    const h = 520;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final ink = Paint()..color = const Color(0xFF000000);
    TextSpec(title, size: 16, bold: true).painter(width.toDouble()).paint(c, const Offset(0, 0));
    const TextSpec('Kleine letters 7 pt: de lijn hieronder hoort precies 100 mm te zijn.', size: 7)
        .painter(width.toDouble())
        .paint(c, const Offset(0, 84));
    const y = 190.0;
    c.drawRect(const Rect.fromLTWH(0, y, 802, 2), ink);
    for (var mm = 0; mm <= 100; mm++) {
      final len = mm % 10 == 0 ? 40.0 : mm % 5 == 0 ? 28.0 : 16.0;
      c.drawRect(Rect.fromLTWH(mm * 8.0, y - len, 2, len), ink);
    }
    final r = Rect.fromLTWH(0, 240, width.toDouble(), 120);
    c.drawRect(r, Paint()..shader = ui.Gradient.linear(r.topLeft, r.topRight, const [Color(0xFF000000), Color(0xFF808080), Color(0xFFFFFFFF)], const [0, .5, 1]));
    for (var i = 0; i < 8; i++) {
      final v = (i * 255 / 7).round();
      c.drawRect(Rect.fromLTWH(i * width / 8, 380, width / 8, 110), Paint()..color = Color.fromARGB(255, v, v, v));
    }
    return rec.endRecording().toImage(width, h);
  }
}

Future<List<Source>> openFile(String path) async {
  final name = path.split('/').last;
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  final data = await File(path).readAsBytes();
  final isPdf = data.length > 4 && String.fromCharCodes(data.take(5)) == '%PDF-';
  if (isPdf) {
    await pdfrxFlutterInitialize();
    final doc = await PdfDocument.openData(data, sourceName: '$path-${DateTime.now().microsecondsSinceEpoch}');
    return [for (var i = 0; i < doc.pages.length; i++) PdfSource(doc, i)];
  }
  if (const ['txt', 'md', 'log', 'csv'].contains(ext)) {
    return [TextSource(TextSpec(utf8.decode(data, allowMalformed: true)))];
  }
  return [await ImageSource.decode(name, data)];
}
