import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/src/widgets/primitives.dart';

/// Item 134: Nova speaks a reply only once it is fully written.
void main() {
  test('a finished reply is cut into sentences for the voice', () {
    expect(
      splitSpokenSentences('You slept 7 h. That is fine!  Want tips?\nOk'),
      ['You slept 7 h.', 'That is fine!', 'Want tips?', 'Ok'],
    );
    expect(splitSpokenSentences('   '), isEmpty);
  });

  test('nothing is queued for the voice while the reply is streaming', () {
    final source =
        File('lib/src/screens/guides_screen.dart').readAsStringSync();
    final stream = source.indexOf('runtime.streamResponse(');
    final loopEnd = source.indexOf('// Item 134: speak only once', stream);
    expect(stream, greaterThan(0));
    expect(loopEnd, greaterThan(stream));
    expect(source.substring(stream, loopEnd), isNot(contains('queueSpeak')));
  });
}
