import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/core/config/app_config.dart';
import 'package:vmipl_protrack/data/repositories/supabase_repositories.dart';

class _FakeRefreshTransport implements SupabaseTransport {
  int refreshCalls = 0;
  int rpcCalls = 0;
  int edgeCalls = 0;
  bool failRefresh = false;
  final List<String?> seenAuthHeaders = [];

  @override
  Future<SupabaseHttpResponse> getJson(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  }) async =>
      const SupabaseHttpResponse(statusCode: 200, data: []);

  @override
  Future<SupabaseHttpResponse> postJson(
    String path, {
    required Map<String, dynamic> body,
    Map<String, String>? headers,
  }) async {
    if (path.contains('grant_type=refresh_token')) {
      refreshCalls++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (failRefresh) {
        return const SupabaseHttpResponse(
          statusCode: 400,
          data: {'error': 'invalid_grant'},
        );
      }
      return const SupabaseHttpResponse(
        statusCode: 200,
        data: {
          'access_token': 'fresh-jwt',
          'refresh_token': 'fresh-refresh',
          'expires_in': 3600,
        },
      );
    }

    final auth = headers?['Authorization'];
    seenAuthHeaders.add(auth);
    if (path.startsWith('/rest/v1/rpc/')) {
      rpcCalls++;
      if (auth == 'Bearer expired-jwt') {
        return const SupabaseHttpResponse(
          statusCode: 401,
          data: {'code': 'PGRST303', 'message': 'JWT expired'},
        );
      }
      return const SupabaseHttpResponse(statusCode: 200, data: {'ok': true});
    }
    if (path.startsWith('/functions/v1/device-enroll')) {
      edgeCalls++;
      if (auth == 'Bearer expired-jwt') {
        return const SupabaseHttpResponse(
          statusCode: 401,
          data: {'error': 'Invalid session token'},
        );
      }
      return const SupabaseHttpResponse(
        statusCode: 201,
        data: {'invite_token': 'tok-123456'},
      );
    }
    return const SupabaseHttpResponse(statusCode: 200, data: {});
  }
}

RuntimeAppConfig _cfg() => const RuntimeAppConfig(
      environment: AppEnv.prod,
      supabaseUrl: 'https://example.supabase.co',
      supabaseAnonKey: 'anon-key',
    );

void main() {
  test('SupabaseClientContext refreshes expired JWT once and retries RPC + device-enroll', () async {
    final t = _FakeRefreshTransport();
    final ctx = SupabaseClientContext(
      config: _cfg(),
      transport: t,
      accessToken: 'expired-jwt',
      refreshToken: 'valid-refresh',
    );

    final out = await ctx.rpc('fn_get_active_rates_for_caller', const {});
    expect(out['ok'], isTrue);
    expect(t.refreshCalls, 1);
    expect(t.rpcCalls, 2);
    expect(ctx.accessToken, 'fresh-jwt');
    expect(ctx.refreshToken, 'fresh-refresh');

    // Simulate expired again -> device-enroll create_invite retries transparently
    ctx.accessToken = 'expired-jwt';
    final inv = await ctx.edgeFunction('device-enroll', {
      'action': 'create_invite',
      'business_unit_id': 'bu-1',
      'device_label': 'Tablet 2',
    });
    expect(inv['invite_token'], 'tok-123456');
    expect(t.refreshCalls, 2);
    expect(t.edgeCalls, 2);
  });

  test('parallel expired calls share a single in-flight token refresh', () async {
    final t = _FakeRefreshTransport();
    final ctx = SupabaseClientContext(
      config: _cfg(),
      transport: t,
      accessToken: 'expired-jwt',
      refreshToken: 'valid-refresh',
    );

    await Future.wait([
      ctx.rpc('fn_a', const {}),
      ctx.rpc('fn_b', const {}),
      ctx.rpc('fn_c', const {}),
    ]);
    expect(t.refreshCalls, 1);
  });

  test('unrecoverable expired JWT throws friendly message (no raw PGRST303)', () async {
    final t = _FakeRefreshTransport()..failRefresh = true;
    final ctx = SupabaseClientContext(
      config: _cfg(),
      transport: t,
      accessToken: 'expired-jwt',
      refreshToken: 'dead-refresh',
    );

    await expectLater(
      () => ctx.rpc('fn_get_active_rates_for_caller', const {}),
      throwsA(predicate((e) => e.toString().contains('Your session has expired'))),
    );
  });
}
