import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Item 139: new numbers mid-conversation start a fresh session, so Nova
/// never holds two DATA blocks that both say "last night".
void main() {
  test('a DATA change with turns held rebuilds the session', () {
    final source = File('lib/src/services/guide_runtime_service.dart')
        .readAsStringSync();
    expect(
      source,
      contains('sendData && _sentDataKey != null && _turns.isNotEmpty'),
    );
    expect(source, contains('(newDataMidConversation ||'));
  });
}
