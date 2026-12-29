import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/services/saved_state.dart';

void main() {
  test('saved state damaged by a power cut is put aside, not fatal', () async {
    final folder = Directory.systemTemp.createTempSync('saved_state');
    addTearDown(() => folder.deleteSync(recursive: true));
    final first = await openSavedState(folder.path);
    await first.write('SettingsCubit', {'v': 1, 'text': 'x' * 300});
    await first.close();
    final box = File('${folder.path}/hydrated_box.hive');
    final zeros = List.filled(box.lengthSync(), 0);
    box.writeAsBytesSync(zeros);

    final storage = await openSavedState(folder.path);
    expect(storage.read('SettingsCubit'), isNull);
    await storage.write('SettingsCubit', {'v': 2});
    await storage.close();
    expect(File('${folder.path}/hydrated_box.broken').readAsBytesSync(), zeros);

    final again = await openSavedState(folder.path);
    expect(again.read('SettingsCubit'), {'v': 2});
    await again.close();
  });

  test('damage to one record leaves the ones after it', () async {
    final folder = Directory.systemTemp.createTempSync('saved_state');
    addTearDown(() => folder.deleteSync(recursive: true));
    final box = File('${folder.path}/hydrated_box.hive');
    final first = await openSavedState(folder.path);
    await first.write('SettingsCubit', {'v': 1});
    final settingsEnd = box.lengthSync();
    await first.write('SplitDraftsCubit', {'text': 'x' * 300});
    await first.write('WorkoutCubit', {'sets': 12});
    await first.close();
    final whole = box.readAsBytesSync();

    // In the text of the second record, then in its length.
    for (final at in [settingsEnd + 100, settingsEnd + 1]) {
      final damaged = [...whole]..[at] ^= 0xff;
      box.writeAsBytesSync(damaged);
      final storage = await openSavedState(folder.path);
      expect(storage.read('SettingsCubit'), {'v': 1});
      expect(storage.read('SplitDraftsCubit'), isNull);
      expect(storage.read('WorkoutCubit'), {'sets': 12});
      await storage.close();
      expect(
        File('${folder.path}/hydrated_box.broken').readAsBytesSync(),
        damaged,
      );
    }
  });
}
