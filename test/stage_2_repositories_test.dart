import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/core/config/app_config.dart';
import 'package:vmipl_protrack/data/repositories/demo_repositories.dart';
import 'package:vmipl_protrack/data/repositories/repository_providers.dart';
import 'package:vmipl_protrack/data/repositories/supabase_repositories.dart';

class _RecordingCall {
  _RecordingCall(this.method, this.path, this.query, this.body, this.headers);
  final String method;
  final String path;
  final Map<String, String>? query;
  final Map<String, dynamic>? body;
  final Map<String, String>? headers;
}

class _FakeSupabaseTransport implements SupabaseTransport {
  final List<_RecordingCall> calls = [];
  dynamic nextData = const <String, dynamic>{};

  @override
  Future<SupabaseHttpResponse> getJson(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  }) async {
    calls.add(_RecordingCall('GET', path, query, null, headers));
    return SupabaseHttpResponse(statusCode: 200, data: nextData);
  }

  @override
  Future<SupabaseHttpResponse> postJson(
    String path, {
    required Map<String, dynamic> body,
    Map<String, String>? headers,
  }) async {
    calls.add(_RecordingCall('POST', path, null, body, headers));
    return SupabaseHttpResponse(statusCode: 200, data: nextData);
  }
}

void main() {
  group('Stage 2 AppConfig fail-closed validation', () {
    test('demo mode is valid without Supabase credentials', () {
      const cfg = RuntimeAppConfig(
        environment: AppEnv.demo,
        supabaseUrl: '',
        supabaseAnonKey: '',
      );
      expect(cfg.isDemo, isTrue);
      expect(() => cfg.validateOrThrow(), returnsNormally);
    });

    test('dev mode fails closed when credentials are missing', () {
      const cfg = RuntimeAppConfig(
        environment: AppEnv.dev,
        supabaseUrl: '',
        supabaseAnonKey: '',
      );
      expect(() => cfg.validateOrThrow(), throwsA(isA<ConfigurationException>()));
    });

    test('prod mode fails closed when credentials are missing', () {
      const cfg = RuntimeAppConfig(
        environment: AppEnv.prod,
        supabaseUrl: '',
        supabaseAnonKey: '',
      );
      expect(() => cfg.validateOrThrow(), throwsA(isA<ConfigurationException>()));
    });

    test('prod mode rejects non-https URL', () {
      const cfg = RuntimeAppConfig(
        environment: AppEnv.prod,
        supabaseUrl: 'http://localhost:54321',
        supabaseAnonKey: 'anon-placeholder-key',
      );
      expect(() => cfg.validateOrThrow(), throwsA(isA<ConfigurationException>()));
    });

    test('rejects service_role key inside client config', () {
      const cfg = RuntimeAppConfig(
        environment: AppEnv.dev,
        supabaseUrl: 'https://example.supabase.co',
        supabaseAnonKey: 'my_service_role_secret',
      );
      expect(() => cfg.validateOrThrow(), throwsA(isA<ConfigurationException>()));
    });

    test('parseEnv rejects unknown environment strings', () {
      expect(() => AppConfig.parseEnv('staging_unknown'), throwsA(isA<ConfigurationException>()));
      expect(AppConfig.parseEnv('development'), AppEnv.dev);
      expect(AppConfig.parseEnv('production'), AppEnv.prod);
    });
  });

  group('Stage 2 repository switching & Supabase RPC contracts', () {
    test('default container resolves Demo repositories', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(authRepositoryProvider), isA<DemoAuthRepository>());
      expect(container.read(businessUnitRepositoryProvider), isA<DemoBusinessUnitRepository>());
      expect(container.read(productionRepositoryProvider), isA<DemoProductionRepository>());
      expect(container.read(inspectionRepositoryProvider), isA<DemoInspectionRepository>());
      expect(container.read(earningsRepositoryProvider), isA<DemoEarningsRepository>());
    });

    test('Supabase supervisor & QC queries target restricted views only', () async {
      final fake = _FakeSupabaseTransport()..nextData = <dynamic>[];
      final ctx = SupabaseClientContext(
        config: const RuntimeAppConfig(
          environment: AppEnv.dev,
          supabaseUrl: 'http://localhost:54321',
          supabaseAnonKey: 'anon-dev-key',
        ),
        transport: fake,
        accessToken: 'jwt-abc',
      );

      await SupabaseProductionRepository(ctx).listSupervisorJobs(businessUnitId: 'bu-1');
      await SupabaseInspectionRepository(ctx).listQualityQueue(businessUnitId: 'bu-1');
      await SupabaseEarningsRepository(ctx).fetchOwnEarnings();

      expect(fake.calls[0].path, '/rest/v1/v_supervisor_production_jobs');
      expect(fake.calls[1].path, '/rest/v1/v_quality_inspection_queue');
      expect(fake.calls[2].path, '/rest/v1/v_employee_own_earnings');
      expect(fake.calls[0].headers?['Authorization'], 'Bearer jwt-abc');
      expect(fake.calls[0].headers?['apikey'], 'anon-dev-key');
    });

    test('Supabase atomic RPCs pass idempotency keys and expected names', () async {
      final fake = _FakeSupabaseTransport()
        ..nextData = {'job_id': 'j-1', 'status': 'started'};
      final ctx = SupabaseClientContext(
        config: const RuntimeAppConfig(
          environment: AppEnv.dev,
          supabaseUrl: 'http://localhost:54321',
          supabaseAnonKey: 'anon-dev-key',
        ),
        transport: fake,
      );

      await SupabaseProductionRepository(ctx).startProductionJob(
        idempotencyKey: 'idem-1',
        businessUnitId: 'bu-mach',
        machineId: 'm-1',
        partId: 'p-1',
        operationId: 'op-1',
        jobType: 'individual',
        batchMode: 'new_batch',
        clientBatchId: 'batch-uuid-1',
      );
      await SupabaseInspectionRepository(ctx).decideFpi(
        inspectionReportId: 'fpi-1',
        decision: 'approved',
      );
      await SupabaseApprovalRepository(ctx).approveProduction(
        submissionId: 'sub-1',
      );

      expect(fake.calls[0].path, '/rest/v1/rpc/fn_start_production_job');
      expect(fake.calls[0].body?['p_idempotency_key'], 'idem-1');
      expect(fake.calls[0].body?['p_batch_mode'], 'new_batch');
      expect(fake.calls[1].path, '/rest/v1/rpc/fn_decide_fpi');
      expect(fake.calls[2].path, '/rest/v1/rpc/fn_decide_production');
    });

    test('Supabase employee PIN auth sends device headers and stores JWT', () async {
      final fake = _FakeSupabaseTransport()
        ..nextData = {'access_token': 'emp-jwt-999', 'session_id': 'sess-1'};
      final ctx = SupabaseClientContext(
        config: const RuntimeAppConfig(
          environment: AppEnv.dev,
          supabaseUrl: 'http://localhost:54321',
          supabaseAnonKey: 'anon-dev-key',
        ),
        transport: fake,
      );

      await SupabaseAuthRepository(ctx).employeePinLogin(
        employeeCode: '0007',
        pin: '1234',
        deviceId: 'dev-1',
        deviceSecret: 'sec-1',
      );

      expect(fake.calls[0].path, '/functions/v1/employee-pin-auth');
      expect(fake.calls[0].headers?['x-device-id'], 'dev-1');
      expect(fake.calls[0].headers?['x-device-secret'], 'sec-1');
      expect(fake.calls[0].body?['employee_code'], '0007');
      expect(ctx.accessToken, 'emp-jwt-999');
    });
  });
}
