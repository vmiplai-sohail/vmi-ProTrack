import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/app.dart';
import 'package:vmipl_protrack/core/localization/app_strings.dart';
import 'package:vmipl_protrack/core/router/app_router.dart';
import 'package:vmipl_protrack/data/demo/demo_state.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';

void main() {
  testWidgets('TEST 42: Unified split-screen Employee Login renders on desktop without errors',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: VmiplProTrackApp()));
    await tester.pumpAndSettle();

    expect(find.text('VMI ProTrack'), findsWidgets);
    expect(find.text('Vijaya Manohar Industries Pvt. Ltd.'), findsWidgets);
    expect(find.text('Employee Login'), findsWidgets);
    expect(find.text('Admin Login'), findsWidgets);
    // Portal picker screen is removed in Stage 3.2!
    expect(find.text('Open Portal'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TEST 42: Unified login adapts cleanly on narrow mobile viewport',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: VmiplProTrackApp()));
    await tester.pumpAndSettle();

    expect(find.text('Employee Login'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TEST 40: Hindi and Marathi render cleanly without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const VmiplProTrackApp(),
      ),
    );
    await tester.pumpAndSettle();

    container.read(demoAppProvider.notifier).setLanguage(AppLanguage.hi);
    await tester.pumpAndSettle();
    expect(find.text('VMI ProTrack'), findsWidgets);
    expect(tester.takeException(), isNull);

    container.read(demoAppProvider.notifier).setLanguage(AppLanguage.mr);
    await tester.pumpAndSettle();
    expect(find.text('VMI ProTrack'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'TEST 41: Employee login navigates to dashboard (tablet portrait & landscape)',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const VmiplProTrackApp(),
      ),
    );
    await tester.pumpAndSettle();

    final ok = container.read(demoAppProvider.notifier).loginEmployee('00101', '1234');
    expect(ok, isTrue);
    container.read(appRouterProvider).go('/employee/dashboard');
    await tester.pumpAndSettle();

    expect(find.text('Start Production'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to portrait tablet viewport
    tester.view.physicalSize = const Size(768, 1024);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Management Plant Head dashboard renders Plant Overview & charts',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const VmiplProTrackApp(),
      ),
    );
    await tester.pumpAndSettle();

    container.read(demoAppProvider.notifier).loginManagement(UserRole.plantHead);
    container.read(appRouterProvider).go('/management/plant-head');
    await tester.pumpAndSettle();

    expect(find.text('Plant Overview'), findsWidgets);
    expect(find.text('Submitted Production by Operational Date (Nos)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
