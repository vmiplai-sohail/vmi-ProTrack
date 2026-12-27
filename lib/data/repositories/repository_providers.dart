/// Riverpod dependency injection wiring repository interfaces to either
/// DEMO (Stage 1.3 in-memory) or SUPABASE (`dev`/`prod`, fail-closed).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../domain/repositories/repositories.dart';
import '../demo/demo_state.dart';
import 'demo_repositories.dart';
import 'supabase_http_transport.dart';
import 'supabase_repositories.dart';

final runtimeConfigProvider = Provider<RuntimeAppConfig>((_) {
  return AppConfig.current();
});

final supabaseTransportProvider = Provider<SupabaseTransport>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.usesSupabase) {
    return HttpSupabaseTransport(baseUrl: cfg.supabaseUrl);
  }
  return const UnconfiguredSupabaseTransport();
});

final supabaseContextProvider = Provider<SupabaseClientContext>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  final transport = ref.watch(supabaseTransportProvider);
  return SupabaseClientContext(config: cfg, transport: transport);
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoAuthRepository(
      () => ref.read(demoAppProvider),
      ref.read(demoAppProvider.notifier),
    );
  }
  return SupabaseAuthRepository(ref.watch(supabaseContextProvider));
});

final businessUnitRepositoryProvider = Provider<BusinessUnitRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoBusinessUnitRepository(
      () => ref.read(demoAppProvider),
      ref.read(demoAppProvider.notifier),
    );
  }
  return SupabaseBusinessUnitRepository(ref.watch(supabaseContextProvider));
});

final productionRepositoryProvider = Provider<ProductionRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoProductionRepository(
      () => ref.read(demoAppProvider),
      ref.read(demoAppProvider.notifier),
    );
  }
  return SupabaseProductionRepository(ref.watch(supabaseContextProvider));
});

final batchRepositoryProvider = Provider<BatchRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoBatchRepository(() => ref.read(demoAppProvider));
  }
  return SupabaseBatchRepository(ref.watch(supabaseContextProvider));
});

final inspectionRepositoryProvider = Provider<InspectionRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoInspectionRepository(
      () => ref.read(demoAppProvider),
      ref.read(demoAppProvider.notifier),
    );
  }
  return SupabaseInspectionRepository(ref.watch(supabaseContextProvider));
});

final approvalRepositoryProvider = Provider<ApprovalRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoApprovalRepository(ref.read(demoAppProvider.notifier));
  }
  return SupabaseApprovalRepository(ref.watch(supabaseContextProvider));
});

final earningsRepositoryProvider = Provider<EarningsRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoEarningsRepository(() => ref.read(demoAppProvider));
  }
  return SupabaseEarningsRepository(ref.watch(supabaseContextProvider));
});

final deviceRepositoryProvider = Provider<DeviceRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoDeviceRepository(() => ref.read(demoAppProvider));
  }
  return SupabaseDeviceRepository(ref.watch(supabaseContextProvider));
});

final auditRepositoryProvider = Provider<AuditRepository>((ref) {
  final cfg = ref.watch(runtimeConfigProvider);
  if (cfg.isDemo) {
    return DemoAuditRepository(() => ref.read(demoAppProvider));
  }
  return SupabaseAuditRepository(ref.watch(supabaseContextProvider));
});
