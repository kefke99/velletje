import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velletje/imaging/compose.dart';
import 'package:velletje/imaging/raster.dart';
import 'package:velletje/imaging/sources.dart';
import 'package:velletje/model.dart';

/// Vier vlakken met elk een eigen grijswaarde.
class Quad extends Source {
  @override
  String get label => 'q';
  @override
  Future<ui.Image> image(int width) {
    final r = ui.PictureRecorder();
    final c = Canvas(r);
    for (final (x, y, v) in [(0, 0, 0), (1, 0, 80), (0, 1, 160), (1, 1, 230)]) {
      c.drawRect(Rect.fromLTWH(x * 200.0, y * 300.0, 200, 300), Paint()..color = Color.fromARGB(255, v, v, v));
    }
    return r.endRecording().toImage(400, 600);
  }
}

void main() {
  testWidgets('poster: linker- en rechterstrook tonen het juiste deel, ook gedraaid', (t) async {
    SharedPreferences.setMockInitialValues({'demo': true, 'margin': 0.0});
    await t.runAsync(() async {
      final m = AppModel(await SharedPreferences.getInstance());
      // Per stand: grijswaarde linksboven en rechtsboven na draaien.
      for (final (turns, left, right) in [(0, 0, 80), (1, 160, 0), (2, 230, 160), (3, 80, 230)]) {
        m.clear();
        m.addSource(Quad(), look: Look(turns: turns, dither: Dither.smooth));
        await m.poster(2);
        Future<double> dark(int i) async {
          final r = await renderPage(m.pages[i].source, m.pages[i].look, m.paper);
          final px = r.preview.buffer.asUint32List();
          var n = 0;
          for (var y = 20; y < 120; y++) {
            for (var x = 700; x < 900; x++) {
              if (px[y * r.previewW + x] != 0xFFFFFFFF) n++;
            }
          }
          return 255 * (1 - n / 20000);
        }

        expect(await dark(0), closeTo(left, 14), reason: 'stand $turns links');
        expect(await dark(1), closeTo(right, 14), reason: 'stand $turns rechts');
      }
      m.dispose();
    });
  });
}
