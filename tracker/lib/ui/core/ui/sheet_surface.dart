import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';

/// The opaque, top-rounded surface a bottom sheet's content sits on, with a
/// grab handle: showFSheet paints no surface of its own. [scrollable] lets
/// tall content scroll inside the sheet's height cap; [footer] stays docked
/// under it, over a line unless [footerLine] is off. The surface spans the
/// window; what is on it keeps to the column of a page.
class SheetSurface extends StatelessWidget {
  const SheetSurface({
    super.key,
    required this.child,
    this.scrollable = false,
    this.footer,
    this.footerLine = true,
    this.controller,
  }) : slivers = const [];

  /// Content that scrolls and can be long: only what is in view is built.
  const SheetSurface.slivers({super.key, required this.slivers, this.footer})
    : child = const SizedBox(),
      scrollable = true,
      footerLine = true,
      controller = null;

  final Widget child;
  final List<Widget> slivers;
  final bool scrollable;
  final Widget? footer;
  final bool footerLine;

  /// Scrolls [child] when [scrollable].
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    const edges = EdgeInsets.fromLTRB(16, 0, 16, 16);
    final padded = _column(edges, child);
    // Its own layers: the sheet slides, and its content scrolls, without
    // being painted again on every frame.
    return RepaintBoundary(
      child: OpeningFrames(
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 8, bottom: 14),
                    decoration: BoxDecoration(
                      color: colors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                if (slivers.isNotEmpty)
                  Flexible(
                    child: _keyboardFirst(
                      LayoutBuilder(
                        builder: (context, constraints) => CustomScrollView(
                          shrinkWrap: true,
                          // What fits does not scroll: a swipe closes it.
                          primary: false,
                          slivers: <Widget>[
                            SliverPadding(
                              // As wide as [MaxWidth] lets the footer be.
                              padding:
                                  edges +
                                  EdgeInsets.symmetric(
                                    horizontal: math.max(
                                      0,
                                      (constraints.maxWidth -
                                              MaxWidth.defaultMaxWidth) /
                                          2,
                                    ),
                                  ),
                              sliver: SliverMainAxisGroup(slivers: slivers),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (scrollable)
                  Flexible(
                    child: _keyboardFirst(
                      SingleChildScrollView(
                        controller: controller,
                        child: RepaintBoundary(child: padded),
                      ),
                    ),
                  )
                else
                  _keyboardFirst(padded),
                if (footer case final footer?)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: footerLine
                          ? Border(top: BorderSide(color: colors.border))
                          : null,
                    ),
                    child: _column(
                      EdgeInsets.fromLTRB(16, footerLine ? 12 : 4, 16, 16),
                      PinnedTextScale(child: footer),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// While the keyboard is up, a swipe on the content hides it instead of
  /// closing the sheet with what was typed. The next swipe closes, and so does
  /// one on the grab handle.
  static Widget _keyboardFirst(Widget content) =>
      KeyboardDismiss(slop: kTouchSlop, child: content);

  static Widget _column(EdgeInsets padding, Widget child) => MaxWidth(
    child: SizedBox(
      width: double.infinity,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// [builder], called the first time only. The sheet calls its builder again
/// on every frame of the keyboard animation; the same widget back keeps its
/// fields from rebuilding with it.
WidgetBuilder builtOnce(WidgetBuilder builder) {
  Widget? built;
  return (context) => built ??= builder(context);
}
