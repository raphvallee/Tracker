// The analyzer has no public way to run a rule outside its server.
// ignore_for_file: implementation_imports

import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/session.dart';
import 'package:analyzer/diagnostic/diagnostic.dart' show Diagnostic;
import 'package:analyzer/error/listener.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:analyzer/src/analysis_rule/rule_context.dart';
import 'package:analyzer/src/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/src/dart/analysis/byte_store.dart';
import 'package:analyzer/src/ignore_comments/ignore_info.dart';
import 'package:analyzer/src/lint/linter_visitor.dart';
import 'package:tracker_lints/src/destructive.dart';
import 'package:tracker_lints/src/facts.dart';
import 'package:tracker_lints/src/hig/controls.dart';
import 'package:tracker_lints/src/hig/hig_rule.dart';
import 'package:tracker_lints/src/hig/looks.dart';
import 'package:tracker_lints/src/hig/motion.dart';
import 'package:tracker_lints/src/hig/words.dart';
import 'package:tracker_lints/src/severity.dart';
import 'package:tracker_lints/src/shared_widgets.dart';
import 'package:tracker_lints/src/ui_rule.dart';
import 'package:tracker_lints/src/wording.dart';

/// Every rule of the app. One that is not listed here does not run.
List<UiRule> allRules() => [
  RawPopoverMenu(),
  RawButton(),
  RawIcon(),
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
];

/// Every rule from Apple's Human Interface Guidelines that is read from the
/// code. `hig.yaml` says which of them run.
List<HigRule> higRules() => [
  SmallText(),
  LightFontWeight(),
  HardcodedColor(),
  TooManySegments(),
  TooManyTabs(),
  IgnoresReducedMotion(),
  LongTitle(),
  VagueButton(),
  ButtonPunctuation(),
  UnclearWording(),
  VanishingAction(),
];

/// The ones that need the drawn page. tracker/testing/hig_checks.dart has them.
const renderedHigRules = {
  'rendered_contrast',
  'rendered_overflow',
  'rendered_small_text',
  'rendered_tap_target',
  'rendered_unnamed_control',
};

/// A place in the app that breaks a rule, named as an ignore comment names it.
typedef Finding = ({
  String path,
  int line,
  int column,
  String rule,
  Severity severity,
  Diagnostic diagnostic,
});

/// Runs [allRules], and [higRules] as [hig] says, over the Dart files under
/// [folder].
///
/// [cache] keeps what the analyzer worked out about Flutter, the packages and
/// the app. The analysis server gives a plugin none, so as a plugin these rules
/// worked all of it out again on every `flutter analyze`: 30 s instead of 3.
Future<List<Finding>> checkFolder(
  String folder, {
  required Map<String, Severity> hig,
  required String sdk,
  required ByteStore cache,
}) async {
  final contexts = AnalysisContextCollectionImpl(
    includedPaths: [folder],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    byteStore: cache,
    sdkPath: sdk,
    // The analyzer's own warnings are `flutter analyze`'s job.
    configureAnalysisOptionsBuilder: ({required analysisOptionsBuilder}) =>
        analysisOptionsBuilder
          ..warning = false
          ..lint = false,
    withFineDependencies: true,
  );
  final findings = <Finding>[];
  var checked = 0;
  for (final context in contexts.contexts) {
    for (final path in context.contextRoot.analyzedFiles()) {
      if (!path.endsWith('.dart')) continue;
      findings.addAll(await _checkFile(context.currentSession, path, hig));
      checked++;
    }
  }
  if (checked == 0) throw StateError('No Dart files in $folder');
  await contexts.dispose();
  return findings;
}

Future<List<Finding>> _checkFile(
  AnalysisSession session,
  String path,
  Map<String, Severity> hig,
) async {
  final result = await session.getResolvedUnit(path);
  if (result is! ResolvedUnitResult) {
    throw StateError('$path could not be analyzed: ${result.runtimeType}');
  }
  final listener = RecordingDiagnosticListener();
  final reporter = DiagnosticReporter(listener, result.libraryFragment.source);
  final unit = RuleContextUnit(
    file: result.file,
    content: result.content,
    diagnosticReporter: reporter,
    unit: result.unit,
  );
  final context = RuleContextWithResolvedResults(
    [unit],
    unit,
    result.typeProvider,
    result.typeSystem,
    null,
  )..currentUnit = unit;
  final registry = RuleVisitorRegistryImpl(enableTiming: false);
  final rules = {
    for (final rule in [
      ...allRules(),
      for (final rule in higRules())
        if (hig[rule.name] != Severity.off) rule,
    ])
      rule.name: rule,
  };
  for (final rule in rules.values) {
    rule
      ..reporter = reporter
      ..registerNodeProcessors(registry, context);
  }
  result.unit.accept(
    AnalysisRuleVisitor(registry, shouldPropagateExceptions: true),
  );

  final ignores = IgnoreInfo.forDart(result.unit, result.content);
  final findings = <Finding>[];
  for (final diagnostic in listener.diagnostics) {
    final rule = rules[diagnostic.diagnosticCode.lowerCaseName]!;
    if (ignores.ignored(diagnostic, pluginName: rule.group)) continue;
    final place = result.lineInfo.getLocation(diagnostic.offset);
    findings.add((
      path: path,
      line: place.lineNumber,
      column: place.columnNumber,
      rule: '${rule.group}/${rule.name}',
      severity: hig[rule.name] ?? Severity.error,
      diagnostic: diagnostic,
    ));
  }
  return findings;
}
