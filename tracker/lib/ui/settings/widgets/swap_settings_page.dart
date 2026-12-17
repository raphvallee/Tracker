import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/domain/models/swap_style.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/segmented.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/settings/widgets/settings_list.dart';
import 'package:tracker/ui/settings/widgets/swap_preview.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';

/// A style in full: what its short segment stands for, and one line on the
/// Settings page.
String swapStyleLabel(SwapStyle style) => switch (style) {
  SwapStyle.menu => 'From the exercise menu',
  SwapStyle.sheet => 'With a swap button',
  SwapStyle.list => 'In the workout list',
};

/// What happens at [moment] with [style]; the preview shows how it looks.
String _note(SwapStyle style, SwapMoment moment) => switch ((style, moment)) {
  (SwapStyle.menu, SwapMoment.machine) =>
    "Swap it once, or say this gym does not have it, from the exercise's "
        'menu.',
  (SwapStyle.menu, SwapMoment.replacement) =>
    'A page lists what trains the same movement, what you do most first.',
  (SwapStyle.menu, SwapMoment.nextVisit) =>
    'The exercise stays in the workout, marked, until you replace it.',
  (SwapStyle.sheet, SwapMoment.machine) =>
    "The swap button is always in view, beside the exercise's name.",
  (SwapStyle.sheet, SwapMoment.replacement) =>
    'One sheet: why you swap, and what you do instead.',
  (SwapStyle.sheet, SwapMoment.nextVisit) =>
    'The day opens with the exercise replaced already. Starting accepts it.',
  (SwapStyle.list, SwapMoment.machine) =>
    'A card on the exercise keeps its setup and whether you can use it.',
  (SwapStyle.list, SwapMoment.replacement) =>
    'The exercise opens in the workout list, with what to do instead.',
  (SwapStyle.list, SwapMoment.nextVisit) =>
    'Picking a gym says what it lacks for the day. Each gym also has a '
        'checklist of what it has, in Settings, Gyms.',
};

final _styleSegments = <Segment<SwapStyle>>[
  for (final (style, label) in const [
    (SwapStyle.menu, 'Menu'),
    (SwapStyle.sheet, 'Swap button'),
    (SwapStyle.list, 'In the list'),
  ])
    Segment(style, label, semantics: swapStyleLabel(style)),
];

const _momentSegments = <Segment<SwapMoment>>[
  Segment(SwapMoment.machine, 'Exercise'),
  Segment(SwapMoment.replacement, 'Replacement'),
  Segment(SwapMoment.nextVisit, 'Next visit'),
];

/// How exercises are swapped in a workout, under the workout in small at
/// each moment it matters. The moment stays when the style changes, so the
/// styles compare side by side.
class SwapSettingsPage extends StatefulWidget {
  const SwapSettingsPage({super.key});

  @override
  State<SwapSettingsPage> createState() => _SwapSettingsPageState();
}

class _SwapSettingsPageState extends State<SwapSettingsPage> {
  SwapMoment _moment = SwapMoment.machine;
  String? _gymName;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final gyms = RepositoryScope.maybeOf(context)?.gyms.getAllSync();
    _gymName = startGymOf(gyms ?? const [], null)?.name;
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) => SettingsScaffold(
        title: 'Swapping exercises',
        sections: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SwapPreview(
                style: state.swapStyle,
                moment: _moment,
                gymName: _gymName ?? 'Iron Temple',
              ),
              const SizedBox(height: 10),
              Segmented<SwapMoment>(
                segments: _momentSegments,
                value: _moment,
                onChange: (moment) => setState(() => _moment = moment),
                height: 36,
              ),
            ],
          ),
          SettingsBlock(
            title: 'Style',
            footer: _note(state.swapStyle, _moment),
            child: Segmented<SwapStyle>(
              segments: _styleSegments,
              value: state.swapStyle,
              onChange: cubit.setSwapStyle,
            ),
          ),
        ],
      ),
    );
  }
}
