/// The phone's mic, for a ring that says when it is held and sends no sound.
library;

import 'package:record/record.dart';

import 'audio_route_service.dart';

abstract class HoldRecorder {
  /// Whether the mic may be used now, without asking.
  Future<bool> isAllowed();

  /// Asks the person. True when they allow it.
  Future<bool> ask();

  /// Records into [path] as a WAV file, until [stop].
  Future<void> start(String path);

  Future<void> stop();

  Future<void> dispose();
}

/// Records the way the ring's own sound arrives: 16 kHz, mono, 16-bit.
class PhoneHoldRecorder implements HoldRecorder {
  // Made on the first hold: most rings never need it.
  late final AudioRecorder _recorder = AudioRecorder();
  bool _isMade = false;

  AudioRecorder get _mic {
    _isMade = true;
    return _recorder;
  }

  @override
  Future<bool> isAllowed() => _mic.hasPermission(request: false);

  @override
  Future<bool> ask() => _mic.hasPermission();

  @override
  Future<void> start(String path) async {
    await AudioRouteService.instance.prepareRecording();
    await _mic.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: path,
    );
  }

  @override
  Future<void> stop() async {
    await _mic.stop();
  }

  @override
  Future<void> dispose() async {
    if (_isMade) await _recorder.dispose();
  }
}
