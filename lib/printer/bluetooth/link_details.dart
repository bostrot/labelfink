import 'package:flutter/foundation.dart';

/// How bytes are cut up and spread out on the way to the printer.
@immutable
class BlePacing {
  const BlePacing(this.packetBytes, this.pause);

  /// Printed whole labels on a real P21.
  static const large = BlePacing(180, Duration(milliseconds: 60));

  /// The fallback for connections that carry no more. Two projects print with
  /// it, a third saw it ignored; not tried with this app yet.
  static const small = BlePacing(20, Duration(milliseconds: 12));

  /// At most; a small MTU or the printer can ask for less.
  final int packetBytes;

  /// Between two packets while the printer sends no credits.
  final Duration pause;

  @override
  bool operator ==(Object other) =>
      other is BlePacing &&
      other.packetBytes == packetBytes &&
      other.pause == pause;

  @override
  int get hashCode => Object.hash(packetBytes, pause);
}

/// Something the connection noticed, with the time since it was opened.
@immutable
class LinkNote {
  const LinkNote(this.at, this.text);

  final Duration at;

  /// English, for the test report. Never holds an address.
  final String text;
}

/// What a Bluetooth connection can tell about itself.
abstract interface class LinkDetails {
  int get mtu;

  /// One line per service, with its characteristics.
  List<String> get services;

  List<LinkNote> get notes;

  /// Applies from the next write on.
  abstract BlePacing pacing;
}
