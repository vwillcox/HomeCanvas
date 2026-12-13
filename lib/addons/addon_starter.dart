import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'addon_abilities.dart';

/// Starts the add-ons as the app comes up, under its providers, so that one
/// starting — or running later — can find any of the app's services.
class AddonStarter extends StatefulWidget {
  const AddonStarter({
    super.key,
    required this.abilities,
    this.builtIn = const {},
    this.installed = const {},
    required this.child,
  });

  final AddonAbilities abilities;
  final Map<String, AddonStart> builtIn;
  final Map<String, AddonStart> installed;
  final Widget child;

  @override
  State<AddonStarter> createState() => _AddonStarterState();
}

class _AddonStarterState extends State<AddonStarter> {
  @override
  void initState() {
    super.initState();
    widget.abilities.lookup = <T extends Object>() {
      if (!mounted) return null;
      try {
        return context.read<T>();
      } on ProviderNotFoundException {
        return null;
      }
    };
    widget.abilities.start(
      builtIn: widget.builtIn,
      installed: widget.installed,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
