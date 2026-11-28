import 'addon_abilities.dart';
import 'pc_control.dart' as pc_control;

/// Parts of the app started as add-ons are, through `AddonHost` alone, on
/// their way to the catalogue. One installed under the same name takes its
/// place: see [AddonAbilities.start].
final Map<String, AddonStart> builtInAddons = {'pc_control': pc_control.start};
