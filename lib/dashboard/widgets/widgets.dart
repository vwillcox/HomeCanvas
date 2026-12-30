import '../../addons/addon_abilities.dart';
import '../widget_registry.dart';
import 'custom/custom_registry.dart';
import 'smart_slot_tile.dart';

/// Every widget type this build of the dashboard has.
///
/// Only the smart slot is the app's own, since what it holds is the others.
/// Every other widget is an add-on, kept in a repository
/// of its own — vwillcox/HomeCanvas-Widgets — installed from the editor's
/// Add-ons page and built in by `scripts/widget-build.sh`, which writes the
/// registry that [registerCustomCodeWidgets] reads. What this folder holds
/// is what widgets are made from. See `lib/dashboard/widgets/README.md`.
void registerBuiltInWidgets() {
  WidgetRegistry.register(smartSlotWidgetType);
  registerCustomCodeWidgets();
}

/// The add-ons in Dart built into this copy of the app, by name.
Set<String> get compiledAddons => {...addonWidgets.keys};

/// The installed add-ons that do more than bring widgets, by name: each
/// the `start` the app calls as it comes up. See `AddonHost`.
Map<String, AddonStart> get installedAddonStarts => addonStarts;
