import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:velletje/imaging/raster.dart';
import 'package:velletje/printer/engine.dart';
import 'package:velletje/printer/link_demo.dart';
import 'package:velletje/printer/protocol.dart';

String Function()? log;
Future<void> until(bool Function() ok) async {
  for (var i = 0; i < 1000 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), true, reason: 'duurde te lang\n${log?.call()}');
}

/// Pagina met [blank] lege regels bovenaan en daarna gevuld met [v].
PrintPage page(int rows, int v, {int blank = 0}) =>
    PrintPage(Uint8List(rows * rowBytes)..fillRange(blank * rowBytes, rows * rowBytes, v));

void main() {
  late DemoLink link;
  late PrinterEngine e;
  setUp(() async {
    link = DemoLink(packetTime: Duration.zero);
    e = PrinterEngine(link);
    log = () => '${e.state} ${e.job?.phase} ${e.job?.progress}\n${e.log.join('\n')}';
    await e.start();
    await until(() => e.ready && e.battery != null);
  });
  tearDown(() => e.dispose());

  test('pauzeert na elke pagina en gaat pas verder na start', () async {
    e.print(3, (i) async => page(300, i + 1), const JobOptions(useLead: false));
    for (var n = 1; n < 3; n++) {
      await until(() => e.job!.phase == JobPhase.waiting && e.job!.page == n - 1);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(link.printed.length, n);
      e.next();
      await until(() => link.printed.length > n);
    }
    await until(() => e.job!.phase == JobPhase.done);
    expect(link.printed.map((p) => p[0]), [1, 2, 3]);
    // Elk vel schuift door tot de scheurrand.
    expect(link.printed.every((p) => p.length == (300 + tearRows) * rowBytes), true);
  });

  test('A4 blijft A4: uitstekende strook telt als bovenmarge', () async {
    e.print(1, (i) async => page(2376, 9, blank: 200), const JobOptions());
    await until(() => e.job!.phase == JobPhase.done);
    expect(link.printed.single.length ~/ rowBytes, 2376);
    expect(leadingBlankRows(link.printed.single), 40);
  });

  test('zonder pauze loopt alles door en komt alleen aan het eind extra papier', () async {
    e.print(2, (i) async => page(100, 7), const JobOptions(pause: false));
    await until(() => e.job!.phase == JobPhase.done);
    expect(link.printed.map((p) => p.length ~/ rowBytes), [100, 100 + tearRows]);
  });

  test('pagina nog eens, en stoppen in de pauze', () async {
    e.print(3, (i) async => page(50, i + 1), const JobOptions());
    await until(() => e.job!.phase == JobPhase.waiting);
    e.again();
    await until(() => link.printed.length == 2 && e.job!.phase == JobPhase.waiting);
    expect(link.printed[1][0], 1);
    e.stop();
    await until(() => e.job!.phase == JobPhase.stopped);
    expect(link.printed.length, 2);
  });

  test('papier op: dezelfde pagina opnieuw na bijvullen', () async {
    link.status = 0x04;
    e.print(1, (i) async => page(50, 5), const JobOptions());
    await until(() => e.job!.phase == JobPhase.error);
    expect(e.job!.fault, Fault.paper);
    link.status = 0;
    e.next();
    await until(() => e.job!.phase == JobPhase.done);
    expect(link.printed.length, 1);
  });

  test('verbinding valt weg tijdens printen en komt vanzelf terug', () async {
    link.packetTime = const Duration(microseconds: 300);
    e.print(1, (i) async => page(4000, 5), const JobOptions());
    await until(() => e.job!.progress > .1);
    link.cutLink();
    await until(() => e.job!.phase == JobPhase.error);
    expect(e.job!.fault, Fault.lost);
    await until(() => e.ready);
    e.next();
    await until(() => e.job!.phase == JobPhase.done);
    expect(link.printed.length, 1);
  });

  test('automatisch doorgaan na aftellen', () async {
    e.print(2, (i) async => page(50, 5), const JobOptions(autoContinue: 1));
    await until(() => e.job!.phase == JobPhase.done);
    expect(link.printed.length, 2);
  });

  test('sterkte gaat mee', () async {
    e.print(1, (i) async => page(50, 5), const JobOptions(density: 4));
    await until(() => e.job!.phase == JobPhase.done);
    expect(link.densities, [4]);
  });

  test('vrijgave en pakketgrootte in één melding', () {
    final f = decodeFlow([2, 185, 0, 1, 7, 1, 2]);
    expect((f.credits, f.packet), (9, 185));
  });

  group('raster', () {
    RasterResult run(int v, Dither d, {int w = 160, int h = 160, bool trim = false}) => rasterize(RasterJob(
        rgba: Uint8List(w * h * 4)..fillRange(0, w * h * 4, v), w: w, h: h, outW: 1648, outH: 400, dither: d, trimBottom: trim));

    test('elke stijl: wit blijft wit', () {
      for (final d in Dither.values) {
        expect(run(255, d).black, 0, reason: d.label);
      }
    });
    test('elke stijl behalve kleurplaat: zwart wordt zwart', () {
      for (final d in Dither.values.where((d) => d != Dither.sketch)) {
        expect(run(0, d).black, greaterThan(.99), reason: d.label);
      }
    });
    test('grijstinten kloppen gemiddeld', () {
      for (final d in [Dither.smooth, Dither.dots, Dither.pattern]) {
        expect(run(128, d).black, closeTo(.5, .06), reason: d.label);
      }
    });
    test('leeg vel met wit weglaten wordt kort', () => expect(run(255, Dither.sharp, trim: true).rows, 80));
  });
}
