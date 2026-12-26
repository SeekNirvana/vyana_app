import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs each test of a file in a folder of its own. Off a phone the sync log
/// goes to the current folder, which is otherwise this repository.
void runInTempFolder() {
  late Directory before;
  late Directory temp;
  setUp(() {
    before = Directory.current;
    temp = Directory.systemTemp.createTempSync('vyana_test');
    Directory.current = temp;
  });
  tearDown(() {
    Directory.current = before;
    temp.deleteSync(recursive: true);
  });
}
