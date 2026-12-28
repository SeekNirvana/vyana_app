import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/src/services/file_exchange_service.dart';

/// Item 108 — the weekly backup's folder, reached the way each platform
/// allows.
void main() {
  test('off a phone, a folder is a path and works as one', () async {
    final dir = await Directory.systemTemp.createTemp('vyana_weekly');
    addTearDown(() => dir.delete(recursive: true));
    final folder = BackupFolder(dir.path);
    expect(await folder.reachable(), isTrue);
    final made = await Directory.systemTemp.createTemp('vyana_made');
    addTearDown(() => made.delete(recursive: true));
    final backup = File('${made.path}/b')..writeAsBytesSync([1, 2, 3]);
    await folder.write('a.vyana', backup);
    expect(await folder.list(), ['a.vyana']);
    expect(File('${dir.path}/a.vyana').readAsBytesSync(), [1, 2, 3]);
    await folder.delete('a.vyana');
    expect(await folder.list(), isEmpty);
  });

  test('Android and iPhone keep a permission, not a path', () {
    final kotlin = File(
      'android/app/src/main/kotlin/com/seeknirvana/vyana/BackupFolderHandler.kt',
    ).readAsStringSync();
    expect(kotlin, contains('takePersistableUriPermission'));
    expect(kotlin, contains('ACTION_OPEN_DOCUMENT_TREE'));
    final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(swift, contains('bookmarkData('));
    expect(swift, contains('startAccessingSecurityScopedResource'));
  });

  test('Android runs the weekly check on the service heartbeat', () {
    final shell = File('lib/src/shell/vyana_shell.dart').readAsStringSync();
    expect(shell, contains('addTaskDataCallback(_onServiceTick)'));
  });
}
