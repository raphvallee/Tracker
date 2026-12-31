import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/models/workout_split_templates.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/file_export.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/name_field.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/row_motion.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/exercises/widgets/library_parts.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';
import 'package:tracker/ui/splits/widgets/scan_split_page.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// How a split from a friend comes in.
enum _FromFriend { scan, paste, file }

/// A split to make: an empty one, or with the days of [template].
typedef _NewSplit = ({String title, MovementSplitTemplate? template});

/// Asks for a new split's name and creates it straight away: it shows up in
/// the Splits tab ready for its days, or with those of a template. A friend's
/// split opens on the Import page first.
Future<void> showNewSplitSheet(BuildContext context) async {
  final repo = RepositoryScope.maybeOf(context);
  final choice = await showEditSheet<Object>(
    context,
    builder: (_) => const _NewSplitSheet(),
  );
  if (!context.mounted) return;
  if (choice is _FromFriend) return _receive(context, choice);
  if (choice is! _NewSplit || repo == null) return;
  try {
    await createSplit(
      repo,
      title: choice.title,
      days: choice.template?.createDays(defaultSetTargetOf(context)) ?? [],
    );
  } catch (error, stackTrace) {
    AppLog.error('new-split', error, stackTrace);
    if (context.mounted) {
      showFailureToast(context, 'Could not create the split.');
    }
  }
}

/// The rows under the name. One is open at a time, and the other makes way.
enum _Row { template, shared }

/// The name of a split of one's own comes first. Templates and a friend's
/// split stay folded in a row each until they are asked for.
class _NewSplitSheet extends StatefulWidget {
  const _NewSplitSheet();

  @override
  State<_NewSplitSheet> createState() => _NewSplitSheetState();
}

