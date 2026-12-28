import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/services/auto_backup.dart';
import 'package:vyana/src/services/backup_file.dart';
import 'package:vyana/src/services/backup_service.dart';
import 'package:vyana/src/services/voice_notes_service.dart';

/// v1.2.1: the weekly backup and a restore, with a recording, as the app runs
/// them. What they leave behind matters as much as what they bring back.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late VyanaDatabase db;
  late BackupService service;
  late VoiceNotesService notes;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('vyana_restore_test');
    for (final channel in const [
      'plugins.flutter.io/path_provider',
      'plugins.flutter.io/path_provider_macos',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              MethodChannel(channel), (_) async => temp.path);
    }
  });
  tearDownAll(() => temp.delete(recursive: true));

  setUp(() {
    db = VyanaDatabase(NativeDatabase.memory());
    service = BackupService(db);
    notes = VoiceNotesService(db);
  });
  tearDown(() => db.close());

  List<String> leftBehind() => [
        for (final entry in temp.listSync())
          if (p.basename(entry.path).startsWith('vyana_backup'))
            p.basename(entry.path),
      ];

  test('a weekly backup brings a recording back', () async {
    final folder = Directory(p.join(temp.path, 'chosen'))..createSync();
    SharedPreferences.setMockInitialValues({
      kAutoBackupEnabledKey: true,
      kAutoBackupFolderKey: folder.path,
    });
    FlutterSecureStorage.setMockInitialValues({kAutoBackupPassphraseKey: 'pw'});
    final sound = Uint8List.fromList(List.generate(700000, (i) => i % 251));
    final source = File(p.join(await notes.folder(), 'svara-ring-1.wav'))
      ..writeAsBytesSync(sound);
    await notes.add(
      path: source.path,
      duration: const Duration(seconds: 21),
      recordedAt: DateTime(2026, 12, 27, 18, 54),
      source: kVoiceNoteRing,
    );

    expect(await service.runAutoBackupIfDue(appVersion: '1.2.1'), isTrue);
    expect((await service.autoBackupStatus()).lastError, isNull);
    final made = File(folder.listSync().single.path);
    expect(leftBehind(), isEmpty);

    await db.clearRingRecordedData();
    await notes.clearFiles();
    expect(await db.allVoiceNotes(), isEmpty);

    await expectLater(
      service.restoreFrom(
        file: made,
        passphrase: 'not it',
        askSameRing: () async => true,
      ),
      throwsA(isA<BackupException>()),
    );
    expect(leftBehind(), isEmpty);

    final report = await service.restoreFrom(
      file: made,
      passphrase: 'pw',
      askSameRing: () async => true,
    );
    expect(report, isNotNull);
    final note = (await db.allVoiceNotes()).single;
    expect((await notes.fileOf(note)).readAsBytesSync(), sound);
    expect(leftBehind(), isEmpty);
    expect(made.existsSync(), isTrue);

    // One at a time: a second would write into the first one's folder.
    final first = service.restoreFrom(
      file: made,
      passphrase: 'pw',
      askSameRing: () async => true,
    );
    expect(service.working.value, isTrue);
    final second = await service.backUpNow(passphrase: 'pw', appVersion: '1');
    expect(second.outcome, BackupOutcome.failed);
    expect(second.message, kBackupBusy);
    await expectLater(
      service.restoreFrom(
        file: made,
        passphrase: 'pw',
        askSameRing: () async => true,
      ),
      throwsA(isA<BackupBusyException>()),
    );
    expect(await first, isNotNull);
    expect(service.working.value, isFalse);
    expect(await db.allVoiceNotes(), hasLength(1));
  });

  test('what a killed restore left is gone after the next start', () async {
    SharedPreferences.setMockInitialValues({});
    File(p.join(temp.path, 'vyana_backup_work', '0'))
      ..createSync(recursive: true)
      ..writeAsStringSync('no longer encrypted');
    expect(await service.runAutoBackupIfDue(appVersion: '1.2.1'), isFalse);
    expect(leftBehind(), isEmpty);
  });
}
