import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:velletje/printer/engine.dart';
import 'package:velletje/printer/link_linux.dart';
import 'package:velletje/printer/protocol.dart';

/// Draait tegen tool/fake_bluez.py.
void main() => test('Linux: vinden, verbinden en printen via BlueZ', () async {
      final e = PrinterEngine(LinuxLink());
      await e.start();
      Future<void> until(bool Function() ok) async {
        for (var i = 0; i < 3000 && !ok(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        if (!ok()) printOnFailure(e.log.join('\n'));
        expect(ok(), true);
      }

      await until(() => e.ready && e.battery == 77);
      expect(e.firmware, '1.0.7');
      expect(e.current!.name, 'FICHERO_6181_BLE');
      final w = Stopwatch()..start();
      e.print(2, (i) async => PrintPage(Uint8List(2376 * rowBytes)..fillRange(0, 2376 * rowBytes, 0x55)), const JobOptions());
      await until(() => e.job!.phase == JobPhase.waiting);
      print('A4 in ${w.elapsedMilliseconds} ms');
      e.next();
      await until(() => e.job!.phase == JobPhase.done);
      await e.disconnect();
      expect(e.state, LinkState.paused);
      e.dispose();
    }, timeout: const Timeout(Duration(minutes: 2)));
