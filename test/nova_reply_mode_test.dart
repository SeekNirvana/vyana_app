import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/data/db.dart';

/// Item 128 — typed messages get typed replies; spoken get spoken.
void main() {
  test('the default follows how the message was sent', () {
    expect(novaSpeaksReply(spoken: false), isFalse);
    expect(novaSpeaksReply(spoken: true), isTrue);
  });

  test('the speaker icon overrides either way', () {
    expect(novaSpeaksReply(spoken: false, override: true), isTrue);
    expect(novaSpeaksReply(spoken: true, override: false), isFalse);
  });

  group('in a conversation', () {
    late VyanaDatabase db;
    late ChatHistoryController history;

    setUp(() {
      db = VyanaDatabase(NativeDatabase.memory());
      history = ChatHistoryController(db)
        ..resume(personaId: 'nova', starter: 'Hi');
    });
    tearDown(() => db.close());

    test('typing, the icon turns voice on', () {
      history.noteInput(spoken: false);
      expect(history.repliesAloud, isFalse);
      history.toggleVoice();
      expect(history.repliesAloud, isTrue);
      // It holds while you keep typing.
      history.noteInput(spoken: false);
      expect(history.repliesAloud, isTrue);
    });

    test('item 135: a tap lasts until you switch how you send', () {
      history.noteInput(spoken: true);
      expect(history.repliesAloud, isTrue); // speak → green
      history.toggleVoice();
      expect(history.repliesAloud, isFalse); // tap → grey
      history.noteInput(spoken: true);
      expect(history.repliesAloud, isTrue); // speak again → green
      history.noteInput(spoken: false);
      expect(history.repliesAloud, isFalse); // type → grey
      history.toggleVoice();
      history.noteInput(spoken: true);
      history.noteInput(spoken: false);
      expect(history.repliesAloud, isFalse,
          reason: 'switching back to typing drops the earlier tap');
    });

    test('speaking, the icon turns voice off', () {
      history.noteInput(spoken: true);
      expect(history.repliesAloud, isTrue);
      history.toggleVoice();
      expect(history.repliesAloud, isFalse);
    });

    test('item 140: the forgetting note shows once, until a new conversation',
        () {
      expect(history.forgetNoticeIndex, isNull);
      history.noteMadeRoom(7);
      history.noteMadeRoom(11);
      expect(history.forgetNoticeIndex, 7, reason: 'once per conversation');
      history.resume(personaId: 'other', starter: 'Hi');
      expect(history.forgetNoticeIndex, isNull);
    });

    test('a new conversation starts from the default again', () {
      history
        ..noteInput(spoken: false)
        ..toggleVoice();
      history.resume(personaId: 'other', starter: 'Hi');
      expect(history.voiceOverride, isNull);
      expect(history.repliesAloud, isFalse);
    });
  });
}
