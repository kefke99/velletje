import 'dart:async';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import 'link.dart';

class AndroidLink implements Link {
  final _events = StreamController<LinkEvent>.broadcast(sync: true);
  final _subs = <StreamSubscription>[];
  final _live = <StreamSubscription>[];
  String? _current;

  @override
  Stream<LinkEvent> get events => _events.stream;

  @override
  Future<void> start() async {
    try {
      await UniversalBle.requestPermissions();
    } catch (_) {
      _events.add(RadioEvent(false, denied: true));
      return;
    }
    void radio(AvailabilityState s) => switch (s) {
          AvailabilityState.poweredOn => _events.add(RadioEvent(true)),
          AvailabilityState.unauthorized => _events.add(RadioEvent(false, denied: true)),
          AvailabilityState.resetting || AvailabilityState.unknown => null,
          _ => _events.add(RadioEvent(false)),
        };
    _subs.add(UniversalBle.availabilityStream.listen(radio));
    _subs.add(UniversalBle.scanStream.listen((d) {
      final name = d.name;
      if (name != null && isOurs(name)) _events.add(FoundEvent(d.deviceId, name));
    }));
    radio(await UniversalBle.getBluetoothAvailabilityState());
  }

  @override
  Future<void> scan(bool on) async {
    try {
      on ? await UniversalBle.startScan() : await UniversalBle.stopScan();
    } catch (_) {}
  }

  @override
  Future<int> connect(String id) async {
    _current = id;
    await UniversalBle.connect(id, timeout: const Duration(seconds: 15));
    _live.add(UniversalBle.connectionStream(id).listen((up) {
      if (!up && _current == id) _lost();
    }));
    var mtu = 188;
    try {
      mtu = await UniversalBle.requestMtu(id, 247);
    } catch (_) {}
    final services = await UniversalBle.discoverServices(id);
    if (!services.any((s) => BleUuidParser.compareStrings(s.uuid, serviceUuid))) {
      await disconnect();
      throw StateError('Dit is geen ondersteunde Fichero A4-printer');
    }
    _live.add(UniversalBle.characteristicValueStream(id, replyUuid).listen((b) => _events.add(ReplyEvent(b))));
    _live.add(UniversalBle.characteristicValueStream(id, flowUuid).listen((b) => _events.add(FlowEvent(b))));
    await UniversalBle.subscribeNotifications(id, serviceUuid, replyUuid);
    await UniversalBle.subscribeNotifications(id, serviceUuid, flowUuid);
    try {
      await UniversalBle.requestConnectionPriority(id, BleConnectionPriority.highPerformance);
    } catch (_) {}
    return (mtu - 3).clamp(20, 512);
  }

  void _lost() {
    _current = null;
    for (final s in _live) {
      s.cancel();
    }
    _live.clear();
    _events.add(LostEvent());
  }

  @override
  Future<void> write(Uint8List bytes) {
    final id = _current;
    if (id == null) throw StateError('Niet verbonden');
    return UniversalBle.write(id, serviceUuid, writeUuid, bytes, withoutResponse: true);
  }

  @override
  Future<void> disconnect() async {
    final id = _current;
    if (id == null) return;
    _lost();
    try {
      await UniversalBle.disconnect(id);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    for (final s in _subs) {
      await s.cancel();
    }
  }
}
