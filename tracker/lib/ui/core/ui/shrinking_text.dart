import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The most text grows anywhere in the app. Twice the size is what a phone's
/// larger text has to reach; past it no row of a workout fits a phone.
const maxTextScale = 2.0;

/// The phone's text size, as far as a small mark beside a name takes it: the
/// mark shares the name's line.
TextScaler tagTextScalerOf(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);

/// The width a row of several columns is laid out for, at normal text.
const _rowRoom = 200.0;

/// The most text grows where several columns share one line: as far as leaves
/// the row its [_rowRoom], so a narrow phone stops sooner than a wide one
/// rather than cutting names and numbers short.
double maxRowTextScaleOf(BuildContext context) =>
    (MediaQuery.sizeOf(context).width / _rowRoom).clamp(1.0, maxTextScale);

/// The most text grows in what is pinned over a page that scrolls, its title
/// bar and the buttons docked under it: as far as a tall screen still leaves
/// the page room to read, and on a low one no further than a third larger.
double maxPinnedTextScaleOf(BuildContext context) =>
    (MediaQuery.sizeOf(context).height / 478).clamp(1.3, maxTextScale);

/// Keeps the text of [child] within [maxPinnedTextScaleOf].
class PinnedTextScale extends StatelessWidget {
  const PinnedTextScale({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: maxPinnedTextScaleOf(context),
    child: child,
  );
}

/// How wide the screen is in text of normal size: at twice the size a wide
/// phone has the room of one half as wide. What has to share a line asks
/// this, never which phone it is on.
double textRoomOf(BuildContext context) =>
    MediaQuery.sizeOf(context).width /
    (MediaQuery.textScalerOf(context).scale(100) / 100);

/// The least [textRoomOf] in which what shares a line still fits beside each
/// other. Under it a row gives a name more lines and puts values under it.
const double sideBySideRoom = 320;

/// Whether large text leaves a line too little room for two things on it.
bool isTightOf(BuildContext context) => textRoomOf(context) < sideBySideRoom;

/// [text] as a line in large text takes it: with spaces it never breaks at,
/// so a set such as "80 kg × 8" goes to the next line whole. Elsewhere lines
/// do not wrap, and it is [text] itself.
String unbrokenOf(BuildContext context, String text) =>
    isTightOf(context) ? text.replaceAll(' ', '\u00A0') : text;

/// A name somebody chose or a row's title, on one line: in large text on up
/// to three, as half a name is a guess.
class NameText extends StatelessWidget {
  const NameText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: isTightOf(context) ? 3 : 1,
    overflow: TextOverflow.ellipsis,
    style: style,
  );
}

/// The phone's text size, as far as a row takes it.
TextScaler rowTextScalerOf(BuildContext context) =>
    MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: maxRowTextScaleOf(context));

/// Keeps the text of [child] within [maxRowTextScaleOf].
class RowTextScale extends StatelessWidget {
  const RowTextScale({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: maxRowTextScaleOf(context),
    child: child,
  );
}

/// One line that gives back what large text added before it is cut short, for
/// a place that cannot grow with it.
class ShrinkingText extends StatelessWidget {
  const ShrinkingText(
    this.text, {
    super.key,
    this.style,
    this.alignment = AlignmentDirectional.centerStart,
  });

  final String text;
  final TextStyle? style;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final line = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: constraints.maxWidth * math.max(1.0, scale),
          ),
          child: line,
        ),
      ),
    );
  }
}
