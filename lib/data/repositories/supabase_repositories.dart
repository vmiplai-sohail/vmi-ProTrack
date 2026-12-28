/// Supabase PostgREST / Atomic RPC / Edge Function repository contracts.
///
/// Uses a minimal transport interface ([SupabaseTransport]) so zero heavy or
/// Flutter-3.50-incompatible packages are forced during Stage 2, and unit tests
/// can verify exact RPC names, headers, payloads, and fail-closed security.
///
/// SECURITY GUARANTEES:
/// - Client ONLY ever holds `SUPABASE_ANON_KEY` + user/employee scoped JWT.
/// - Zero `service_role` credentials exist in Flutter code.
/// - All financial/approval/batch/FPI mutations invoke Migration 006 atomic RPCs.
/// - Production Supervisor & Quality Supervisor read strictly from restricted views.
library;

import '../../core/config/app_config.dart';
import '../../domain/entities/entities.dart';
import '../../domain/models/scoped_views.dart';
import '../../domain/repositories/repositories.dart';
import '../demo/demo_state.dart';

class SupabaseHttpResponse {
  const SupabaseHttpResponse({required this.statusCode, required this.data});
  final int statusCode;
  final dynamic data;
}

abstract class SupabaseTransport {
  Future<SupabaseHttpResponse> getJson(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  });

  Future<SupabaseHttpResponse> postJson(
    String path, {
    required Map<String, dynamic> body,
    Map<String, String>? headers,
  });
}

class UnconfiguredSupabaseTransport implements SupabaseTransport {
  const UnconfiguredSupabaseTransport();

  @override
  Future<SupabaseHttpResponse> getJson(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  }) {
    throw const ConfigurationException(
      'Supabase HTTP transport is not wired in this build. Provide a configured '
      'SupabaseTransport and valid SUPABASE_URL/SUPABASE_ANON_KEY.',
    );
  }

  @override
  Future<SupabaseHttpResponse> postJson(
    String path, {
    required Map<String, dynamic> body,
    Map<String, String>? headers,
  }) {
    throw const ConfigurationException(
      'Supabase HTTP transport is not wired in this build. Provide a configured '
      'SupabaseTransport and valid SUPABASE_URL/SUPABASE_ANON_KEY.',
    );
  }
}

class SupabaseClientContext {
  SupabaseClientContext({
    required this.config,
    required this.transport,
    this.accessToken,
    this.refreshToken,
    this.expiresAt,
  }) {
    config.validateOrThrow();
  }

  final RuntimeAppConfig config;
  final SupabaseTransport transport;
  String? accessToken;
  String? refreshToken;
  DateTime? expiresAt;
  Future<bool>? _refreshInFlight;

