import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/data/demo/demo_state.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';
import 'package:vmipl_protrack/features/management/admin_preview_screens.dart';

void main() {
  testWidgets('BusinessUnitSettingsScreen renders empty-code BUs cleanly without overflow', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final n = container.read(demoAppProvider.notifier);
    n.state = n.state.copyWith(
      businessUnits: const [
        BusinessUnit(id: 'bu-1', code: '', name: 'Machining Business Unit', isActive: true, openJobsCount: 0),
        BusinessUnit(id: 'bu-2', code: '', name: 'Cutting Business Unit', isActive: false, openJobsCount: 0),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: BusinessUnitSettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Machining Business Unit'), findsOneWidget);
    expect(find.text('Cutting Business Unit'), findsOneWidget);
    // Must not display dangling "Code:  •" when code is empty/null.
    expect(find.textContaining('Code:  •'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RegisteredTabletsScreen shows helpful empty state when no tablets enrolled', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final n = container.read(demoAppProvider.notifier);
    n.state = n.state.copyWith(devices: const []);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: RegisteredTabletsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('No tablets enrolled yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
