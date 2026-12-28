import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/data/demo/demo_state.dart';
import 'package:vmipl_protrack/features/auth/vmi_login_screen.dart';

void main() {
  group('Employee ID zero-padded default PIN rules', () {
    test('zero-pads short numeric codes and keeps last 4 digits for longer codes', () {
      expect(DemoAppNotifier.defaultPinForEmployeeCode('3'), '0003');
      expect(DemoAppNotifier.defaultPinForEmployeeCode('870'), '0870');
      expect(DemoAppNotifier.defaultPinForEmployeeCode('001'), '0001');
      expect(DemoAppNotifier.defaultPinForEmployeeCode('42'), '0042');
      expect(DemoAppNotifier.defaultPinForEmployeeCode('1234'), '1234');
      expect(DemoAppNotifier.defaultPinForEmployeeCode('12345'), '2345');
      expect(DemoAppNotifier.defaultPinForEmployeeCode('EMP-7'), '0007');
      expect(DemoAppNotifier.defaultPinForEmployeeCode('00101'), '0101');
      expect(DemoAppNotifier.defaultPinForEmployeeCode('ABC'), isNull);
    });

    test('login accepts default Employee ID PIN until changed, then strictly enforces custom PIN', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(demoAppProvider.notifier);

      // 00101 -> default PIN 0101
      expect(notifier.loginEmployee('00101', '0101'), isTrue);
      notifier.logoutEmployee();

      // Reject wrong PIN
      expect(notifier.loginEmployee('00101', '9999'), isFalse);

      // Self-service change using default PIN as current PIN
      expect(
        notifier.changeEmployeePinDemo(
          employeeCode: '00101',
          currentPin: '0101',
          newPin: '0101',
        ),
        contains('different'),
      );
      expect(
        notifier.changeEmployeePinDemo(
          employeeCode: '00101',
          currentPin: '9999',
          newPin: '5678',
        ),
        contains('incorrect'),
      );
      expect(
        notifier.changeEmployeePinDemo(
          employeeCode: '00101',
          currentPin: '0101',
          newPin: '5678',
        ),
        isNull,
      );

      // Old default PIN AND legacy 1234 must no longer work after custom PIN is set!
      expect(notifier.loginEmployee('00101', '0101'), isFalse);
      expect(notifier.loginEmployee('00101', '1234'), isFalse);
      // New custom PIN works!
      expect(notifier.loginEmployee('00101', '5678'), isTrue);
    });
  });

  group('Employee Login Reset PIN UI', () {
    testWidgets('shows Reset PIN? link and opens Reset Employee PIN modal cleanly', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: VmiUnifiedLoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reset PIN?'), findsOneWidget);
      await tester.tap(find.text('Reset PIN?'));
      await tester.pumpAndSettle();

      expect(find.text('Reset Employee PIN'), findsOneWidget);
      expect(find.text('Update PIN'), findsOneWidget);
      expect(find.textContaining('ID 3 → 0003'), findsOneWidget);
      expect(find.textContaining('ID 870 → 0870'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
