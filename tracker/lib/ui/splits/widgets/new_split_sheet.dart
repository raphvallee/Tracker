import 'dart:math' as math;

import 'package:tracker/domain/models/plan_limits.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/models/workout_split_templates.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/file_export.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';
import 'package:tracker/ui/splits/widgets/scan_split_page.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';
import 'package:tracker/utils/form_validators.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

const _blank = Object();

/// How a split from a friend comes in.
enum _FromFriend { scan, paste, file }

/// Asks how to start a split (blank, a template, or one a friend shares)
/// and creates it straight away: it shows up in the Splits tab ready for
/// its days. A friend's split opens on the Import page first.
Future<void> showNewSplitSheet(BuildContext context) async {
  final repo = RepositoryScope.maybeOf(context);
  final choice = await showFSheet<Object>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.85,
    builder: (sheetContext) {
      final theme = sheetContext.theme;
      return SheetSurface(
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'New split',
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Start blank, from a template or from a friend. You can change '
              'everything after.',
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
            const SizedBox(height: 12),
            ItemCard(
              divider: .full,
              children: <FItem>[
                FItem(
                  prefix: const Icon(FLucideIcons.plus),
                  title: const Text('Blank split'),
                  subtitle: const Text('Name it, then add your days'),
                  onPress: () => Navigator.of(sheetContext).pop(_blank),
                ),
                for (final template in workoutSplitTemplates)
                  FItem(
                    prefix: const Icon(FLucideIcons.layoutList),
                    title: Text(template.title),
                    subtitle: Text(template.days.join(', ')),
                    onPress: () => Navigator.of(sheetContext).pop(template),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Choose exercises as you train',
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colors.mutedForeground,
              ),
            ),
            const SizedBox(height: 8),
            ItemCard(
              divider: .full,
              children: <FItem>[
                for (final template in movementSplitTemplates)
                  FItem(
                    key: ValueKey('movement-split-${template.title}'),
                    prefix: const Icon(FLucideIcons.shuffle),
                    title: Text(template.title),
                    subtitle: Text(
                      template.days.length == 1
                          ? '${template.days.single.$2.length} movements'
                          : template.days.map((day) => day.$1).join(', '),
                    ),
                    onPress: () => Navigator.of(sheetContext).pop(template),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'From a friend',
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colors.mutedForeground,
              ),
            ),
            const SizedBox(height: 8),
            ItemCard(
              divider: .full,
              children: <FItem>[
                if (canScanSplits)
                  FItem(
                    prefix: const Icon(FLucideIcons.scanLine),
                    title: const Text('Scan a QR code'),
                    // Share is the menu row to tap.
                    // ignore: tracker_lints/sentence_case
                    subtitle: const Text('Their phone shows it under Share'),
                    onPress: () =>
                        Navigator.of(sheetContext).pop(_FromFriend.scan),
                  ),
                FItem(
                  prefix: const Icon(FLucideIcons.clipboardPaste),
                  title: const Text('Paste shared text'),
                  subtitle: const Text('The message they copied in Tracker'),
                  onPress: () =>
                      Navigator.of(sheetContext).pop(_FromFriend.paste),
                ),
                FItem(
                  prefix: const Icon(FLucideIcons.fileUp),
                  title: const Text('Open a file'),
                  subtitle: const Text(
                    'A .$splitFileExtension file they sent you',
                  ),
                  onPress: () =>
                      Navigator.of(sheetContext).pop(_FromFriend.file),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  if (choice is _FromFriend) {
    if (context.mounted) await _receive(context, choice);
    return;
  }
  if (choice == null || repo == null || !context.mounted) return;
  final String title;
  var description = '';
  final List<WorkoutSplitDay> days;
  if (choice is WorkoutSplitTemplate) {
    title = choice.title;
    days = choice.createDays();
  } else if (choice is MovementSplitTemplate) {
    title = choice.title;
    days = choice.createDays(defaultSetTargetOf(context));
  } else {
    final named = await editSplitDetails(
      context,
      title: 'New split',
      confirmLabel: 'Create',
    );
    if (named == null || !context.mounted) return;
    title = named.title;
    description = named.description;
    days = [];
  }
  try {
    await createSplit(repo, title: title, description: description, days: days);
  } catch (error, stackTrace) {
    AppLog.error('new-split', error, stackTrace);
    if (context.mounted) {
      showFailureToast(context, 'Could not create the split.');
    }
  }
}

Future<void> _receive(BuildContext context, _FromFriend how) async {
  final String? text;
  switch (how) {
    case _FromFriend.scan:
      text = await Navigator.of(
        context,
        rootNavigator: true,
      ).push<String>(slideRoute(context, const ScanSplitPage()));
    case _FromFriend.paste:
      String? clipboard;
      try {
        clipboard = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      } on PlatformException catch (error, stackTrace) {
        // Not readable is the same as nothing in it.
        AppLog.error('open-split-clipboard', error, stackTrace);
      }
      if (clipboard != null && looksLikeSharedSplit(clipboard)) {
        text = clipboard;
      } else {
        if (!context.mounted) return;
        text = await showEditSheet<String>(
          context,
          builder: (_) => const _PasteSheet(),
        );
      }
    case _FromFriend.file:
      try {
        final bytes = await pickFileBytes(maxBytes: maxSharedFileBytes);
        if (bytes != null && context.mounted) {
          openSharedSplitFile(context, bytes);
        }
      } catch (error, stackTrace) {
        AppLog.error('open-split-file', error, stackTrace);
        if (context.mounted) {
          showFailureToast(context, 'Could not open the file.');
        }
      }
      return;
  }
  if (text == null || !context.mounted) return;
  await openSharedSplit(context, text);
}

/// A field to paste a friend's message into, when the clipboard has no
/// split in it.
class _PasteSheet extends StatefulWidget {
  const _PasteSheet();

  @override
  State<_PasteSheet> createState() => _PasteSheetState();
}

class _PasteSheetState extends State<_PasteSheet> {
  /// The longest text the field shows. A code is one word, and the time to lay
  /// a word out grows with the square of its length: a minute for a million
  /// characters.
  static const _maxShown = 20000;

  /// How much of it may be anything but ASCII, which a code is made of. 20,000
  /// letters and marks of many scripts take 10 seconds to lay out.
  static const _maxOtherShown = 2000;

  final _text = TextEditingController();
  late final _formatters = [
    TextLimitFormatter(),
    TextInputFormatter.withFunction((old, now) {
      final text = now.text;
      if (text.length <= _maxShown &&
          text.codeUnits.where((unit) => unit > 0x7F).length <=
              _maxOtherShown) {
        return now;
      }
      // Opened, or refused, without being shown.
      _open(text);
      return old;
    }),
  ];
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _open(String text) {
    if (!looksLikeSharedSplit(text)) {
      setState(
        () => _error =
            'No split in this text. Paste the whole message your friend '
            'sent.',
      );
      return;
    }
    closeOwnRoute(context, text);
  }

  @override
  Widget build(BuildContext context) {
    return EditSheet(
      title: 'Paste shared text',
      description:
          'Your friend taps Share on a split, then Copy as text, and sends '
          'you the message. Paste all of it here.',
      actionLabel: 'Open',
      onAction: () => _open(_text.text),
      child: FTextField(
        control: FTextFieldControl.managed(
          controller: _text,
          onChange: (_) => setState(() => _error = null),
        ),
        label: const Text('Message'),
        hint: '... ${splitCodePrefix}eJy...',
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        inputFormatters: _formatters,
        error: _error == null ? null : Text(_error!),
      ),
    );
  }
}

/// Saves a new split after the existing ones.
Future<int> createSplit(
  TrackerRepository repo, {
  required String title,
  String description = '',
  required List<WorkoutSplitDay> days,
}) async {
  final all = await repo.splits.getAll();
  final order = all.isEmpty ? 0 : all.map((s) => s.order).reduce(math.max) + 1;
  return repo.splits.put(
    WorkoutSplit(
      title: freeName(title, {for (final s in all) normalizedName(s.title)}),
      description: description,
      splitDays: days,
      order: order,
    ),
  );
}

/// A sheet for a split's name and description; null when cancelled.
Future<({String title, String description})?> editSplitDetails(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String name = '',
  String description = '',
}) {
  return showEditSheet<({String title, String description})>(
    context,
    builder: (_) => _SplitDetailsSheet(
      title: title,
      confirmLabel: confirmLabel,
      name: name,
      description: description,
    ),
  );
}

class _SplitDetailsSheet extends StatefulWidget {
  const _SplitDetailsSheet({
    required this.title,
    required this.confirmLabel,
    required this.name,
    required this.description,
  });

  final String title;
  final String confirmLabel;
  final String name;
  final String description;

  @override
  State<_SplitDetailsSheet> createState() => _SplitDetailsSheetState();
}

class _SplitDetailsSheetState extends State<_SplitDetailsSheet> {
  late final _name = TextEditingController(text: widget.name);
  late final _description = TextEditingController(text: widget.description);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _confirm() {
    final error = requiredText(_name.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context)
        .pop((title: _name.text.trim(), description: _description.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return EditSheet(
      title: widget.title,
      actionLabel: widget.confirmLabel,
      onAction: _confirm,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          FTextField(
            control: FTextFieldControl.managed(
              controller: _name,
              onChange: (_) => setState(() => _error = null),
            ),
            label: const Text('Split name'),
            inputFormatters: [TextLimitFormatter(maxNameLength)],
            autofocus: true,
            error: _error == null ? null : Text(_error!),
          ),
          const SizedBox(height: 12),
          FTextField(
            control: FTextFieldControl.managed(controller: _description),
            label: const Text('Description (optional)'),
            inputFormatters: [TextLimitFormatter(maxDescriptionLength)],
            minLines: 1,
            maxLines: 3,
          ),
        ],
      ),
    );
  }
}
