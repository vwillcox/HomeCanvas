import 'package:flutter/foundation.dart';

import 'link_outbox.dart';

export 'link_outbox.dart' show OutboxDevice;

/// The panel's way to what is paired with it — the phones and computers
/// that ask it, each sealed to its own key — as an add-on sees it: who is
/// there, and something sent to one of them. The panel offers it to the
/// add-ons as a `DeviceChannel` (see `AddonHost.find`).
///
/// It is the [LinkOutbox] of the panel's `PanelLink`.
abstract interface class DeviceChannel implements Listenable {
  /// Says that [who] talks to devices: an add-on calls it as it starts, and
  /// the panel opens the port they are paired through. Nothing using it,
  /// the panel listens to nobody.
  void use(String who);

  /// Those paired and seen lately, the most recently heard from first.
  List<OutboxDevice> get devices;

  /// Keeps [value] as [device]'s [key] setting — `name`, `off`, `wake` —
  /// with the panel's record of it; null or empty takes it away.
  Future<void> configure(OutboxDevice device, String key, String? value);

  /// The channel's clock: for [heardFrom]'s `since`.
  DateTime get now;

  /// Whether [device] is asking now: on, and its receiver running.
  bool isHere(OutboxDevice device);

  /// A web page for [device] to open.
  Future<void> send(
    OutboxDevice device, {
    required String url,
    String? title,
    String? from,
  });

  /// [command] sealed to [device], for it to carry out as it collects it:
  /// `{"do": "power", "state": "off"}`.
  Future<void> command(OutboxDevice device, Map<String, Object?> command);

  /// Waits, up to [within], for [device] to ask after [since]; whether it
  /// did.
  Future<bool> heardFrom(
    OutboxDevice device, {
    required DateTime since,
    required Duration within,
  });
}
