import 'dart:async';

import 'package:flutter/gestures.dart'
    show kDoubleTapSlop, kDoubleTapTimeout, kTouchSlop;
import 'package:flutter/widgets.dart';

/// Tells a [SecondTapGuard] that a sheet closed.
class SheetObserver extends NavigatorObserver with ChangeNotifier {
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) notifyListeners();
  }
}

/// Keeps the second tap of a double tap from what a closing sheet uncovers: a
/// sheet takes no touches while it leaves, so Finish tapped twice would open
/// the tab under it. Only the place tapped is held, for as long as a double
/// tap can take.
class SecondTapGuard extends StatefulWidget {
  const SecondTapGuard({super.key, required this.sheets, required this.child});

  final SheetObserver sheets;
  final Widget child;

  @override
  State<SecondTapGuard> createState() => _SecondTapGuardState();
}

class _SecondTapGuardState extends State<SecondTapGuard> {
  /// Where the last touch came down, and null once it moved: a drag that
  /// closes a sheet has no second tap.
  Offset? _tapped;

  /// The place held.
  final ValueNotifier<Offset?> _held = ValueNotifier(null);
  Timer? _release;

  @override
  void initState() {
    super.initState();
    widget.sheets.addListener(_onSheetClosed);
  }

  @override
  void dispose() {
    widget.sheets.removeListener(_onSheetClosed);
    _release?.cancel();
    _held.dispose();
    super.dispose();
  }

  void _onSheetClosed() {
    if (_tapped == null) return;
    _held.value = _tapped;
    _release?.cancel();
    _release = Timer(kDoubleTapTimeout, () => _held.value = null);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => _tapped = event.localPosition,
    onPointerMove: (event) {
      final from = _tapped;
      if (from != null && (event.localPosition - from).distance > kTouchSlop) {
        _tapped = null;
      }
    },
    child: Stack(
      fit: StackFit.expand,
      children: <Widget>[
        widget.child,
        ValueListenableBuilder(
          valueListenable: _held,
          builder: (context, held, _) => held == null
              ? const SizedBox.shrink()
              : Stack(
                  children: <Widget>[
                    Positioned.fromRect(
                      rect: Rect.fromCircle(
                        center: held,
                        radius: kDoubleTapSlop,
                      ),
                      child: const AbsorbPointer(),
                    ),
                  ],
                ),
        ),
      ],
    ),
  );
}