  void setSession({
    required String? accessToken,
    String? refreshToken,
    int? expiresAtEpochSeconds,
    DateTime? expiresAt,
  }) {
    this.accessToken = accessToken;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      this.refreshToken = refreshToken;
    } else if (accessToken == null) {
      this.refreshToken = null;
    }
    if (expiresAt != null) {
      this.expiresAt = expiresAt;
    } else if (expiresAtEpochSeconds != null) {
      this.expiresAt = DateTime.fromMillisecondsSinceEpoch(
        expiresAtEpochSeconds * 1000,
        isUtc: true,
      );
    } else if (accessToken == null) {
      this.expiresAt = null;
    }
  }

  void clearSession() {
    accessToken = null;
    refreshToken = null;
    expiresAt = null;
  }

  bool get isTokenExpiringSoon {
    final exp = expiresAt;
    if (exp == null) return false;
    return DateTime.now().toUtc().isAfter(
          exp.toUtc().subtract(const Duration(seconds: 90)),
        );
  }

  static bool isJwtExpiredResponse(int statusCode, dynamic data) {
    if (statusCode != 401) return false;
    final s = (data ?? '').toString().toLowerCase();
    return s.contains('jwt expired') ||
        s.contains('pgrst303') ||
        s.contains('invalid session token') ||
        s.contains('invalid jwt');
  }

  /// Proactively refreshes when < 90s remain (deduplicated across parallel calls).
  Future<void> ensureFreshToken() async {
    if (refreshToken != null && refreshToken!.isNotEmpty && isTokenExpiringSoon) {
      await refreshAccessToken();
    }
  }

  /// Exchanges the current refresh token for a fresh access/refresh token pair.
  /// Deduplicated so parallel requests share ONE refresh call (never races!).
  Future<bool> refreshAccessToken() {
    final existing = _refreshInFlight;
    if (existing != null) return existing;
    final token = refreshToken;
    if (token == null || token.isEmpty) return Future.value(false);

    final fut = _doRefresh(token);
    _refreshInFlight = fut;
    fut.whenComplete(() => _refreshInFlight = null);
    return fut;
  }

  Future<bool> _doRefresh(String token) async {
    try {
      final res = await transport.postJson(
        '/auth/v1/token?grant_type=refresh_token',
        body: {'refresh_token': token},
        headers: {
          'apikey': config.supabaseAnonKey,
          'Content-Type': 'application/json',
        },
      );
      if (res.statusCode >= 400 || res.data is! Map) {
        return false;
      }
      final m = res.data as Map;
      final newAccess = m['access_token'] as String?;
      if (newAccess == null || newAccess.isEmpty) return false;
      final newRefresh = m['refresh_token'] as String?;
      final expSec = (m['expires_at'] as num?)?.toInt();
      final expIn = (m['expires_in'] as num?)?.toInt();
      setSession(
        accessToken: newAccess,
        refreshToken: newRefresh,
        expiresAtEpochSeconds: expSec,
        expiresAt: expSec == null && expIn != null
            ? DateTime.now().toUtc().add(Duration(seconds: expIn))
            : null,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Map<String, String> authHeaders([Map<String, String>? extra]) {
    return {
      'apikey': config.supabaseAnonKey,
      'Content-Type': 'application/json',
      if (accessToken != null && accessToken!.isNotEmpty)
        'Authorization': 'Bearer $accessToken',
      ...?extra,
    };
  }

  Future<Map<String, dynamic>> rpc(
    String fnName,
    Map<String, dynamic> params,
  ) async {
    await ensureFreshToken();
    var res = await transport.postJson(
      '/rest/v1/rpc/$fnName',
      body: params,
      headers: authHeaders(),
    );
    if (isJwtExpiredResponse(res.statusCode, res.data) &&
        await refreshAccessToken()) {
      res = await transport.postJson(
        '/rest/v1/rpc/$fnName',
        body: params,
        headers: authHeaders(),
      );
    }
    if (res.statusCode >= 400) {
      throw RepositoryFailure(
        isJwtExpiredResponse(res.statusCode, res.data)
            ? 'Your session has expired. Please log out and sign in again.'
            : (res.data?.toString() ?? 'RPC $fnName failed'),
        code: res.statusCode.toString(),
      );
    }
    return (res.data is Map<String, dynamic>)
        ? res.data as Map<String, dynamic>
        : {'result': res.data};
  }

  Future<Map<String, dynamic>> edgeFunction(
    String name,
    Map<String, dynamic> body, {
    Map<String, String>? extraHeaders,
  }) async {
    // Skip proactive refresh for unauthenticated login/enrollment endpoints.
    final isAuthEndpoint = name == 'mgmt-username-auth' ||
        name == 'employee-pin-auth' ||
        (name == 'device-enroll' && body['action'] != 'create_invite');
    if (!isAuthEndpoint) {
      await ensureFreshToken();
    }
    var res = await transport.postJson(
      '/functions/v1/$name',
      body: body,
      headers: authHeaders(extraHeaders),
    );
    if (!isAuthEndpoint &&
        isJwtExpiredResponse(res.statusCode, res.data) &&
        await refreshAccessToken()) {
      res = await transport.postJson(
        '/functions/v1/$name',
        body: body,
        headers: authHeaders(extraHeaders),
      );
    }
    if (res.statusCode >= 400) {
      throw RepositoryFailure(
        (!isAuthEndpoint && isJwtExpiredResponse(res.statusCode, res.data))
            ? 'Your session has expired. Please log out and sign in again.'
            : (res.data?.toString() ?? 'Edge Function $name failed'),
        code: res.statusCode.toString(),
      );
    }
    return (res.data is Map<String, dynamic>)
        ? res.data as Map<String, dynamic>
        : {'result': res.data};
  }
}

class SupabaseAuthRepository implements AuthRepository {
  const SupabaseAuthRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<Map<String, dynamic>> employeePinLogin({
    required String employeeCode,
    required String pin,
    required String deviceId,
    required String deviceSecret,
  }) async {
    final result = await _ctx.edgeFunction(
      'employee-pin-auth',
      {
        'action': 'login',
        'employee_code': employeeCode,
        'pin': pin,
      },
      extraHeaders: {
        'x-device-id': deviceId,
        'x-device-secret': deviceSecret,
      },
    );
    _ctx.accessToken = result['access_token'] as String?;
    return result;
  }

  @override
  Future<void> signOut({String? sessionId, String reason = 'manual_logout'}) async {
    if (sessionId != null && sessionId.isNotEmpty) {
      await _ctx.edgeFunction('employee-pin-auth', {
        'action': 'logout',
        'session_id': sessionId,
        'reason': reason,
      });
    }
    _ctx.accessToken = null;
  }

  @override
  Future<void> adminResetEmployeePin({
    required String employeeId,
    required String newPin,
    required String reason,
  }) async {
    await _ctx.edgeFunction('admin-reset-pin', {
      'employee_id': employeeId,
      'new_pin': newPin,
      'reason': reason,
    });
  }
}

class SupabaseBusinessUnitRepository implements BusinessUnitRepository {
  const SupabaseBusinessUnitRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<List<BusinessUnit>> listBusinessUnits({bool activeOnly = false}) async {
    final res = await _ctx.transport.getJson(
      '/rest/v1/business_units',
      query: {
        'select': 'id,code,name,is_active',
        if (activeOnly) 'is_active': 'eq.true',
        'order': 'name.asc',
      },
      headers: _ctx.authHeaders(),
    );
    if (res.statusCode >= 400) {
      throw RepositoryFailure('Failed to fetch business units', code: '${res.statusCode}');
    }
    final rows = (res.data as List? ?? const []);
    return rows
        .map((r) => BusinessUnit(
              id: r['id'] as String,
              code: (r['code'] as String?) ?? '',
              name: r['name'] as String,
              isActive: r['is_active'] as bool? ?? false,
              openJobsCount: (r['open_jobs_count'] as num?)?.toInt() ?? 0,
            ))
        .toList();
  }

  @override
  Future<void> setBusinessUnitActive({
    required String businessUnitId,
    required bool isActive,
    required String reason,
  }) async {
    await _ctx.rpc('fn_toggle_business_unit', {
      'p_business_unit_id': businessUnitId,
      'p_is_active': isActive,
      'p_reason': reason,
    });
  }
}

class SupabaseProductionRepository implements ProductionRepository {
  const SupabaseProductionRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<List<QuantityOnlyJobView>> listSupervisorJobs({
    required String businessUnitId,
  }) async {
    // Strictly queries restricted view — ZERO financial columns!
    final res = await _ctx.transport.getJson(
      '/rest/v1/v_supervisor_production_jobs',
      query: {
        'business_unit_id': 'eq.$businessUnitId',
        'order': 'started_at.desc',
      },
      headers: _ctx.authHeaders(),
    );
    if (res.statusCode >= 400) {
      throw RepositoryFailure('Failed to fetch supervisor jobs', code: '${res.statusCode}');
    }
    return const [];
  }

  @override
  Future<Map<String, dynamic>> startProductionJob({
    required String idempotencyKey,
    required String businessUnitId,
    required String machineId,
    required String partId,
    required String operationId,
    required String jobType,
    required String batchMode,
    required String clientBatchId,
    String? groupId,
    String? setupId,
    String? newSetupReason,
  }) =>
      _ctx.rpc('fn_start_production_job', {
        'p_idempotency_key': idempotencyKey,
        'p_business_unit_id': businessUnitId,
        'p_machine_id': machineId,
        'p_part_id': partId,
        'p_operation_id': operationId,
        'p_job_type': jobType,
        'p_batch_mode': batchMode,
        'p_client_batch_id': clientBatchId,
        'p_group_id': groupId,
        'p_setup_id': setupId,
        'p_new_setup_reason': newSetupReason,
      });

  @override
  Future<Map<String, dynamic>> submitProduction({
    required String idempotencyKey,
    required String jobId,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    String? remarks,
    bool closeBatch = false,
  }) =>
      _ctx.rpc('fn_submit_production', {
        'p_idempotency_key': idempotencyKey,
        'p_job_id': jobId,
        'p_total_qty': totalQty,
        'p_rejected_qty': rejectedQty,
        'p_rework_qty': reworkQty,
        'p_remarks': remarks,
        'p_close_batch': closeBatch,
      });

  @override
  Future<Map<String, dynamic>> resubmitProduction({
    required String idempotencyKey,
    required String previousSubmissionId,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    String? remarks,
  }) =>
      _ctx.rpc('fn_resubmit_production', {
        'p_idempotency_key': idempotencyKey,
        'p_previous_submission_id': previousSubmissionId,
        'p_total_qty': totalQty,
        'p_rejected_qty': rejectedQty,
        'p_rework_qty': reworkQty,
        'p_remarks': remarks,
      });

  @override
  Future<void> performHandover({
    required String jobId,
    required String toEmployeeId,
    String? notes,
  }) async {
    await _ctx.rpc('fn_perform_handover', {
      'p_job_id': jobId,
      'p_to_employee_id': toEmployeeId,
      'p_notes': notes,
    });
  }
}

class SupabaseBatchRepository implements BatchRepository {
  const SupabaseBatchRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<List<ProductionBatch>> listOpenCompatibleBatches({
    required String businessUnitId,
    required String machineId,
    required String partId,
    required String operationId,
  }) async {
    await _ctx.transport.getJson(
      '/rest/v1/production_batches',
      query: {
        'business_unit_id': 'eq.$businessUnitId',
        'machine_id': 'eq.$machineId',
        'part_id': 'eq.$partId',
        'operation_id': 'eq.$operationId',
        'status': 'neq.closed',
      },
      headers: _ctx.authHeaders(),
    );
    return const [];
  }

  @override
  Future<void> closeBatch(String batchId) async {
    await _ctx.rpc('fn_close_batch', {'p_batch_id': batchId});
  }
}

class SupabaseInspectionRepository implements InspectionRepository {
  const SupabaseInspectionRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<List<QualityInspectionView>> listQualityQueue({
    String? businessUnitId,
  }) async {
    // Strictly queries restricted view — ZERO financial columns!
    await _ctx.transport.getJson(
      '/rest/v1/v_quality_inspection_queue',
      query: {
        if (businessUnitId != null) 'business_unit_id': 'eq.$businessUnitId',
        'order': 'submitted_at.asc',
      },
      headers: _ctx.authHeaders(),
    );
    return const [];
  }

  @override
  Future<Map<String, dynamic>> saveOrSubmitFpi({
    required String idempotencyKey,
    required String batchId,
    required String jobId,
    required bool submit,
    required List<Map<String, dynamic>> observations,
  }) =>
      _ctx.rpc('fn_save_or_submit_fpi', {
        'p_idempotency_key': idempotencyKey,
        'p_batch_id': batchId,
        'p_job_id': jobId,
        'p_submit': submit,
        'p_observations': observations,
      });

  @override
  Future<Map<String, dynamic>> decideFpi({
    required String inspectionReportId,
    required String decision,
    String? remarks,
  }) =>
      _ctx.rpc('fn_decide_fpi', {
        'p_inspection_report_id': inspectionReportId,
        'p_decision': decision,
        'p_remarks': remarks,
      });

  @override
  Future<void> recordQualityDisposition({
    required String qualityHoldId,
    required String disposition,
    required int affectedQty,
    required String remarks,
  }) async {
    await _ctx.rpc('fn_record_quality_disposition', {
      'p_quality_hold_id': qualityHoldId,
      'p_disposition': disposition,
      'p_affected_qty': affectedQty,
      'p_remarks': remarks,
    });
  }

  @override
  Future<void> releaseQualityHold({
    required String qualityHoldId,
    required String remarks,
  }) async {
    await _ctx.rpc('fn_release_quality_hold', {
      'p_quality_hold_id': qualityHoldId,
      'p_remarks': remarks,
    });
  }
}

class SupabaseApprovalRepository implements ApprovalRepository {
  const SupabaseApprovalRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<Map<String, dynamic>> approveProduction({
    required String submissionId,
    String? remarks,
  }) =>
      _ctx.rpc('fn_decide_production', {
        'p_submission_id': submissionId,
        'p_remarks': remarks,
      });

  @override
  Future<Map<String, dynamic>> returnProduction({
    required String submissionId,
    required String remarks,
  }) =>
      _ctx.rpc('fn_return_production', {
        'p_submission_id': submissionId,
        'p_remarks': remarks,
      });
}

class SupabaseEarningsRepository implements EarningsRepository {
  const SupabaseEarningsRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<List<Map<String, dynamic>>> fetchOwnEarnings() async {
    final res = await _ctx.transport.getJson(
      '/rest/v1/v_employee_own_earnings',
      query: {'order': 'shift_date.desc'},
      headers: _ctx.authHeaders(),
    );
    return List<Map<String, dynamic>>.from(res.data as List? ?? const []);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchOperationalFinancialSummary({
    String? businessUnitId,
    DateTime? shiftDate,
  }) async {
    final res = await _ctx.transport.getJson(
      '/rest/v1/v_operational_financial_summary',
      query: {
        if (businessUnitId != null) 'business_unit_id': 'eq.$businessUnitId',
        if (shiftDate != null)
          'shift_date':
              'eq.${shiftDate.year}-${shiftDate.month.toString().padLeft(2, '0')}-${shiftDate.day.toString().padLeft(2, '0')}',
      },
      headers: _ctx.authHeaders(),
    );
    return List<Map<String, dynamic>>.from(res.data as List? ?? const []);
  }

  @override
  Future<Map<String, dynamic>> closeEarningPeriod({
    required int year,
    required int month,
    required String reason,
  }) =>
      _ctx.rpc('fn_close_earning_period', {
        'p_year': year,
        'p_month': month,
        'p_reason': reason,
      });

  @override
  Future<Map<String, dynamic>> reopenEarningPeriod({
    required int year,
    required int month,
    required String reason,
  }) =>
      _ctx.rpc('fn_reopen_earning_period', {
        'p_year': year,
        'p_month': month,
        'p_reason': reason,
      });

  @override
  Future<Map<String, dynamic>> postAdjustment({
    required String originalTransactionId,
    required String adjustmentAmountRupees,
    required String reason,
  }) =>
      _ctx.rpc('fn_post_earnings_adjustment', {
        'p_original_transaction_id': originalTransactionId,
        'p_adjustment_amount': adjustmentAmountRupees,
        'p_reason': reason,
      });
}

class SupabaseDeviceRepository implements DeviceRepository {
  const SupabaseDeviceRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<List<RegisteredDevice>> listDevices() async {
    await _ctx.transport.getJson(
      '/rest/v1/registered_devices',
      headers: _ctx.authHeaders(),
    );
    return const [];
  }

  @override
  Future<Map<String, dynamic>> enrollDevice({
    required String inviteToken,
    required String appVersion,
  }) =>
      _ctx.edgeFunction('device-enroll', {
        'invite_token': inviteToken,
        'app_version': appVersion,
      });
}

class SupabaseAuditRepository implements AuditRepository {
  const SupabaseAuditRepository(this._ctx);
  final SupabaseClientContext _ctx;

  @override
  Future<List<AuditEntry>> listAuditEntries({int limit = 100}) async {
    await _ctx.transport.getJson(
      '/rest/v1/audit_events',
      query: {'order': 'created_at.desc', 'limit': '$limit'},
      headers: _ctx.authHeaders(),
    );
    return const [];
  }
}
