import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/held_look.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

// The building blocks every settings page is made of: a page of
// SettingsSections, each a card of rows. A row is a link to another page
// (SettingsLinkItem), a switch (SettingsSwitchItem), two short choices picked
// on the row (SettingsSegmentItem), choices that need an example, in a menu
// (SettingsMenuItem), or a value with its own editor (SettingsValueItem). What is no row (a preview, a big control) goes in a
// SettingsBlock. A new setting is one row in a section; a section that
// outgrows its page moves to a page of its own behind a link.

/// A settings page: a pinned header over its sections, at a readable width.
/// [dock] stays at the bottom while the sections scroll.
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.sections,
    this.dock,
  });

  final String title;
  final List<Widget> sections;
  final Widget? dock;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final dock = this.dock;
    if (dock == null) return _page(context, bottom);
    final colors = context.theme.colors;
    return Column(
      children: <Widget>[
        Expanded(child: _page(context, 0)),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.background,
            border: Border(top: BorderSide(color: colors.border)),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + bottom),
            // As tall as its content: MaxWidth's Center would fill the page.
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: MaxWidth.defaultMaxWidth,
                    ),
                    child: dock,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _page(BuildContext context, double bottom) {
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(context, title: title),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + bottom),
          sliver: SliverList.separated(
            itemCount: sections.length,
            // Each takes a new theme, picked on this page, in its own frame.
            itemBuilder: (context, i) =>
                MaxWidth(child: HeldLook(hidden: false, child: sections[i])),
            separatorBuilder: (_, _) => const SizedBox(height: 28),
          ),
        ),
      ],
    );
  }
}

/// A group of related rows in one card, with an optional heading above and
/// a note below that explains the group.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    this.title,
    this.footer,
    required this.children,
  });

  final String? title;
  final String? footer;
  final List<FItemMixin> children;

  @override
  Widget build(BuildContext context) => SettingsBlock(
    title: title,
    footer: footer,
    child: ItemCard(children: children),
  );
}

/// [child] with a section's heading and note, for what is not a card of rows.
class SettingsBlock extends StatelessWidget {
  const SettingsBlock({
    super.key,
    this.title,
    this.footer,
    required this.child,
  });

  final String? title;
  final String? footer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title case final title?)
          Padding(
            padding: const EdgeInsets.only(left: _textInset, bottom: 8),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        child,
        if (footer case final footer?)
          Padding(
            padding: const EdgeInsets.fromLTRB(_textInset, 8, _textInset, 0),
            child: Text(footer, style: _note(context)),
          ),
      ],
    );
  }
}

/// A part of a settings page, row or not, drawn from what [select] takes from
/// the settings: a change builds the parts that show it, not the page.
class SettingsPart<T> extends StatelessWidget with FItemMixin {
  const SettingsPart({super.key, required this.select, required this.builder});

  final T Function(SettingsState state) select;
  final Widget Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context) =>
      BlocSelector<SettingsCubit, SettingsState, T>(
        selector: select,
        builder: builder,
      );
}

/// A row that opens another page; [summary] says what is set there.
class SettingsLinkItem extends StatelessWidget with FItemMixin {
  const SettingsLinkItem({
    super.key,
    required this.icon,
    required this.title,
    this.summary,
    required this.onPress,
  });

  final IconData icon;
  final String title;
  final String? summary;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => FItem(
    prefix: Icon(icon),
    title: _title(title),
    subtitle: summary == null ? null : wrappingText(summary!),
    suffix: const Icon(FLucideIcons.chevronRight),
    onPress: onPress,
  );
}

/// A row with a switch; tapping anywhere on it flips the switch.
class SettingsSwitchItem extends StatelessWidget with FItemMixin {
  const SettingsSwitchItem({
    super.key,
    required this.title,
    this.description,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? description;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => FItem(
    title: _title(title),
    subtitle: description == null ? null : wrappingText(description!),
    suffix: FSwitch(value: value, onChange: onChanged),
    onPress: () => onChanged(!value),
  );
}

/// A row with two short choices beside its title, picked without leaving it.
class SettingsSegmentItem<T> extends StatelessWidget with FItemMixin {
  const SettingsSegmentItem({
    super.key,
    required this.title,
    this.description,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.width = 112,
  });

  final String title;
  final String? description;
  final List<Segment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;

  /// How wide the options are drawn: 112 fits two short ones.
  final double width;

  @override
  Widget build(BuildContext context) => FItem.raw(
    child: Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _title(title),
              if (description case final description?)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    description,
                    softWrap: true,
                    overflow: TextOverflow.visible,
                    style: _note(context),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: width,
          child: SegmentedControl<T>(
            height: 36,
            segments: segments,
            value: value,
            onChange: onChanged,
          ),
        ),
      ],
    ),
  );
}

