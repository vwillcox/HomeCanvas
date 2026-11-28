import 'package:flutter/foundation.dart';

import '../services/computer_power.dart';
import '../services/device_channel.dart';
import 'addon_host.dart';

/// PC control: "turn the PC off", and on — the computers whose receivers
/// collect from the panel, switched off through it and on by Wake-on-LAN.
///
/// Part of the app for now, but started as an add-on is, through
/// [AddonHost] alone, ready to move to the catalogue as one (2.1).
void start(AddonHost host) {
  final channel = host.find<DeviceChannel>();
  if (channel == null) return;
  channel.use(host.id);
  final power = ComputerPower(channel);
  host.provide<ComputerPower>(power);
  host.addSwitchable(PcSwitchable(power));
}

/// The computers, for the voice: "the PC", "the computer", or one by its
/// name.
class PcSwitchable implements Switchable {
  PcSwitchable(this.power);

  final ComputerPower power;

  /// What means a computer, said with "on" or "off".
  static const pcWords = {'pc', 'computer', 'desktop'};

  @override
  String get id => 'pc';

  @override
  String get label => 'PC';

  @override
  Set<String> get words => pcWords;

  @override
  List<String> get names => power.names;

  @override
  bool get ready => power.any;

  /// Unlike the TV, whether it was already so is said too: the computer is
  /// seldom in the room.
  @override
  Future<String?> setPower(bool on, {String? named}) async {
    final result = await power.setPower(on, named: named);
    debugPrint('Home: PC ${on ? 'on' : 'off'}: ${result.name}');
    return said(result, on: on);
  }

  /// What to say about [result]: null when it went as asked.
  static String? said(PcSwitch result, {required bool on}) => switch (result) {
    PcSwitch.done || PcSwitch.none => null,
    PcSwitch.already => 'The PC is already ${on ? 'on' : 'off'}.',
    PcSwitch.notWoken => "The PC didn't wake up.",
    PcSwitch.cannotWake => "The PC hasn't told the panel how to wake it yet.",
    PcSwitch.notChosen =>
      'Choose in Settings whether the PC shuts down or sleeps.',
    PcSwitch.cannotSleep => "The PC's helper is too old to put it to sleep.",
  };
}
