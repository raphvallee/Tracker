import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Parts of what is built often, as last built: each is only built again once
/// something it was built from changed.
///
/// What a part is built from is everything it shows and every value its
/// callbacks hold. A callback that reads the state when it is called needs
/// nothing listed.
class KeptParts {
  final Map<Object, (List<Object?>, Widget)> _parts = {};

  Widget part(Object name, List<Object?> from, Widget Function() build) {
    final kept = _parts[name];
    if (kept != null && listEquals(kept.$1, from)) return kept.$2;
    final built = build();
    _parts[name] = (from, built);
    return built;
  }

  /// Has [name] built again whatever it was built from, for a part whose own
  /// state changed under it and is put right as it builds.
  void drop(Object name) => _parts.remove(name);

  void clear() => _parts.clear();

  /// Takes the parts [names] says over from [other], as last built.
  void takeFrom(KeptParts other, bool Function(Object name) names) {
    for (final MapEntry(:key, :value) in other._parts.entries) {
      if (names(key)) _parts[key] = value;
    }
  }
}
