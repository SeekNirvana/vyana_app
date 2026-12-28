import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/services/voice_notes_service.dart';
import 'package:vyana/src/theme/app_theme.dart';

/// What a ring recorded by itself can be sound from a bedroom. The screen may
/// count it, and nothing more, until the person asks.
class _Voice extends ChangeNotifier implements RingVoiceController {
  _Voice({this.count = 0});

  int count;
  bool recording = false;
  bool inReach = true;
  final log = <String>[];

  void now({int? count, bool? recording}) {
    this.count = count ?? this.count;
    this.recording = recording ?? this.recording;
    notifyListeners();
  }

  @override
  bool get keepsRecordings => true;
  @override
  bool get canReachRecordings => inReach;
  @override
  bool get isRingRecording => recording;
  @override
  int? get recordingsOnRing => count;
  @override
  bool get isMovingRecordings => false;
  @override
  bool get usesPhoneMic => true;
  @override
  bool get hasMic => false;
  @override
  Future<void> loadRecordings() async => log.add('count');
  @override
  Future<void> copyOldest() async => log.add('copy');
  @override
  Future<void> moveAll() async => log.add('move');
  @override
  Future<void> stopRingRecording() async => log.add('stop');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> open(WidgetTester tester, _Voice voice) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ringVoiceProvider.overrideWith((ref) => voice),
        voiceNotesProvider
            .overrideWith((ref) => Stream.value(const <VoiceNoteRow>[])),
      ],
      child: MaterialApp(
        theme: VyanaTheme.dark(),
        home: const VoiceNotesScreen(),
      ),
    ));
    await tester.pump();
  }

  testWidgets('opening the screen only counts', (tester) async {
    final voice = _Voice(count: 2);
    await open(tester, voice);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('2 recordings on your ring.'), findsOneWidget);
    expect(voice.log.toSet(), {'count'});
    expect(voice.log.length, greaterThan(1));
    await tester.pumpWidget(const SizedBox());
    final asked = voice.log.length;
    await tester.pump(const Duration(seconds: 10));
    expect(voice.log, hasLength(asked));
  });

  testWidgets('a recording under way shows, with a way to stop it',
      (tester) async {
    final voice = _Voice();
    await open(tester, voice);
    expect(find.text('No recordings on your ring.'), findsOneWidget);
    expect(find.text('Stop recording'), findsNothing);
    voice.now(recording: true);
    await tester.pump();
    expect(find.text('Your ring is recording.'), findsOneWidget);
    expect(find.textContaining('Move'), findsNothing);
    expect(find.textContaining('Copy'), findsNothing);
    await tester.tap(find.text('Stop recording'));
    expect(voice.log, contains('stop'));
    voice.now(count: 1, recording: false);
    await tester.pump();
    expect(find.text('Copy, keep on ring'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('moving, which deletes from the ring, asks first',
      (tester) async {
    final voice = _Voice(count: 1);
    await open(tester, voice);
    await tester.tap(find.text('Move to phone'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(voice.log, isNot(contains('move')));
    expect(find.textContaining('deleted from the ring'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a ring out of reach offers nothing', (tester) async {
    final voice = _Voice(count: 1)..inReach = false;
    await open(tester, voice);
    expect(
      find.text('Connect your ring to see its recordings.'),
      findsOneWidget,
    );
    expect(find.textContaining('Move'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
