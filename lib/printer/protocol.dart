/// Protocol van de Fichero A4 6181 (AiYin-familie).
/// Gebaseerd op https://github.com/Dilaaw/fichero-desktop (MIT), daar op een echte printer getest.
library;

import 'dart:typed_data';

/// Printkop: 1648 punten breed, 8 punten per millimeter (203 dpi).
const int headDots = 1648;
const int rowBytes = headDots ~/ 8;
const double dotsPerMm = 8;

/// Afstand tussen printkop en scheurrand.
const int tearRows = 160;
const int maxRows = 65535;

abstract final class Cmd {
  static const model = [0x10, 0xFF, 0x20, 0xF1];
  static const battery = [0x10, 0xFF, 0x50, 0xF1];
  static const status = [0x10, 0xFF, 0x40];
  static const getAutoOff = [0x10, 0xFF, 0x13];
  static const wake = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  static const enable = [0x10, 0xFF, 0xFE, 0x01];
  static const stop = [0x10, 0xFF, 0xFE, 0x45];
  static const paperRoll = [0x10, 0xFF, 0x10, 0x03, 1];
  static List<int> density(int level) => [0x10, 0xFF, 0x10, 0x00, level.clamp(0, 4)];
  static List<int> autoOff(int min) => [0x10, 0xFF, 0x12, (min >> 8) & 0xFF, min & 0xFF];
}

enum Fault {
  cover('Klep open', 'Druk de klep goed dicht en probeer opnieuw.'),
  paper('Papier op', 'Leg een nieuwe rol in en sluit de klep.'),
  hot('Printkop te warm', 'Laat de printer een paar minuten afkoelen.'),
  battery('Batterij bijna leeg', 'Sluit de printer aan op de lader.'),
  lost('Verbinding verbroken', 'Staat de printer aan en in de buurt? De app verbindt vanzelf opnieuw.'),
  silent('Printer reageert niet', 'Zet de printer uit en weer aan.');

  const Fault(this.title, this.help);
  final String title, help;
}

class PrinterFault implements Exception {
  const PrinterFault(this.fault);
  final Fault fault;
  @override
  String toString() => fault.title;
}

({Fault? fault, bool charging, bool busy}) decodeStatus(int b) => (
      fault: b & 0x02 != 0
          ? Fault.cover
          : b & 0x04 != 0
              ? Fault.paper
              : b & 0x50 != 0
                  ? Fault.hot
                  : b & 0x08 != 0
                      ? Fault.battery
                      : null,
      charging: b & 0x20 != 0,
      busy: b & 0x01 != 0,
    );

/// Foutmelding die de printer uit zichzelf stuurt: `FF nn`.
Fault? faultFrame(List<int> b) {
  if (b.length != 2 || b[0] != 0xFF) return null;
  final f = b[1];
  if (f & 0x02 != 0) return Fault.cover;
  if (f & 0x04 != 0) return Fault.paper;
  if (f & 0x01 != 0) return Fault.hot;
  if (f & 0x08 != 0) return Fault.battery;
  return null;
}

bool isDone(List<int> r) => r.isNotEmpty && (r[0] == 0xAA || (r.length >= 2 && r[0] == 0x4F && r[1] == 0x4B));

/// Leest FF03: `01 n` geeft n pakketten vrij, `02 lo hi` zet de pakketgrootte.
({int credits, int? packet}) decodeFlow(List<int> b) {
  var credits = 0;
  int? packet;
  var i = 0;
  while (i < b.length) {
    if (b[i] == 1 && i + 1 < b.length) {
      credits += b[i + 1];
      i += 2;
    } else if (b[i] == 2 && i + 2 < b.length) {
      packet = b[i + 1] | b[i + 2] << 8;
      i += 3;
    } else {
      break;
    }
  }
  return (credits: credits, packet: packet);
}

/// Aantal lege regels bovenaan.
int leadingBlankRows(Uint8List bits) {
  for (var i = 0; i < bits.length; i++) {
    if (bits[i] != 0) return i ~/ rowBytes;
  }
  return bits.length ~/ rowBytes;
}

/// Kop `GS v 0`, de beeldregels en [tail] lege regels tot aan de scheurrand.
///
/// [lead]: zoveel mm papier steekt al uit de printer en is al witte bovenmarge.
/// Lege regels bovenaan vervallen tot dat aantal, zodat het blad niet langer wordt.
Uint8List rasterBlock(Uint8List bits, {int tail = 0, int lead = 0}) {
  final total = bits.length ~/ rowBytes;
  var skip = lead > 0 ? leadingBlankRows(bits).clamp(0, lead) : 0;
  if (skip >= total) skip = total;
  final rows = (total - skip).clamp(0, maxRows - tail);
  final all = (rows + tail).clamp(1, maxRows);
  final out = Uint8List(8 + all * rowBytes);
  out.setAll(0, [0x1D, 0x76, 0x30, 0, rowBytes & 0xFF, rowBytes >> 8, all & 0xFF, all >> 8]);
  out.setRange(8, 8 + rows * rowBytes, bits, skip * rowBytes);
  return out;
}
