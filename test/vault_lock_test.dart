import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> openPrivate(WidgetTester tester) async {
  await tester.tap(inNavBar('Private'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('first use creates a PIN and unlocks the vault', (tester) async {
    final app = await pumpApp(tester);
    await openPrivate(tester);

    await tester.tap(find.text('Set PIN'));
    await tester.pumpAndSettle();
    await enterPin(tester, '1357');
    expect(find.text('Confirm your PIN'), findsOneWidget);
    await enterPin(tester, '1357');

    expect(find.text('Add files'), findsOneWidget);
    expect(app.vault.pin, '1357');
    expect(app.vault.secure, isTrue, reason: 'screenshots blocked');
  });

  testWidgets('mismatched confirmation starts over', (tester) async {
    final app = await pumpApp(tester);
    await openPrivate(tester);

    await tester.tap(find.text('Set PIN'));
    await tester.pumpAndSettle();
    await enterPin(tester, '1357');
    await enterPin(tester, '2468');

    expect(find.text("PINs didn't match. Enter a new PIN."), findsOneWidget);
    expect(find.text('Create a PIN'), findsOneWidget);
    expect(app.vault.pin, isNull);
  });

  testWidgets('locked vault rejects a wrong PIN and opens with the right one', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      vault: FakeVaultLockService()..pin = '8642',
    );
    await openPrivate(tester);
    expect(find.text('Enter your PIN'), findsOneWidget);

    await enterPin(tester, '1111');
    expect(find.text('Wrong PIN. Try again.'), findsOneWidget);
    expect(find.text('Add files'), findsNothing);

    await enterPin(tester, '8642');
    expect(find.text('Add files'), findsOneWidget);
    expect(app.vault.secure, isTrue);
  });

  testWidgets('leaving the Private tab locks the vault', (tester) async {
    final app = await pumpApp(
      tester,
      vault: FakeVaultLockService()..pin = '8642',
    );
    await openPrivate(tester);
    await enterPin(tester, '8642');
    expect(find.text('Add files'), findsOneWidget);

    await tester.tap(inNavBar('Home'));
    await tester.pumpAndSettle();
    await openPrivate(tester);

    expect(find.text('Enter your PIN'), findsOneWidget);
    expect(app.vault.secure, isFalse);
  });

  testWidgets('fingerprint button unlocks the vault', (tester) async {
    final app = await pumpApp(
      tester,
      vault: FakeVaultLockService()
        ..pin = '8642'
        ..bioAvailable = true,
    );
    await openPrivate(tester);
    await enterPin(tester, '8642');

    // Enable fingerprint from the vault's security sheet.
    await tester.tap(find.text('Security'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlock with fingerprint'));
    await tester.pumpAndSettle();
    expect(app.vault.bioEnabled, isTrue);
    await tester.tapAt(const Offset(200, 40)); // close the sheet
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Lock vault'));
    await tester.pumpAndSettle();
    // The locked screen tries the fingerprint automatically.
    expect(find.text('Add files'), findsOneWidget);
  });

  testWidgets('forgot PIN resets the vault after confirmation', (tester) async {
    final app = await pumpApp(
      tester,
      vault: FakeVaultLockService()..pin = '8642',
    );
    await openPrivate(tester);

    await tester.tap(find.text('Forgot PIN?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Erase and reset'));
    await tester.pumpAndSettle();

    expect(app.vault.pin, isNull);
    expect(find.text('Protect your Private Vault'), findsOneWidget);
  });
}
