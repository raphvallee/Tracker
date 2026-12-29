import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/set_note.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// A set's note on one line of its row, or the offer to add one. Without
/// [onTap] it only reads.
class SetNoteLine extends StatelessWidget {
  const SetNoteLine({
    super.key,
    required this.note,
    this.who = '',
    this.onTap,
    this.accent,
    this.ink,
    this.showsNextTime = true,
    this.padding = EdgeInsets.zero,
  });

  /// Null offers to add one.
  final SetNote? note;

  /// Whose note it is, for screen readers: "set 2", "warm-up".
  final String who;
  final VoidCallback? onTap;

  /// Draws the offer to add a note; grey without.
  final Color? accent;

  /// Draws all of it, on a row filled in; the theme's colors without.
  final Color? ink;

  /// Whether a note kept for next time says so.
  final bool showsNextTime;

  /// Inside the tap target.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final note = this.note;
    final muted = ink ?? theme.colors.mutedForeground;
    final color =
        ink ?? (note == null ? accent ?? muted : theme.colors.foreground);
    final style = theme.typography.body.xs.copyWith(color: color, height: 1.35);
    final nextTime = showsNextTime && (note?.nextTime ?? false);
    final line = Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              FLucideIcons.messageSquare,
              size: 14,
              color: note == null ? color : muted,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              note?.text ?? 'Add note',
              style: accent == null || note != null
                  ? style
                  : style.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (nextTime) ...[
            const SizedBox(width: 8),
            Text(
              'Shows next time',
              style: theme.typography.body.xs3.copyWith(
                color: muted,
                fontWeight: FontWeight.w600,
                height: 1.8,
              ),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return line;
    return Semantics(
      button: true,
      label: note == null
          ? 'Add note to $who'
          : 'Note on $who: ${note.text}'
                '${nextTime ? ', shows next time' : ''}. Edit',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: line,
      ),
    );
  }
}

/// The note kept from last time for this set.
class LastNote extends StatelessWidget {
  const LastNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colors.muted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(FLucideIcons.messageSquare, size: 14),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  const TextSpan(
                    text: 'Last time  ',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: text),
                ],
              ),
              style: theme.typography.body.xs.copyWith(height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// Writes a set's note. Null when closed without saving; a [SetNoteEdit]
/// without a note removes it.
Future<SetNoteEdit?> showSetNoteSheet(
  BuildContext context, {
  required String title,
  required String description,
  required SetNote? note,
  required List<String> recent,
}) => showEditSheet<SetNoteEdit>(
  context,
  builder: (_) => _SetNoteSheet(
    title: title,
    description: description,
    note: note,
    recent: recent,
  ),
);

typedef SetNoteEdit = ({SetNote? note});

class _SetNoteSheet extends StatefulWidget {
  const _SetNoteSheet({
    required this.title,
    required this.description,
    required this.note,
    required this.recent,
  });

  final String title;
  final String description;
  final SetNote? note;

  /// Notes written before, one tap to write again.
  final List<String> recent;

  @override
  State<_SetNoteSheet> createState() => _SetNoteSheetState();
}

class _SetNoteSheetState extends State<_SetNoteSheet> {
  late final TextEditingController _text = TextEditingController(
    text: widget.note?.text ?? '',
  );
  late bool _nextTime = widget.note?.nextTime ?? false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Writes [note], after what is there already.
  void _write(String note) {
    final before = _text.text.trim();
    final text = before.isEmpty ? note : '$before, $note';
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return EditSheet(
      title: widget.title,
      description: widget.description,
      onAction: () =>
          Navigator.of(context)
              .pop((note: setNoteOf(_text.text, nextTime: _nextTime))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          FTextField(
            control: FTextFieldControl.managed(controller: _text),
            inputFormatters: [TextLimitFormatter(maxDescriptionLength)],
            autofocus: true,
            hint: 'How did it feel?',
            minLines: 2,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
          ),
          if (widget.recent.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Your recent notes',
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final note in widget.recent)
                  FButton(
                    variant: .outline,
                    size: .sm,
                    mainAxisSize: .min,
                    onPress: () => _write(note),
                    child: Flexible(
                      child: Text(
                        note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          FCheckbox(
            label: const Text('Show next time'),
            value: _nextTime,
            onChange: (value) => setState(() => _nextTime = value),
          ),
        ],
      ),
    );
  }
}
