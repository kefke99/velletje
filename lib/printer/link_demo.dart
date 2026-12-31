import 'dart:async';
import 'dart:typed_data';

import 'link.dart';
import 'protocol.dart';

/// Nagebootste printer: om de app te proberen zonder papier, en voor de tests.
class DemoLink implements Link {
  DemoLink({this.packetTime = const Duration(microseconds: 1500)});

  Duration packetTime;
  final _events = StreamController<LinkEvent>.broadcast(sync: true);

  /// Alles wat op papier kwam, in rijen van [rowBytes].
  final printed = <Uint8List>[];
  final densities = <int>[];
  int status = 0;
  bool _up = false;
  int _outstanding = 0;

  final _buffer = BytesBuilder();
  Uint8List? _raster;
  int _filled = 0;

  @override
  Stream<LinkEvent> get events => _events.stream;

  @override
  Future<void> start() async => _events.add(RadioEvent(true));

  @override
  Future<void> scan(bool on) async {
    if (on) Timer(const Duration(milliseconds: 50), () => _events.add(FoundEvent('demo', 'FICHERO_DEMO')));
  }

  @override
  Future<int> connect(String id) async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    _up = true;
    _outstanding = 0;
    _events.add(FlowEvent([2, 185, 0, 1, 7]));
    return 200;
  }

  void _say(List<int> b) => scheduleMicrotask(() => _events.add(ReplyEvent(b)));

  @override
  Future<void> write(Uint8List bytes) async {
    if (!_up) throw StateError('Niet verbonden');
    if (++_outstanding > 7) throw StateError('Te veel pakketten: vrijgave genegeerd');
    if (packetTime > Duration.zero) await Future<void>.delayed(packetTime);
    if (!_up) return;
    var rest = bytes;
    if (_raster case final r?) {
      final n = rest.length.clamp(0, r.length - _filled);
      r.setRange(_filled, _filled + n, rest);
      _filled += n;
      rest = Uint8List.sublistView(rest, n);
      if (_filled == r.length) {
        printed.add(r);
        _raster = null;
      }
    }
    if (rest.isNotEmpty) _parse(rest);
    scheduleMicrotask(() {
      if (!_up) return;
      _outstanding--;
      _events.add(FlowEvent([1, 1]));
    });
  }

  void _parse(Uint8List b) {
    if (b[0] == 0x1D && b.length >= 8 && b[1] == 0x76) {
      final rows = b[6] | b[7] << 8;
      _raster = Uint8List(rows * (b[4] | b[5] << 8));
      final data = Uint8List.sublistView(b, 8);
      _raster!.setAll(0, data);
      _filled = data.length;
      return;
    }
    _buffer.clear();
    if (b[0] != 0x10) return;
    switch (b.sublist(2)) {
      case [0x20, 0xF1]:
        _say('6181-demo'.codeUnits);
      case [0x50, 0xF1]:
        _say([0, 86]);
      case [0x40]:
        _say([status]);
      case [0x13]:
        _say([0, 20]);
      case [0x10, 0x00, final n]:
        densities.add(n);
        _say('OK'.codeUnits);
      case [0xFE, 0x45]:
        _say(status & 0x04 != 0 ? [0xFF, 0x04] : [0xAA]);
      case [0x10, 0x03, _] || [0x12, _, _]:
        _say('OK'.codeUnits);
    }
  }

  void cutLink() {
    _up = false;
    _raster = null;
    _events.add(LostEvent());
  }

  @override
  Future<void> disconnect() async {
    if (_up) cutLink();
  }

  @override
  Future<void> dispose() async => _up = false;
}
