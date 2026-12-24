import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/routing/tab_navigation.dart';

/// For a page that follows data which changes while nobody sees the page: under
/// another page, or in a hidden tab. The frame of an edit is then the edited
/// page's alone, and this one catches up in a frame of its own once everything
/// stands still, or at once as it comes back into view.
mixin BuildsWhenSeen<T extends StatefulWidget> on State<T> {
  /// Longer than what an edit moves on the page in view.
  static const _after = Duration(milliseconds: 300);

  ValueListenable<bool>? _tab;
  ValueListenable<TickerModeData>? _tickers;
  Timer? _catchUp;
  bool _behind = false;

  bool get _seen => (_tab?.value ?? true) && (_tickers?.value.enabled ?? true);

  /// Follows whether the page is seen without building it when that changes.
  void _follow() {
    _unfollow();
    _tab = TabVisibilityScope.shownOf(context)?..addListener(_onSeen);
    // A page over this one covers it whole, and then stops its tickers.
    _tickers = TickerMode.getValuesNotifier(context)..addListener(_onSeen);
  }

  void _unfollow() {
    _tab?.removeListener(_onSeen);
    _tickers?.removeListener(_onSeen);
  }

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void activate() {
    super.activate();
    _follow();
    _onSeen();
  }

  @override
  void dispose() {
    _unfollow();
    _catchUp?.cancel();
    super.dispose();
  }

  void _onSeen() {
    if (_behind && _seen) _build();
  }

  void _build() {
    _catchUp?.cancel();
    if (!mounted) return;
    setState(() => _behind = false);
  }

  /// As [setState], but the build waits while the page is not seen. [change]
  /// is made at once either way.
  @protected
  void setWhenSeen([VoidCallback? change]) {
    if (!mounted) return;
    change?.call();
    _behind = true;
    if (_seen) {
      _build();
      return;
    }
    _catchUpLater();
  }

  void _catchUpLater() {
    _catchUp?.cancel();
    _catchUp = Timer(
      _after,
      () => SchedulerBinding.instance.transientCallbackCount > 0
          ? _catchUpLater()
          : _build(),
    );
  }
}

/// Builds with what [select] reads from a cubit's state, as a `BlocSelector`
/// does, but only while it is seen ([BuildsWhenSeen]).
class WhenSeen<C extends StateStreamable<S>, S, V> extends StatefulWidget {
  const WhenSeen({super.key, required this.select, required this.builder});

  final V Function(S state) select;
  final Widget Function(BuildContext context, V value) builder;

  @override
  State<WhenSeen<C, S, V>> createState() => _WhenSeenState<C, S, V>();
}

class _WhenSeenState<C extends StateStreamable<S>, S, V>
    extends State<WhenSeen<C, S, V>>
    with BuildsWhenSeen {
  late V _value = widget.select(context.read<C>().state);
  late final StreamSubscription<S> _changes;

  @override
  void initState() {
    super.initState();
    _changes = context.read<C>().stream.listen((state) {
      final value = widget.select(state);
      if (value != _value) setWhenSeen(() => _value = value);
    });
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}
