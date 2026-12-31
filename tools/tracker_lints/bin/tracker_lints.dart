import 'dart:convert';
import 'dart:io';

import 'package:analyzer/src/dart/analysis/byte_store.dart';
import 'package:analyzer/src/dart/analysis/single_file_byte_store.dart';
import 'package:path/path.dart' as p;
import 'package:tracker_lints/src/runner.dart';
import 'package:tracker_lints/src/severity.dart';

/// Checks the app in the folder [args] names against its own rules.
///
/// Prints one line per finding and exits with 1 when one is an error, with 2
/// when it could not check. check.ps1 runs this compiled: from source, the
/// analyzer in it takes several times longer.
void main(List<String> args) async {
  final app = p.normalize(p.absolute(args.single));
  final hig = _higSeverities(app);
  // Shared by every worktree: an entry is found by the content it is about.
  final folder = Directory(
    p.join(Directory.systemTemp.path, 'tracker_lints_cache'),
  )..createSync();
  final cache = SingleFileByteStore.inDirectory(
    folder.path,
    filePageCountLog2: 19,
    tableSlotCountLog2: 16,
    bufferPoolCapacityLog2: 10,
    maxPendingValueBytes: 32 << 20,
    maxPendingEntryCount: 4096,
  );
  final findings = await checkFolder(
    p.join(app, 'lib'),
    hig: hig,
    sdk: _dartSdk(app),
    cache: MemoryCachingByteStore(cache, 128 << 20),
  );
  cache.close();
  for (final (:path, :line, :column, :rule, :severity, :diagnostic)
      in findings) {
    final fix = diagnostic.correctionMessage;
    stdout.writeln(
      '${p.relative(path, from: app).replaceAll(r'\', '/')}:$line:$column '
      '${severity.name} $rule - '
      '${diagnostic.message}${fix == null ? '' : ' $fix'}',
    );
  }
  final errors = findings.where((f) => f.severity == Severity.error).length;
  stdout.writeln('$errors errors, ${findings.length - errors} warnings.');
  await stdout.flush();
  exit(errors == 0 ? 0 : 1);
}

/// Read on every run, from beside the app: compiled in, a change to it would
/// not take effect until the program is compiled again.
Map<String, Severity> _higSeverities(String app) {
  final file = File(
    p.join(p.dirname(app), 'tools', 'tracker_lints', 'hig.yaml'),
  );
  try {
    return parseSeverities(
      file.readAsStringSync(),
      rules: {for (final rule in higRules()) rule.name, ...renderedHigRules},
    );
  } on FileSystemException catch (error) {
    stderr.writeln('${file.path} could not be read: ${error.message}');
  } on FormatException catch (error) {
    stderr.writeln('${file.path} is not valid:\n${error.message}');
  }
  exit(2);
}

/// The Dart of the Flutter that resolved the packages of [app]. A compiled
/// program has no SDK of its own.
String _dartSdk(String app) {
  final config = File(p.join(app, '.dart_tool', 'package_config.json'));
  if (!config.existsSync()) {
    stderr.writeln('Run fvm flutter pub get in $app first.');
    exit(2);
  }
  final json = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
  final flutter = Uri.parse(json['flutterRoot']! as String).toFilePath();
  return p.join(flutter, 'bin', 'cache', 'dart-sdk');
}
