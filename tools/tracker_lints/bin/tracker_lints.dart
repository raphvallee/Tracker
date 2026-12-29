import 'dart:convert';
import 'dart:io';

import 'package:analyzer/src/dart/analysis/byte_store.dart';
import 'package:analyzer/src/dart/analysis/single_file_byte_store.dart';
import 'package:path/path.dart' as p;
import 'package:tracker_lints/src/runner.dart';

/// Checks the app in the folder [args] names against its own rules.
///
/// Prints one line per finding and exits with 1 when there is one. check.ps1
/// runs this compiled: from source, the analyzer in it takes several times longer.
void main(List<String> args) async {
  final app = p.normalize(p.absolute(args.single));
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
    sdk: _dartSdk(app),
    cache: MemoryCachingByteStore(cache, 128 << 20),
  );
  cache.close();
  for (final (:path, :line, :column, :diagnostic) in findings) {
    final fix = diagnostic.correctionMessage;
    stdout.writeln(
      '${p.relative(path, from: app)}:$line:$column '
      'tracker_lints/${diagnostic.diagnosticCode.lowerCaseName} - '
      '${diagnostic.message}${fix == null ? '' : ' $fix'}',
    );
  }
  stdout.writeln(switch (findings.length) {
    0 => 'No issues found!',
    1 => '1 issue found.',
    final count => '$count issues found.',
  });
  exit(findings.isEmpty ? 0 : 1);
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
