import 'device_channel.dart';
import 'voice_commands.dart' show VoiceCommands;
import 'wake_on_lan.dart';

/// What became of [ComputerPower.setPower].
enum PcSwitch {
  /// Asked to switch off: it shows a notice it can be stopped from, then
  /// does. Or woken, and since heard from.
  done,

  /// Whether it shuts down or sleeps has not been chosen for it yet.
  notChosen,

  /// It is to sleep, and its receiver is too old to: it would shut down.
  cannotSleep,

  /// It already was as asked: asking, so on — or not asking, so off.
  already,

  /// Sent the Wake-on-LAN packet, and not heard from in time after.
  notWoken,

  /// Off, and it has never said what it wakes on: its receiver predates
  /// that, or has only ever asked from outside the house.
  cannotWake,

  /// No computer collects links from the panel.
  none,
}

/// Switches a computer on and off from the panel — "turn the PC off".
///
/// The computer's own `homecanvas-links` helper does the switching off: it
/// holds a request open on the panel's port all the time it is on, so a
/// command left in the outbox for it is collected at once, sealed to its key
/// like a link. It shows a notice with a way to stop it, then shuts down or
/// sleeps, as chosen for that computer (its `off` setting). Switching on is
/// Wake-on-LAN, to the hardware address it has told the panel (or one set
/// for it, `wake`), at the address it last asked from — see [WakeOnLan] for
/// how that crosses to another network.
///
/// Whether it is on is whether its receiver is asking: [DeviceChannel.isHere].
class ComputerPower {
  ComputerPower(
    this.outbox, {
    Future<bool> Function(String mac, String host)? wake,
    this.wakeWait = const Duration(minutes: 3),
  }) : _wake = wake ?? WakeOnLan.send;

  /// The computers' receivers, collecting from the panel: in the app, its
  /// [LinkOutbox].
  final DeviceChannel outbox;
  final Future<bool> Function(String mac, String host) _wake;

  /// How long a woken computer has to start and ask: a boot, a sign-in
  /// and the receiver starting with the session.
  final Duration wakeWait;

  /// The computers that collect links from the panel.
  List<OutboxDevice> get computers => [
    for (final d in outbox.devices)
      if (d.kind == 'computer') d,
  ];

  /// What they are called, for the voice to hear: "study".
  List<String> get names => [for (final c in computers) c.label];

  bool get any => computers.isNotEmpty;

  /// The computer [named] — by what the panel calls it, or by its own name —
  /// or with no name the one most recently heard from:
  /// [DeviceChannel.devices] has them that way round.
  ///
  /// A name is matched as the voice hears it, "vince-laptop" as "vince
  /// laptop", and one that matches nothing is none: it once fell back to
  /// the computer heard from last, so the wrong one was switched off.
  OutboxDevice? find([String? named]) {
    final all = computers;
    if (named == null) return all.firstOrNull;
    String key(String name) => VoiceCommands.words(name).join(' ');
    final want = key(named);
    return all.where((c) => key(c.label) == want).firstOrNull ??
        all.where((c) => key(c.name) == want).firstOrNull;
  }

  /// Switches [named] — or the computer, with one — on or off.
  Future<PcSwitch> setPower(bool on, {String? named}) async {
    final pc = find(named);
    return pc == null ? PcSwitch.none : switchComputer(pc, on);
  }

  /// Switches [pc] on or off — the one a tile or a list has in hand.
  ///
  /// Switching on waits, up to [wakeWait], to hear from it, and says
  /// [PcSwitch.notWoken] when it does not: the packet is sent across the
  /// router, which may not pass it on, and the only way to know is to see
  /// whether the computer comes.
  Future<PcSwitch> switchComputer(OutboxDevice pc, bool on) async {
    final here = outbox.isHere(pc);
    if (here == on) return PcSwitch.already;
    if (!on) {
      final how = pc.settings['off'];
      if (how == null) return PcSwitch.notChosen;
      if (how == 'sleep' && !pc.canSleep) return PcSwitch.cannotSleep;
      await outbox.command(pc, {'do': 'power', 'state': 'off', 'how': how});
      return PcSwitch.done;
    }
    final mac = pc.settings['wake'] ?? pc.wakeMac, at = pc.address;
    if (mac == null || at == null) return PcSwitch.cannotWake;
    final since = outbox.now;
    await _wake(mac, at);
    final came = await outbox.heardFrom(pc, since: since, within: wakeWait);
    return came ? PcSwitch.done : PcSwitch.notWoken;
  }
}
