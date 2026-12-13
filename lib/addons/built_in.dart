import 'addon_abilities.dart';

/// Parts of the app started as add-ons are, through `AddonHost` alone, on
/// their way to the catalogue. One installed under the same name takes its
/// place: see [AddonAbilities.start].
///
/// None just now: PC control went that way in 2.1.
final Map<String, AddonStart> builtInAddons = {};
