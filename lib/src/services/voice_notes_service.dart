/// Voice notes: what was said into a ring that has a mic, kept as files on
/// this phone with a row each in the vault.
///
/// The ring's SDK writes the WAV files, straight into [VoiceNotesService.folder],
/// so a note survives the app being closed the moment after it was spoken:
/// a finished file with no row is picked up by [recover] at the next launch.
library;

import 'dart:io';

import 'package:drift/drift.dart' show TableUpdate;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../data/db.dart';
import 'vyana_storage_service.dart';

/// Kept because the ring's button was held.
const String kVoiceNoteHold = 'hold';

/// Copied from the recordings the ring made by itself.
const String kVoiceNoteRing = 'ring';

final voiceNotesServiceProvider = Provider<VoiceNotesService>(
  (ref) => VoiceNotesService(ref.watch(databaseProvider)),
);

/// Every voice note, newest first.
final voiceNotesProvider = StreamProvider<List<VoiceNoteRow>>(
  (ref) => ref.watch(databaseProvider).watchVoiceNotes(),
);

class VoiceNotesService {
  VoiceNotesService(this._db, {Future<String> Function()? folder})
      : _folder = folder ?? _appFolder;

  final VyanaDatabase _db;
  final Future<String> Function() _folder;

  /// Beside the vault, which no other app can read.
  static Future<String> _appFolder() async {
    await VyanaStorageService.instance.ensureReady();
    return p.join(VyanaStorageService.instance.wellnessPath, 'voice_notes');
  }

  Future<String> folder() async {
    final path = await _folder();
    await Directory(path).create(recursive: true);
    return path;
  }

  Future<File> fileOf(VoiceNoteRow note) async =>
      File(p.join(await folder(), note.fileName));

  /// Keeps the audio at [path], which is already in [folder].
  ///
  /// The ring can hand over one of its recordings twice. The second copy is
  /// deleted, and `isNew` is false.
  Future<({VoiceNoteRow note, bool isNew})> add({
    required String path,
    required Duration duration,
    required DateTime recordedAt,
    required String source,
    String? ringRecordingId,
  }) async {
    final name = p.basename(path);
    if (ringRecordingId != null && ringRecordingId.isNotEmpty) {
      for (final note in await _db.allVoiceNotes()) {
        if (note.ringRecordingId != ringRecordingId) continue;
        if (!(await fileOf(note)).existsSync()) {
          await _db.deleteVoiceNote(note.id);
          break;
        }
        if (note.fileName != name) await _deleteFile(File(path));
        return (note: note, isNew: false);
      }
    }
    final id = 'vn${DateTime.now().microsecondsSinceEpoch}';
    await _db.insertVoiceNote(
      id: id,
      recordedAt: recordedAt,
      durationMs: duration.inMilliseconds,
      fileName: name,
      source: source,
      ringRecordingId: ringRecordingId == null || ringRecordingId.isEmpty
          ? null
          : ringRecordingId,
    );
    return (note: (await _db.voiceNote(id))!, isNew: true);
  }

  /// Every note with its sound still here.
  Future<List<VoiceNoteRow>> withAudio() async {
    final notes = await _db.allVoiceNotes();
    return [
      for (final note in notes)
        if ((await fileOf(note)).existsSync()) note,
    ];
  }

  Future<void> setTranscript(VoiceNoteRow note, String transcript) =>
      _db.setVoiceNoteTranscript(note.id, transcript);

  Future<void> delete(String id) async {
    final note = await _db.voiceNote(id);
    if (note == null) return;
    // The row first: a note without its sound is worse than a stray file,
    // and the stray is only stray if the app stops between these two lines.
    await _db.deleteVoiceNote(id);
    await _deleteFile(await fileOf(note));
  }

  /// Removes every audio file. The rows go with the rest of the ring's data.
  Future<void> clearFiles() async {
    final dir = Directory(await _folder());
    if (dir.existsSync()) await dir.delete(recursive: true);
  }

  /// Adds the finished recordings that have no note, and removes the
  /// unfinished ones. Only for when nothing is being recorded.
  Future<int> recover() async {
    final known = {
      for (final note in await _db.allVoiceNotes()) note.fileName,
    };
    var found = 0;
    for (final file in Directory(await folder()).listSync()) {
      if (file is! File) continue;
      final name = p.basename(file.path);
      if (name.endsWith('.part')) {
        await _deleteFile(file);
      } else if (name.endsWith('.wav') && !known.contains(name)) {
        final duration = wavDuration(await file.length());
        if (duration == Duration.zero) {
          await _deleteFile(file);
          continue;
        }
        await add(
          path: file.path,
          duration: duration,
          recordedAt: await file.lastModified(),
          source: name.startsWith('svara-ring') ? kVoiceNoteRing : kVoiceNoteHold,
        );
        found++;
      }
    }
    return found;
  }

  /// Removes the audio no note refers to, after the notes were replaced by a
  /// backup's.
  Future<void> removeUnknownFiles() async {
    final known = {
      for (final note in await _db.allVoiceNotes()) note.fileName,
    };
    for (final file in Directory(await folder()).listSync()) {
      if (file is File && !known.contains(p.basename(file.path))) {
        await _deleteFile(file);
      }
    }
    // A restore writes its rows by hand, which no watcher hears about.
    _db.notifyUpdates({TableUpdate.onTable(_db.voiceNotes)});
  }

  static Future<void> _deleteFile(File file) async {
    if (file.existsSync()) await file.delete();
  }
}

/// How long a WAV file of [bytes] plays: 16 kHz, one channel, 16 bits, after
/// a header of 44 bytes.
Duration wavDuration(int bytes) =>
    bytes <= 44 ? Duration.zero : Duration(milliseconds: (bytes - 44) ~/ 32);
