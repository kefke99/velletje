import 'dart:typed_data';

const serviceUuid = '0000ff00-0000-1000-8000-00805f9b34fb';
const writeUuid = '0000ff02-0000-1000-8000-00805f9b34fb';
const replyUuid = '0000ff01-0000-1000-8000-00805f9b34fb';
const flowUuid = '0000ff03-0000-1000-8000-00805f9b34fb';

sealed class LinkEvent {}

/// Bluetooth staat aan of uit.
class RadioEvent extends LinkEvent {
  RadioEvent(this.on, {this.denied = false});
  final bool on, denied;
}

class FoundEvent extends LinkEvent {
  FoundEvent(this.id, this.name);
  final String id, name;
}

class LostEvent extends LinkEvent {}

class ReplyEvent extends LinkEvent {
  ReplyEvent(this.bytes);
  final List<int> bytes;
}

class FlowEvent extends LinkEvent {
  FlowEvent(this.bytes);
  final List<int> bytes;
}

/// Bluetoothlaag. Eén uitvoering per systeem.
abstract class Link {
  Stream<LinkEvent> get events;
  Future<void> start();
  Future<void> scan(bool on);

  /// Verbindt en abonneert zich. Geeft de grootste toegestane schrijfactie terug.
  Future<int> connect(String id);
  Future<void> disconnect();
  Future<void> write(Uint8List bytes);
  Future<void> dispose();
}

bool isOurs(String name) => name.toUpperCase().startsWith('FICHERO');

/// `FICHERO_6181_BLE` wordt `6181`.
String modelOf(String name) => name
    .toUpperCase()
    .replaceAll('_BLE', '')
    .replaceFirst('FICHERO', '')
    .replaceAll(RegExp(r'^[_\- ]+|[_\- ]+$'), '');
