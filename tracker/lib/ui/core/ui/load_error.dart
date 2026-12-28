import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/load_error_figure.dart';
import 'package:tracker/ui/core/ui/motion.dart';

/// Says that part of a page could not be read, and tries again on a tap.
///
/// A read fails within a frame, which looks as if Retry did nothing. So each
/// retry is shown for at least [Motion.attempt] before it is said to have
/// failed, and the tries are counted: two failures in a row look different.
/// Only a failure waits: what a retry read takes this one's place as soon as
/// it is there.
///
/// **The page keeps this in its place while [onRetry] runs.** A spinner
/// instead would make a new one after each failure, with no try to show.
class LoadError extends StatefulWidget {
  const LoadError({
    super.key,
    required this.what,
    required this.onRetry,
    this.stale = false,
    this.note,
  });

  /// What could not be read, as it reads in a sentence: "your splits".
  final String what;

  /// Reads again. Done once the read has worked or failed.
  final FutureOr<void> Function() onRetry;

  /// What was read before is still shown under this: one row instead of a
  /// block.
  final bool stale;

  /// What else there is to know, such as that nothing was deleted.
  final String? note;

  @override
  State<LoadError> createState() => _LoadErrorState();
}

class _LoadErrorState extends State<LoadError> with TickerProviderStateMixin {
  /// From this many tries on, trying again is unlikely to help.
  static const _manyTries = 4;

  /// Also times the try with reduced motion, when nothing moves.
  late final AnimationController _attempt = AnimationController(
    vsync: this,
    duration: Motion.attempt,
    animationBehavior: AnimationBehavior.preserve,
  );

  /// 0 while trying, 1 once it has failed.
  late final AnimationController _failure = AnimationController(
    vsync: this,
    duration: Motion.roomIn,
    reverseDuration: Motion.state,
    value: 1,
  );
  late final Animation<double> _tryingShown = _failure.drive(
    Tween<double>(
      begin: 1,
      end: 0,
    ).chain(CurveTween(curve: const Interval(0, 0.3))),
  );
  late final Animation<double> _failedShown = _failure.drive(
    CurveTween(curve: const Interval(0.4, 1, curve: Curves.easeOut)),
  );

  bool _trying = false;

  /// The page's own read, which failed before this was shown.
  int _tries = 1;

  @override
  void dispose() {
    _attempt.dispose();
    _failure.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    try {
      await widget.onRetry();
    } catch (error, stackTrace) {
      AppLog.error('load-error', error, stackTrace);
    }
  }

  Future<void> _retry() async {
    final reduced = Motion.reduced(context);
    setState(() => _trying = true);
    reduced ? _failure.value = 0 : unawaited(_failure.reverse());
    var reading = true;
    final read = _read().whenComplete(() => reading = false);
    try {
      await _attempt.forward(from: 0).orCancel;
    } on TickerCanceled {
      return;
    }
    if (reading && !reduced) unawaited(_attempt.repeat(reverse: true));
    await read;
    if (!mounted) return;
    _attempt.stop();
    setState(() {
      _trying = false;
      _tries++;
    });
    reduced ? _failure.value = 1 : unawaited(_failure.forward());
    Haptics.error();
  }

  /// [trying] and [failed] in one place, as large as the larger of the two,
  /// so nothing around them moves.
  Widget _either(Widget trying, Widget failed, AlignmentGeometry alignment) =>
      Stack(
        alignment: alignment,
        children: <Widget>[
          ExcludeSemantics(
            excluding: !_trying,
            child: FadeTransition(opacity: _tryingShown, child: trying),
          ),
          ExcludeSemantics(
            excluding: _trying,
            child: FadeTransition(opacity: _failedShown, child: failed),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final body = theme.typography.body;
    final stale = widget.stale;
    final align = stale ? TextAlign.start : TextAlign.center;
    // The tabs' own text style has no room between lines.
    final title = (stale ? body.sm : body.md).copyWith(
      fontWeight: FontWeight.w600,
      height: 1.3,
    );
    final quiet = (stale ? body.xs : body.sm).copyWith(
      color: theme.colors.mutedForeground,
      height: 1.35,
    );
    final figure = LoadErrorFigure(
      attempt: _attempt,
      failure: _failure,
      width: stale ? 45 : 96,
    );
    final words = Semantics(
      liveRegion: true,
      container: true,
      child: Column(
        crossAxisAlignment: .stretch,
        mainAxisSize: .min,
        children: <Widget>[
          _either(
            Text(
              '${stale ? 'Refreshing' : 'Loading'} ${widget.what}',
              style: title,
              textAlign: align,
            ),
            Text(
              'Could not ${stale ? 'refresh' : 'load'} ${widget.what}.',
              style: title,
              textAlign: align,
            ),
            stale ? AlignmentDirectional.topStart : Alignment.topCenter,
          ),
          if (widget.note case final note?) ...[
            const SizedBox(height: 6),
            Text(note, style: quiet, textAlign: align),
          ],
          SizedBox(height: stale ? 2 : 6),
          ExcludeSemantics(
            excluding: _trying,
            child: FadeTransition(
              opacity: _failedShown,
              child: Text(
                _tries == 1 ? 'Tried once' : 'Tried $_tries times',
                style: quiet.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                textAlign: align,
              ),
            ),
          ),
          AnimatedReveal(
            child: _tries < _manyTries
                ? null
                : SizedBox(
                    width: double.infinity,
                    child: Text(
                      'Restarting the app may help.',
                      style: quiet,
                      textAlign: align,
                    ),
                  ),
          ),
        ],
      ),
    );
    final retry = FButton(
      variant: .outline,
      size: stale ? .sm : .md,
      mainAxisSize: .min,
      onPress: _trying ? null : _retry,
      child: const Text('Retry'),
    );
    return FCard(
      child: Padding(
        padding: stale
            ? const EdgeInsets.all(12)
            : const EdgeInsets.fromLTRB(16, 24, 16, 20),
        child: stale
            ? Row(
                children: <Widget>[
                  figure,
                  const SizedBox(width: 12),
                  Expanded(child: words),
                  const SizedBox(width: 12),
                  retry,
                ],
              )
            : Column(
                crossAxisAlignment: .stretch,
                children: <Widget>[
                  Center(child: figure),
                  const SizedBox(height: 16),
                  words,
                  const SizedBox(height: 16),
                  Center(child: retry),
                ],
              ),
      ),
    );
  }
}