class _NewSplitSheetState extends State<_NewSplitSheet> {
  final _name = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'new split name');
  _Row? _open;
  MovementSplitTemplate? _template;

  @override
  void dispose() {
    _nameFocus.dispose();
    _name.dispose();
    super.dispose();
  }

  /// What the split would be called now: its template's name until it has one
  /// of its own.
  String get _title {
    final typed = _name.text.trim();
    return typed.isEmpty ? _template?.title ?? '' : typed;
  }

  void _create() =>
      Navigator.of(context).pop((title: _title, template: _template));

  void _toggle(_Row row) => setState(() => _open = _open == row ? null : row);

  void _choose(MovementSplitTemplate? template) => setState(() {
    _template = template;
    _open = null;
  });

  /// Where the open row does not fit under the name, the name scrolls away for
  /// it: on a small phone with the keyboard up, or in large text.
  void _followOpening(BuildContext rowContext, double share) {
    final viewport = Scrollable.maybeOf(rowContext)?.context.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    followOpening(
      rowContext,
      share,
      visibleBottom: viewport.localToGlobal(Offset(0, viewport.size.height)).dy,
      keepsTop: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return SheetSurface(
      scrollable: true,
      footerLine: false,
      footer: ListenableBuilder(
        listenable: _name,
        builder: (context, _) => AccentButton(
          large: true,
          fill: colors.primary,
          ink: colors.primaryForeground,
          label: 'Create split',
          onPress: _title.isEmpty ? null : _create,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          NameField(
            controller: _name,
            focusNode: _nameFocus,
            autofocus: true,
            label: 'Split name',
            hint: _template?.title ?? 'Split name',
            onSubmitted: () =>
                _title.isEmpty ? _nameFocus.unfocus() : _create(),
          ),
          const SizedBox(height: 12),
          RowMotion(
            open: _open == _Row.template,
            onOpening: _followOpening,
            builder: (context, template) => RowMotion(
              open: _open == _Row.shared,
              onOpening: _followOpening,
              builder: (context, shared) => RowMotion(
                open: _template != null,
                builder: (context, chosen) => _rows(template, shared, chosen),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Both rows in one card, by how open each is and how far a template is
  /// [chosen].
  Widget _rows(
    RowMotionValues template,
    RowMotionValues shared,
    RowMotionValues chosen,
  ) {
    // The motions mirror each other: as the list folds because a template was
    // chosen in it, the two add up to 1 and the other row stays away.
    final both = math.max(0.0, 1 - template.open - shared.open - chosen.open);
    return FCard(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Room(
            share: 1 - shared.open,
            opacity: shared.foldedParts,
            isLive: _open != _Row.shared,
            child: _SectionRow(
              icon: FLucideIcons.layoutList,
              title: 'Start from template',
              open: _open == _Row.template,
              chosen: _template,
              onPress: () => _toggle(_Row.template),
              onRemove: () => _choose(null),
            ),
          ),
          _Room(
            share: template.open,
            opacity: template.openParts,
            isLive: _open == _Row.template,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final template in movementSplitTemplates)
                  _OptionRow(
                    title: template.title,
                    detail: _dayNames(template),
                    onPress: () => _choose(template),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: both,
            child: ColoredBox(color: context.theme.colors.border),
          ),
          _Room(
            share: math.max(0, 1 - template.open - chosen.open),
            opacity: math.min(template.foldedParts, chosen.foldedParts),
            isLive: _open != _Row.template && _template == null,
            child: _SectionRow(
              icon: FLucideIcons.download,
              title: 'Import shared split',
              open: _open == _Row.shared,
              onPress: () => _toggle(_Row.shared),
            ),
          ),
          _Room(
            share: shared.open,
            opacity: shared.openParts,
            isLive: _open == _Row.shared,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final (from, icon, title) in [
                  if (canScanSplits)
                    (_FromFriend.scan, FLucideIcons.scanLine, 'Scan a QR code'),
                  (
                    _FromFriend.paste,
                    FLucideIcons.clipboardPaste,
                    'Paste shared text',
                  ),
                  (_FromFriend.file, FLucideIcons.fileUp, 'Open a file'),
                ])
                  _OptionRow(
                    icon: icon,
                    title: title,
                    onPress: () => Navigator.of(context).pop(from),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _dayNames(MovementSplitTemplate template) =>
    template.days.map((day) => day.$1).join(', ');

/// The room a part of the card has while it comes and goes: [share] of its
/// height. It takes taps and is read out only while it [isLive].
class _Room extends StatelessWidget {
  const _Room({
    required this.share,
    required this.opacity,
    required this.isLive,
    required this.child,
  });

  final double share;
  final double opacity;
  final bool isLive;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (share <= 0) return const SizedBox.shrink();
    return ExcludeFocus(
      excluding: !isLive,
      child: IgnorePointer(
        ignoring: !isLive,
        child: ExcludeSemantics(
          excluding: !isLive,
          child: ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: share,
              child: Opacity(opacity: opacity, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row that unfolds what can be chosen under it, then says what was.
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    required this.icon,
    required this.title,
    required this.open,
    required this.onPress,
    this.chosen,
    this.onRemove,
  });

  final IconData icon;
  final String title;
  final bool open;
  final VoidCallback onPress;
  final MovementSplitTemplate? chosen;
  final VoidCallback? onRemove;

  /// The width its text starts after, as on the rows under it.
  static const double indent = 48;
  static const double _end = 52;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final chosen = this.chosen;
    final says = chosen == null ? title : _dayNames(chosen);
    final from = chosen == null
        ? null
        : '${plural('day', chosen.days.length)} from a template';
    return Stack(
      children: <Widget>[
        Semantics(
          expanded: open,
          child: PressFade(
            semanticsLabel: from == null ? says : '$says, $from',
            onPress: onPress,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, _end, 8),
                  child: Row(
                    children: <Widget>[
                      AppIcon(icon, size: 20, color: colors.foreground),
                      const SizedBox(width: indent - 14 - 20),
                      Expanded(
                        child: AnimatedSwap(
                          child: SizedBox(
                            key: ValueKey(says),
                            width: double.infinity,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Text(
                                  says,
                                  style: theme.typography.body.sm.copyWith(
                                    fontWeight: from == null
                                        ? FontWeight.w500
                                        : FontWeight.w600,
                                    height: 1.3,
                                  ),
                                ),
                                if (from != null)
                                  Text(
                                    from,
                                    style: theme.typography.body.xs.copyWith(
                                      color: colors.mutedForeground,
                                      height: 1.3,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        // Beside the row's tap, not in it: the cross takes its own.
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: _end,
          child: Center(child: _trailing(context, colors)),
        ),
      ],
    );
  }

  /// The chevron, which gives way to a cross once something is chosen.
  Widget _trailing(BuildContext context, FColors colors) {
    final removes = chosen != null;
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.state),
      switchInCurve: Motion.enter,
      switchOutCurve: Motion.exit,
      transitionBuilder: (child, animation) {
        final leaving = child.key != ValueKey(removes);
        return IgnorePointer(
          ignoring: leaving,
          child: ExcludeSemantics(
            excluding: leaving,
            child: FadeTransition(opacity: animation, child: child),
          ),
        );
      },
      child: removes
          ? AppIconButton(
              key: const ValueKey(true),
              icon: FLucideIcons.x,
              tooltip: 'Remove template',
              onPress: onRemove,
            )
          : IgnorePointer(
              key: const ValueKey(false),
              child: AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: Motion.of(context, Motion.state),
                curve: Motion.enter,
                child: AppIcon(
                  FLucideIcons.chevronDown,
                  size: 18,
                  color: colors.mutedForeground,
                ),
              ),
            ),
    );
  }
}

/// One of the choices under a [_SectionRow]. [detail] stands at its end, or
/// under [title] where the two do not fit beside each other.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.title,
    required this.onPress,
    this.icon,
    this.detail,
  });

  final IconData? icon;
  final String title;
  final String? detail;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final detail = this.detail;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: PressFade(
        semanticsLabel: detail == null ? title : '$title: $detail',
        onPress: onPress,
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(_SectionRow.indent, 8, 14, 8),
              child: Row(
                children: <Widget>[
                  if (icon case final icon?) ...[
                    AppIcon(icon, size: 20, color: colors.mutedForeground),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: <Widget>[
                        Text(
                          title,
                          style: theme.typography.body.sm.copyWith(
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                        if (detail != null)
                          Text(
                            detail,
                            style: theme.typography.body.xs.copyWith(
                              color: colors.mutedForeground,
                              height: 1.3,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
