import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The wallet is optional, on every phone, and opened from You.
///
/// The row went missing in 1.1.0 and stayed missing for several releases
/// because nothing failed without it. Source-level, like
/// release_contract_test.dart.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('You has a Wallet row that opens Wallet', () {
    final you = read('lib/src/screens/you_screen.dart');
    expect(you, contains("label: 'Wallet'"));
    expect(you, contains('onTap: () => openWallet(context)'));
  });

  test('the row is not hidden on any kind of phone', () {
    final you = read('lib/src/screens/you_screen.dart');
    final row = you.substring(0, you.indexOf("label: 'Wallet'"));
    final lastRow = row.substring(row.lastIndexOf('SettingsRow('));
    expect(lastRow, isNot(contains('if (')));
    expect(you, isNot(contains('if (solanaPhone')));
  });

  test('Solana phones never start WalletConnect', () {
    final reown = read('lib/src/state/reown_wallet_service.dart');
    final check = reown.indexOf('if (await isSolanaMobileDevice())');
    expect(check, greaterThan(0));
    expect(check, lessThan(reown.indexOf('ReownAppKitModal(\n')));
    expect(read('lib/src/screens/wallet_screen.dart'),
        contains('if (await isSolanaMobileDevice()) return;'));
  });

  test('coming back from a wallet app does not open a route', () {
    expect(
      read('ios/Runner/Info.plist'),
      matches(RegExp(r'<key>FlutterDeepLinkingEnabled</key>\s*<false/>')),
    );
    expect(
      read('android/app/src/main/AndroidManifest.xml'),
      matches(RegExp(
          r'"flutter_deeplinking_enabled"\s*android:value="false"')),
    );
  });
}
