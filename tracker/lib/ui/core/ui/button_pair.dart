import 'package:flutter/widgets.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';

/// Two buttons side by side, [end] the one to take.
///
/// In large text they go one over the other at full width: side by side each
/// label shrank on its own, and two buttons of one row read in two sizes.
/// [end] is then on top, as in the sheets that ask before they delete, unless
/// the two are equals ([endFirst] false) and keep their reading order.
class ButtonPair extends StatelessWidget {
  const ButtonPair({
    super.key,
    required this.start,
    required this.end,
    this.startFlex = 1,
    this.endFlex = 1,
    this.gap = 8,
    this.endFirst = true,
  });

  final Widget start;
  final Widget end;
  final int startFlex;
  final int endFlex;
  final double gap;
  final bool endFirst;

  @override
  Widget build(BuildContext context) => isTightOf(context)
      ? Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            endFirst ? end : start,
            SizedBox(height: gap),
            endFirst ? start : end,
          ],
        )
      : Row(
          children: <Widget>[
            Expanded(flex: startFlex, child: start),
            SizedBox(width: gap),
            Expanded(flex: endFlex, child: end),
          ],
        );
}
