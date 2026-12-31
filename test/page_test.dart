import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velletje/imaging/compose.dart';
import 'package:velletje/imaging/raster.dart';
import 'package:velletje/imaging/sources.dart';
import 'package:velletje/printer/protocol.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final f in ['Inter', 'Lora', 'JetBrainsMono']) {
      final l = FontLoader(f)..addFont(File('assets/fonts/$f.ttf').readAsBytes().then((b) => b.buffer.asByteData()));
      await l.load();
    }
  });

  testWidgets('A4, lagere resolutie en smalle rol hebben de juiste maat', (t) async {
    await t.runAsync(() async {
      final s = TestSource('Proef');
      final a4 = await renderPage(s, const Look(), const PaperSetup());
      expect(a4.rows, 2376);
      expect(a4.bits.length, 2376 * rowBytes);
      final low = await renderPage(s, const Look(dpi: 72), const PaperSetup());
      expect(low.rows, 2376);
      final small = await renderPage(s, const Look(invert: true, dither: Dither.sharp, fit: Fit.cover), const PaperSetup(width: 57, length: PaperLength.a6, margin: 0));
      // Smalle rol in het midden van de kop: links en rechts niets.
      for (var y = 0; y < small.rows; y++) {
        expect(small.bits[y * rowBytes], 0);
        expect(small.bits[y * rowBytes + rowBytes - 1], 0);
      }
    });
  });

  testWidgets('liniaal is echt 100 mm bij ware grootte', (t) async {
    await t.runAsync(() async {
      final r = await renderPage(TestSource('x'), const Look(fit: Fit.width, dither: Dither.sharp), const PaperSetup(length: PaperLength.auto));
      final px = r.preview.buffer.asUint32List();
      final y = 32 + 190;
      var n = 0;
      for (var x = 0; x < r.previewW; x++) {
        if (px[y * r.previewW + x] != 0xFFFFFFFF) n++;
      }
      expect(n, 802);
    });
  });

  testWidgets('lange tekst wordt over vellen verdeeld zonder verlies', (t) async {
    await t.runAsync(() async {
      final text = List.generate(300, (i) => 'Regel $i met wat woorden').join('\n');
      const p = PaperSetup();
      final h = p.rows! - 2.0 * p.marginDots;
      final parts = TextSpec(text).paginate(p.contentW.toDouble(), h);
      expect(parts.length, greaterThan(3));
      expect(parts.map((e) => e.text).join('\n'), text);
      for (final s in parts) {
        final ui.Image i = await TextSource(s).image(p.contentW);
        expect(i.height, lessThanOrEqualTo(h.ceil()));
      }
    });
  });

  test('wifi-code ontsnapt bijzondere tekens', () {
    expect(QrSource.wifi('a;b', 'p:w'), r'WIFI:T:WPA;S:a\;b;P:p\:w;;');
  });

  test('plaatsing: passend en vullend', () {
    const p = PaperSetup(margin: 0);
    final a = place(const Size(100, 100), const Look(), p), b = place(const Size(100, 100), const Look(fit: Fit.cover), p);
    expect(a.drawn.width, 1648);
    expect(b.drawn.height, 2376);
  });
}