/// A row showing a value that [onPress] edits, e.g. in a sheet of its own.
class SettingsValueItem extends StatelessWidget with FItemMixin {
  const SettingsValueItem({
    super.key,
    required this.title,
    this.description,
    required this.value,
    required this.onPress,
  });

  final String title;
  final String? description;
  final String value;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => _valueRow(
    context,
    title: title,
    description: description,
    value: value,
    onPress: onPress,
  );
}

/// A row showing the picked one of [options], which opens a menu of them all,
/// each beside its [example].
class SettingsMenuItem<T> extends StatelessWidget with FItemMixin {
  const SettingsMenuItem({
    super.key,
    required this.title,
    required this.options,
    required this.label,
    required this.example,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final List<T> options;
  final String Function(T option) label;
  final String Function(BuildContext context, T option) example;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  // A selector with its choice ticked, not a menu of actions.
  // ignore: tracker_lints/raw_popover_menu
  Widget build(BuildContext context) => FPopoverMenu.tiles(
    style: const .delta(minWidth: 264, maxWidth: 300),
    menuAnchor: .topRight,
    childAnchor: .bottomRight,
    // Over the tab bar, as in AppMenu.
    overlayLocation: .rootOverlay,
    semanticsLabel: title,
    menuBuilder: (menuContext, controller, _) => [
      .group(
        children: [
          for (final option in options)
            .raw(
              selected: option == value,
              onPress: () {
                controller.hide();
                if (option != value) onChanged(option);
              },
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 24,
                    child: option == value
                        ? const Align(
                            alignment: Alignment.centerLeft,
                            child: Icon(FLucideIcons.check, size: 16),
                          )
                        : null,
                  ),
                  Expanded(
                    child: _titleAndValue(
                      menuContext,
                      label(option),
                      example(menuContext, option),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ],
    builder: (context, controller, _) => _valueRow(
      context,
      title: title,
      value: label(value),
      icon: FLucideIcons.chevronsUpDown,
      onPress: controller.toggle,
    ),
  );
}

/// How far row text sits inside its card; headings and notes line up with it.
const double _textInset = 14;

/// A name with its value at the other end, or under a name that leaves it no
/// room.
Widget _titleAndValue(BuildContext context, String title, String value) => Wrap(
  alignment: WrapAlignment.spaceBetween,
  crossAxisAlignment: WrapCrossAlignment.center,
  spacing: 12,
  children: <Widget>[
    _title(title),
    Text(value, style: TextStyle(color: context.theme.colors.mutedForeground)),
  ],
);

/// A row with its value and an [icon] on the title line, and the
/// description below at full width. FItem's own layout drops the value
/// when the description wraps.
FItem _valueRow(
  BuildContext context, {
  required String title,
  String? description,
  required String value,
  IconData icon = FLucideIcons.chevronRight,
  required VoidCallback onPress,
}) {
  final theme = context.theme;
  final muted = theme.colors.mutedForeground;
  return FItem.raw(
    onPress: onPress,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: _titleAndValue(context, title, value)),
            const SizedBox(width: 4),
            Icon(icon, color: muted, size: theme.typography.body.md.fontSize),
          ],
        ),
        if (description != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(description, style: _note(context)),
          ),
      ],
    ),
  );
}

/// A row's name, wrapped in full: FItem cuts it to one line otherwise.
Widget _title(String title) =>
    Text(title, softWrap: true, overflow: TextOverflow.visible);

/// A row's explanation, wrapped in full: FItem cuts it to one line otherwise.
TextStyle _note(BuildContext context) => context.theme.typography.body.xs
    .copyWith(color: context.theme.colors.mutedForeground, height: 1.35);
