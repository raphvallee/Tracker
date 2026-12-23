import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/rest_picker.dart';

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

  /// Picking a time leaves the default.
  void _set(int seconds) => setState(() {
    _seconds = clampRest(seconds);
    _useDefault = false;
  });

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
            duration: Motion.of(context, Motion.state),
            curve: Motion.enter,
            child: RestPicker(seconds: _shown, onChange: _set),
          ),
        ],
      ),
    );
  }
}
