import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:tracker_lints/src/destructive.dart';
import 'package:tracker_lints/src/facts.dart';
import 'package:tracker_lints/src/shared_widgets.dart';
import 'package:tracker_lints/src/wording.dart';

/// What the analysis server loads (`plugins:` in tracker/analysis_options.yaml).
final plugin = TrackerLints();

class TrackerLints extends Plugin {
  @override
  String get name => 'tracker_lints';

  @override
  void register(PluginRegistry registry) {
    // Warning rules are on without being listed in analysis_options.yaml.
    [
      RawPopoverMenu(),
      RawDestructiveStyle(),
      DestructiveNotRed(),
      RawRetry(),
      RawDateDialog(),
      RawToast(),
      RawHaptic(),
      HandmadeDate(),
      HandmadeLength(),
      HandmadeVolume(),
      ExercisePickerTitle(),
      SentenceCase(),
    ].forEach(registry.registerWarningRule);
  }
}
