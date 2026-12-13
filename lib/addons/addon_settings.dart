import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../widgets/glass.dart';
import 'addon_abilities.dart';
import 'addon_host.dart';

/// The sections add-ons bring to Settings' tab [tab] — numbered as
/// [SettingsTab] is — to go after that tab's own.
List<Widget> addonSections(BuildContext context, int tab) => [
  for (final section
      in context.read<AddonAbilities?>()?.settingsFor(
            SettingsTab.values[tab],
          ) ??
          const <AddonSettings>[])
    GlassSection(
      title: section.title(),
      children: [Builder(builder: section.build)],
    ),
];
