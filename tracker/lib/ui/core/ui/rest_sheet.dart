import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';

/// What the rest sheet hands back: a rest in seconds, or null for the
/// default rest.
class RestChoice {
  const RestChoice(this.seconds);

  final int? seconds;
}

/// Edits a rest: 15 seconds a tap from 0:15 to 10:00 (hold to keep going),
/// or one of the usual rests in one tap. With [defaultRest] a switch lets
/// the rest follow the default instead; an [initial] of null starts on it.
/// Swiping the sheet away cancels (null).
Future<RestChoice?> showRestSheet(
  BuildContext context, {
  required String title,
  String? description,
  required int? initial,
  int? defaultRest,
  String actionLabel = 'Save',
}) => showEditSheet<RestChoice>(
  context,
  builder: (_) => _RestSheet(
    title: title,
    description: description,
    initial: initial,
    defaultRest: defaultRest,
    actionLabel: actionLabel,
  ),
);

class _RestSheet extends StatefulWidget {
  const _RestSheet({
    required this.title,
    required this.description,
    required this.initial,
    required this.defaultRest,
    required this.actionLabel,
  });

  final String title;
  final String? description;
  final int? initial;
  final int? defaultRest;
  final String actionLabel;

  @override
  State<_RestSheet> createState() => _RestSheetState();
}

class _RestSheetState extends State<_RestSheet> {
  late int _seconds = clampRest(
    widget.initial ?? widget.defaultRest ?? initialDefaultRestSeconds,
  );
  late bool _useDefault = widget.defaultRest != null && widget.initial == null;
  Timer? _repeat;

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  /// Picking a time leaves the default.
  void _set(int seconds) => setState(() {
    _seconds = clampRest(seconds);
    _useDefault = false;
  });

  void _step(int direction) =>
      _set((_useDefault ? _shown : _seconds) + direction * restStepSeconds);

  int get _shown => _useDefault ? widget.defaultRest! : _seconds;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final defaultRest = widget.defaultRest;
    return EditSheet(
      title: widget.title,
      description: widget.description,
      actionLabel: widget.actionLabel,
      onAction: () =>
          Navigator.of(context).pop(RestChoice(_useDefault ? null : _seconds)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (defaultRest != null)
            FTappable(
              onPress: () => setState(() => _useDefault = !_useDefault),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Use the default',
                            style: theme.typography.body.sm,
                          ),
                          Text(
                            '${restLabel(defaultRest)}, from Settings',
                            style: theme.typography.body.xs.copyWith(
                              color: theme.colors.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FSwitch(
                      value: _useDefault,
                      onChange: (value) => setState(() => _useDefault = value),
                    ),
                  ],
                ),
              ),
            ),
          // Dimmed while the default holds; a step or a pick leaves it.
          AnimatedOpacity(
            opacity: _useDefault ? 0.45 : 1,
            duration: const Duration(milliseconds: 150),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _value(context),
                const SizedBox(height: 6),
                Text(
                  '15 s a tap. Hold to keep going.',
                  textAlign: TextAlign.center,
                  style: theme.typography.body.xs.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
                const SizedBox(height: 14),
                _presets(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _value(BuildContext context) {
    final theme = context.theme;
    Widget stepper(int direction) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _step(direction),
      onLongPressStart: (_) {
        _repeat?.cancel();
        _repeat = Timer.periodic(
          const Duration(milliseconds: 120),
          (_) => _step(direction),
        );
      },
      onLongPressEnd: (_) => _repeat?.cancel(),
      child: Semantics(
        button: true,
        label: direction > 0 ? 'Longer rest' : 'Shorter rest',
        child: Container(
          width: 52,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colors.muted,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(
            direction > 0 ? FLucideIcons.plus : FLucideIcons.minus,
            size: 18,
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colors.border),
      ),
      child: Row(
        children: <Widget>[
          stepper(-1),
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: 'Rest ${restLabel(_shown)}',
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      restLabel(_shown),
                      style: theme.typography.body.xl.copyWith(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'min:sec',
                      style: theme.typography.body.xs3.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          stepper(1),
        ],
      ),
    );
  }

  /// The usual rests as one segmented row; the one shown is picked.
  Widget _presets(BuildContext context) {
    final theme = context.theme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.colors.muted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: <Widget>[
          for (final preset in restPresets)
            Expanded(
              child: FTappable(
                semanticsLabel: 'Rest ${restLabel(preset)}',
                selected: preset == _shown,
                onPress: () => _set(preset),
                child: Container(
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: preset == _shown ? theme.colors.background : null,
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: preset == _shown
                        ? const [
                            BoxShadow(
                              color: Color(0x1A000000),
                              blurRadius: 2,
                              offset: Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    restLabel(preset),
                    style: theme.typography.body.xs.copyWith(
                      fontWeight: preset == _shown
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: preset == _shown
                          ? theme.colors.foreground
                          : theme.colors.mutedForeground,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
