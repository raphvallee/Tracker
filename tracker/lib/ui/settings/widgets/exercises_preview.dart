import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercises_layout.dart';
import 'package:tracker/domain/services/exercise_library.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/exercises/widgets/library_open_tiles.dart';
import 'package:tracker/ui/exercises/widgets/library_rows.dart';
import 'package:tracker/ui/exercises/widgets/library_tiles.dart';
import 'package:tracker/ui/settings/widgets/preview_frame.dart';

/// The Exercises tab in small, in [layout]: the tab's own layouts over the
/// person's own [library]. Tiles that open show it: the first one opens
/// once the layout is there.
class ExercisesPreview extends StatefulWidget {
  const ExercisesPreview({
    super.key,
    required this.layout,
    required this.library,
  });

  final ExercisesLayout layout;

  /// Null while it is being read.
  final ValueListenable<ExerciseLibrary>? library;

  @override
  State<ExercisesPreview> createState() => _ExercisesPreviewState();
}

class _ExercisesPreviewState extends State<ExercisesPreview> {
  /// How far the tab's content sits inside the frame.
  static const double _inset = 14;

  /// The size everything is drawn at in a frame [width] wide: small, but on
  /// a phone never so small that a third column of tiles fits, since the tab
  /// itself shows two there.
  static double _zoomFor(double width) {
    const threeColumns = 3 * 160;
    if (width >= threeColumns) return 0.7;
    return math.max(0.7, width / (threeColumns - 1 + 2 * _inset));
  }

  /// Whether the first tile is open; it already is on a page opened with
  /// that layout picked.
  bool _open = true;
  Timer? _opening;

  @override
  void didUpdateWidget(ExercisesPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.layout == oldWidget.layout) return;
    _opening?.cancel();
    _open = Motion.reduced(context);
    if (_open || widget.layout != ExercisesLayout.openTiles) return;
    _opening = Timer(Motion.state, () => setState(() => _open = true));
  }

  @override
  void dispose() {
    _opening?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Leaves room for the layouts to pick from under it on a small phone.
    final height = (MediaQuery.sizeOf(context).height / 2).clamp(300.0, 400.0);
    return LayoutBuilder(
      builder: (context, constraints) =>
          _frame(context, _zoomFor(constraints.maxWidth), height),
    );
  }

  Widget _frame(BuildContext context, double zoom, double height) {
    final library = widget.library;
    return PreviewFrame(
      label: 'The Exercises tab in this layout',
      zoom: zoom,
      height: height / zoom,
      color: context.theme.colors.background,
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.state),
        switchInCurve: const Interval(0.3, 1, curve: Curves.easeOut),
        switchOutCurve: const Interval(0.7, 1),
        child: library == null
            ? const SizedBox.expand()
            : SizedBox.expand(
                key: ValueKey(widget.layout),
                child: library.value.isEmpty ? _empty(context) : _tab(library),
              ),
      ),
    );
  }

  /// The top of the tab; what does not fit is cut off.
  Widget _tab(ValueListenable<ExerciseLibrary> library) =>
      SingleChildScrollView(
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(_inset, _inset, _inset, 0),
        child: MaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              FTextField(
                hint: 'Search ${library.value.exercises.length} exercises',
                prefixBuilder: (context, style, variants) =>
                    FTextField.prefixIconBuilder(
                      context,
                      style,
                      variants,
                      const Icon(FLucideIcons.search),
                    ),
              ),
              switch (widget.layout) {
                ExercisesLayout.rows => LibraryRows(source: library),
                ExercisesLayout.tiles => LibraryTiles(source: library),
                ExercisesLayout.openTiles => LibraryOpenTiles(
                  source: library,
                  firstOpen: _open,
                ),
              },
            ],
          ),
        ),
      );

  Widget _empty(BuildContext context) => Center(
    child: Text(
      'No exercises in the library yet',
      style: context.theme.typography.body.md.copyWith(
        color: context.theme.colors.mutedForeground,
      ),
    ),
  );
}
