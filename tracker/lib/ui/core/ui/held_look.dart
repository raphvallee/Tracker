import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTheme;
import 'package:flutter/scheduler.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/settings_scope.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

/// Keeps a change of the theme or of a [DisplaySetting] from a page nobody
/// sees. The theme crossfades over a dozen frames, and each one builds
/// everything under it again: a hidden tab, or a page under the one shown,
/// keeps the look it has until the change is over, then takes the new one in
/// a frame of its own. Shown before that, it takes it at once.
class HeldLook extends StatefulWidget {
  const HeldLook({super.key, required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  State<HeldLook> createState() => _HeldLookState();
}

/// What themes set for the widgets under them.
typedef _Look = ({
  FThemeData forui,
  ThemeData material,
  IconThemeData icons,
  DefaultTextStyle text,
});

class _HeldLookState extends State<HeldLook> {
  /// Longer than the theme's crossfade: each of its frames starts it over.
  static const _after = Duration(milliseconds: 300);

  /// The pages that are behind, which catch up one frame each.
  static final Set<_HeldLookState> _behind = {};
  static Timer? _catchUp;

  _Look? _look;
  SettingsState? _settings;

  /// What was built with [_look]: given again as it is, nothing under it
  /// builds again.
  Widget? _built;

  /// The page in [_look]. A [Theme] reads the Cupertino theme and the
  /// selection style above it and hands a new Cupertino theme down each time
  /// they change, which builds every navigator and scroll view under it: it
  /// gets the ones of its own look, right above it.
  Widget _inLook(BuildContext context, _Look look) {
    final selection = DefaultSelectionStyle.of(context);
    return CupertinoTheme(
      data: CupertinoTheme.of(context),
      child: DefaultSelectionStyle(
        selectionColor: selection.selectionColor,
        cursorColor: selection.cursorColor,
        mouseCursor: selection.mouseCursor,
        child: Theme(
          data: look.material,
          child: FBasicTheme(
            data: look.forui,
            child: IconTheme(
              data: look.icons,
              child: look.text.wrap(context, widget.child),
            ),
          ),
        ),
      ),
    );
  }

  static void _nextIn(Duration time) {
    _catchUp?.cancel();
    _catchUp = _behind.isEmpty ? null : Timer(time, _next);
  }

  static void _next() {
    // Keep these frames out of animations: nobody sees the page anyway.
    if (SchedulerBinding.instance.transientCallbackCount > 0) {
      _nextIn(_after);
      return;
    }
    final state = _behind.first;
    _behind.remove(state);
    state.setState(() => state._look = null);
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => _nextIn(Duration.zero),
    );
  }

  @override
  void didUpdateWidget(HeldLook old) {
    super.didUpdateWidget(old);
    if (!identical(old.child, widget.child)) _built = null;
  }

  void _caughtUp() {
    _behind.remove(this);
    if (_behind.isEmpty) _catchUp?.cancel();
  }

  @override
  void dispose() {
    _caughtUp();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _Look now = (
      forui: context.theme,
      material: Theme.of(context),
      icons: IconTheme.of(context),
      text: DefaultTextStyle.of(context),
    );
    final settings = SettingsScope.shownOf(context);
    final kept = _look;
    if (!widget.hidden || kept == null) {
      if (kept != now) _built = null;
      _look = now;
      _settings = settings;
      _caughtUp();
    } else if (kept.forui != now.forui ||
        !SettingsScope.same(_settings, settings)) {
      _behind.add(this);
      _nextIn(_after);
    }
    final built = _built ??= _inLook(context, _look!);
    final shown = _settings;
    return shown == null ? built : SettingsScope.held(shown, child: built);
  }
}
