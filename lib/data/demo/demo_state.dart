import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_config.dart';
import '../../core/localization/app_strings.dart';
import '../../core/security/rbac.dart';
import '../../domain/entities/entities.dart';
import '../../domain/models/scoped_views.dart';
import '../../domain/rules/business_rules.dart';
import '../../domain/services/batch_service.dart';
import '../../domain/services/earnings_aggregation_service.dart';
import '../live/kiosk_storage.dart';
import '../live/live_sync_service.dart';
import '../live/offline_outbox.dart';
import 'demo_seed.dart';

/// Controllable clock provider (override in automated tests for deterministic dates).
final businessClockProvider = Provider<BusinessClock>(
  (_) => const SystemBusinessClock(),
);

class AuditEntry {
  const AuditEntry({
    required this.timestamp,
    required this.actor,
    required this.action,
    required this.detail,
  });

  final DateTime timestamp;
  final String actor;
  final String action;
  final String detail;
}

class DemoAppState {
  const DemoAppState({
    required this.language,
    required this.connectionMode,
    required this.businessUnits,
    required this.contractors,
    required this.employees,
    required this.customers,
    required this.parts,
    required this.operations,
    required this.machines,
    required this.groups,
    required this.batches,
    required this.jobs,
    required this.inspections,
    required this.devices,
    required this.auditLog,
    this.recentPartIds = const [],
    this.session,
    this.activeEmployee,
    this.selectedFilterBuId,
    this.sessionEpoch = 0,
    this.batchSeq = 6,
    this.jobSeq = 109,
    this.fpiSeq = 17,
    this.kiosk,
    this.isLiveLoading = false,
    this.liveError,
  });

  final AppLanguage language;
  final ConnectionMode connectionMode;
  final List<BusinessUnit> businessUnits;
  final List<Contractor> contractors;
  final List<Employee> employees;
  final List<Customer> customers;
  final List<PartItem> parts;
  final List<OperationItem> operations;
  final List<MachineItem> machines;
  final List<ProductionGroup> groups;
  final List<ProductionBatch> batches;
  final List<ProductionJob> jobs;
  final List<InspectionReport> inspections;
  final List<RegisteredDevice> devices;
  final List<AuditEntry> auditLog;
  final List<String> recentPartIds; // Cleared on logout!

  final AuthenticatedSession? session;
  final Employee? activeEmployee;
  final String? selectedFilterBuId;
  final int sessionEpoch;
  final int batchSeq;
  final int jobSeq;
  final int fpiSeq;
  final KioskCredentials? kiosk;
  final bool isLiveLoading;
  final String? liveError;

  UserRole? get activeManagementRole =>
      (session != null && session!.isManagement) ? session!.role : null;

  AppStrings get strings => AppStrings(language);
  bool get isOffline => connectionMode == ConnectionMode.offline;

  List<BusinessUnit> get activeBusinessUnits =>
      businessUnits.where((b) => b.isActive).toList();

  BusinessUnit? buById(String id) =>
      businessUnits.where((b) => b.id == id).firstOrNull;

  bool isBuAllowedForSession(String buId) {
    final s = session;
    if (s == null) return false;
    final bu = buById(buId);
    if (bu == null) return false;
    return s.buScope.allows(bu);
  }

  DemoAppState copyWith({
    AppLanguage? language,
    ConnectionMode? connectionMode,
    List<BusinessUnit>? businessUnits,
    List<Contractor>? contractors,
    List<Employee>? employees,
    List<Customer>? customers,
    List<PartItem>? parts,
    List<OperationItem>? operations,
    List<MachineItem>? machines,
    List<ProductionGroup>? groups,
    List<ProductionBatch>? batches,
    List<ProductionJob>? jobs,
    List<InspectionReport>? inspections,
    List<RegisteredDevice>? devices,
    List<AuditEntry>? auditLog,
    List<String>? recentPartIds,
    AuthenticatedSession? session,
    bool clearSession = false,
    Employee? activeEmployee,
    bool clearEmployee = false,
    String? selectedFilterBuId,
    bool clearFilterBu = false,
    int? sessionEpoch,
    int? batchSeq,
    int? jobSeq,
    int? fpiSeq,
    KioskCredentials? kiosk,
    bool clearKiosk = false,
    bool? isLiveLoading,
    String? liveError,
    bool clearLiveError = false,
  }) =>
      DemoAppState(
        language: language ?? this.language,
        connectionMode: connectionMode ?? this.connectionMode,
        businessUnits: businessUnits ?? this.businessUnits,
        contractors: contractors ?? this.contractors,
        employees: employees ?? this.employees,
        customers: customers ?? this.customers,
        parts: parts ?? this.parts,
        operations: operations ?? this.operations,
        machines: machines ?? this.machines,
        groups: groups ?? this.groups,
        batches: batches ?? this.batches,
        jobs: jobs ?? this.jobs,
        inspections: inspections ?? this.inspections,
        devices: devices ?? this.devices,
        auditLog: auditLog ?? this.auditLog,
        recentPartIds: recentPartIds ?? this.recentPartIds,
        session: clearSession ? null : (session ?? this.session),
        activeEmployee:
            clearEmployee ? null : (activeEmployee ?? this.activeEmployee),
        selectedFilterBuId: clearFilterBu
            ? null
            : (selectedFilterBuId ?? this.selectedFilterBuId),
        sessionEpoch: sessionEpoch ?? this.sessionEpoch,
        batchSeq: batchSeq ?? this.batchSeq,
        jobSeq: jobSeq ?? this.jobSeq,
        fpiSeq: fpiSeq ?? this.fpiSeq,
        kiosk: clearKiosk ? null : (kiosk ?? this.kiosk),
        isLiveLoading: isLiveLoading ?? this.isLiveLoading,
        liveError: clearLiveError ? null : (liveError ?? this.liveError),
      );
}

class DemoAppNotifier extends Notifier<DemoAppState> {
  final Set<String> _submittedJobLock = {};
  Timer? _livePollTimer;

  LiveBackendService get _live => ref.read(liveBackendServiceProvider);

  @override
  DemoAppState build() {
    ref.onDispose(() => _livePollTimer?.cancel());
    if (!AppConfig.isDemo) {
      // Strictly EMPTY initial state in DEVELOPMENT / PRODUCTION — ZERO demo fallback!
      return DemoAppState(
        language: AppLanguage.en,
        connectionMode: ConnectionMode.online,
        businessUnits: const [],
        contractors: const [],
        employees: const [],
        customers: const [],
        parts: const [],
        operations: const [],
        machines: const [],
        groups: const [],
        batches: const [],
        jobs: const [],
        inspections: const [],
        devices: const [],
        auditLog: const [],
        kiosk: loadKioskCredentials(),
      );
    }
    final clock = ref.watch(businessClockProvider);
    final now = clock.now();
    final opToday = BusinessRules.resolveIstShift(now).operationalDate;
    return DemoAppState(
      language: AppLanguage.en,
      connectionMode: ConnectionMode.online,
      businessUnits: DemoSeed.businessUnits(),
      contractors: DemoSeed.contractors(),
      employees: DemoSeed.employees(),
      customers: DemoSeed.customers(),
      parts: DemoSeed.parts(),
      operations: DemoSeed.operations(),
      machines: DemoSeed.machines(),
      groups: DemoSeed.groups(),
      batches: DemoSeed.batches(now, opToday),
      jobs: DemoSeed.jobs(now, opToday),
      inspections: DemoSeed.inspections(now, opToday),
      devices: DemoSeed.devices(),
      auditLog: [
        AuditEntry(
          timestamp: now.subtract(const Duration(minutes: 42)),
          actor: 'Q. Kulkarni (Quality Sup)',
          action: 'QUALITY_HOLD',
          detail: 'FPI-2612-016 placed on hold (Bore ID 55.26 mm > 55.20 mm, +0.06 mm).',
        ),
        AuditEntry(
          timestamp: now.subtract(const Duration(hours: 2)),
          actor: 'V. Manohar (Plant Head)',
          action: 'BU_STATUS',
          detail: 'Phase 1 active BU confirmed: Machining Business Unit.',
        ),
      ],
    );
  }

  DateTime _now() => ref.read(businessClockProvider).now();

  void setLanguage(AppLanguage lang) {
    state = state.copyWith(language: lang);
  }

  void cycleConnectionMode() {
    final next = switch (state.connectionMode) {
      ConnectionMode.online => ConnectionMode.offline,
      ConnectionMode.offline => ConnectionMode.synchronizing,
      ConnectionMode.synchronizing => ConnectionMode.syncAttention,
      ConnectionMode.syncAttention => ConnectionMode.online,
    };
    state = state.copyWith(connectionMode: next);
  }

  void setConnectionMode(ConnectionMode mode) {
    state = state.copyWith(connectionMode: mode);
  }

  void setFilterBu(String? buId) {
    if (buId == null) {
      state = state.copyWith(clearFilterBu: true);
      return;
    }
    if (!state.isBuAllowedForSession(buId)) return;
    state = state.copyWith(selectedFilterBuId: buId);
  }

  void recordRecentPart(String partId) {
    final updated = [partId, ...state.recentPartIds.where((p) => p != partId)]
        .take(5)
        .toList();
    state = state.copyWith(recentPartIds: updated);
  }

  /// In-memory custom PIN overrides for DEMO self-service reset verification.
  final Map<String, String> _demoCustomPins = {};

  /// Default 4-digit PIN derived from employee code, zero-padded to 4 digits.
  /// Examples: "3" -> "0003", "870" -> "0870", "001" -> "0001", "12345" -> "2345".
  static String? defaultPinForEmployeeCode(String code) {
    final digits = code.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return null;
    if (digits.length <= 4) return digits.padLeft(4, '0');
    return digits.substring(digits.length - 4);
  }

  bool _verifyDemoPin(String code, String pin) {
    final custom = _demoCustomPins[code];
    if (custom != null) return pin == custom;
    final defaultPin = defaultPinForEmployeeCode(code);
    return pin == defaultPin || pin == '1234';
  }

  String? changeEmployeePinDemo({
    required String employeeCode,
    required String currentPin,
    required String newPin,
  }) {
    final code = employeeCode.trim();
    final match = state.employees
        .where((e) => e.code == code && e.isActive)
        .firstOrNull;
    if (match == null) return 'Employee code not found.';
    if (!RegExp(r'^\d{4}$').hasMatch(currentPin) ||
        !RegExp(r'^\d{4}$').hasMatch(newPin)) {
      return 'Both current PIN and new PIN must be 4 digits.';
    }
    if (currentPin == newPin) {
      return 'New PIN must be different from your current PIN.';
    }
    if (!_verifyDemoPin(code, currentPin)) {
      return 'Current PIN is incorrect.';
    }
    _demoCustomPins[code] = newPin;
    return null;
  }

  bool loginEmployee(String employeeCode, String pin) {
    final code = employeeCode.trim();
    final match = state.employees
        .where((e) => e.code == code && e.isActive)
        .firstOrNull;
    if (match == null || !_verifyDemoPin(code, pin)) return false;
    final session = AuthenticatedSession(
      userId: match.id,
      fullName: match.name,
      designation: match.designation,
      emailOrCode: match.code,
      role: UserRole.employee,
      employeeId: match.id,
      buScope: BusinessUnitScope.assigned(
        buIds: match.authorizedBuIds.toSet(),
        label: 'Authorized Active BU(s)',
      ),
    );
    state = state.copyWith(
      session: session,
      activeEmployee: match,
      recentPartIds: const [],
      clearFilterBu: true,
      sessionEpoch: state.sessionEpoch + 1,
    );
    return true;
  }

  void logoutEmployee() {
    _livePollTimer?.cancel();
    if (!AppConfig.isDemo) {
      unawaited(_live.logout(state.session, state.kiosk));
    }
    state = state.copyWith(
      clearSession: true,
      clearEmployee: true,
      clearFilterBu: true,
      clearLiveError: true,
      recentPartIds: const [],
      sessionEpoch: state.sessionEpoch + 1,
      jobs: AppConfig.isDemo ? state.jobs : const [],
      inspections: AppConfig.isDemo ? state.inspections : const [],
      batches: AppConfig.isDemo ? state.batches : const [],
    );
  }

  void loginManagementSession(AuthenticatedSession session) {
    assert(session.isManagement);
    state = state.copyWith(
      session: session,
      clearEmployee: true,
      clearFilterBu: true,
      recentPartIds: const [],
      sessionEpoch: state.sessionEpoch + 1,
    );
  }

  void loginManagement(UserRole role) {
    final acct = DemoSeed.managementAccounts()
        .where((a) => a.role == role)
        .firstOrNull;
    if (acct != null) loginManagementSession(acct);
  }

  void logoutManagement() {
    _livePollTimer?.cancel();
    if (!AppConfig.isDemo) {
      unawaited(_live.logout(state.session, state.kiosk));
    }
    state = state.copyWith(
      clearSession: true,
      clearEmployee: true,
      clearFilterBu: true,
      clearLiveError: true,
      recentPartIds: const [],
      sessionEpoch: state.sessionEpoch + 1,
      jobs: AppConfig.isDemo ? state.jobs : const [],
      inspections: AppConfig.isDemo ? state.inspections : const [],
      batches: AppConfig.isDemo ? state.batches : const [],
      auditLog: AppConfig.isDemo ? state.auditLog : const [],
      devices: AppConfig.isDemo ? state.devices : const [],
    );
  }

  // ---- Live Supabase Methods (used when !AppConfig.isDemo) ----
  void _startLivePolling() {
    _livePollTimer?.cancel();
    if (AppConfig.isDemo) return;
    // Fast 5s scoped refresh on active approval queues & live workflows
    _livePollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (state.session != null && !state.isLiveLoading) {
        unawaited(refreshLive(silent: true));
      }
    });
  }

  bool _flushingOutbox = false;

  bool _isTransientNetworkError(Object err) {
    final s = err.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('failed to fetch') ||
        s.contains('clientexception') ||
        s.contains('network') ||
        s.contains('timed out') ||
        s.contains('timeout') ||
        s.contains('connection refused');
  }

  /// Automatically replays persistently queued offline submissions using their
  /// original idempotency keys so duplicate earnings postings are impossible.
  Future<int> flushOfflineOutboxLive() async {
    if (AppConfig.isDemo || state.session == null || _flushingOutbox) return 0;
    final items = OfflineOutbox.loadAll();
    if (items.isEmpty) return 0;
    _flushingOutbox = true;
    var synced = 0;
    try {
      for (final item in items) {
        if (item.actionType == 'production_submit') {
          try {
            final p = item.payload;
            await _live.submitCompletion(
              jobId: p['job_id'] as String,
              totalQty: (p['total_qty'] as num).toInt(),
              rejectedQty: (p['rejected_qty'] as num).toInt(),
              reworkQty: (p['rework_qty'] as num).toInt(),
              closeBatch: p['close_batch'] == true,
              remarks: p['remarks'] as String?,
              isResubmit: p['is_resubmit'] == true,
              idempotencyKey: item.idempotencyKey,
            );
            OfflineOutbox.remove(item.idempotencyKey);
            synced++;
          } catch (e) {
            if (_isTransientNetworkError(e)) {
              OfflineOutbox.recordFailure(item.idempotencyKey, e.toString());
              break; // Still offline; keep remaining order intact
            }
            // Permanent server validation rejection — keep visible for review
            OfflineOutbox.recordFailure(item.idempotencyKey, e.toString());
          }
        }
      }
    } finally {
      _flushingOutbox = false;
    }
    return synced;
  }

  Future<void> refreshLive({bool silent = false}) async {
    final s = state.session;
    if (AppConfig.isDemo || s == null) return;
    if (!silent) {
      state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    }
    try {
      await flushOfflineOutboxLive();
      final snap = await _live.hydrate(s);
      state = state.copyWith(
        isLiveLoading: false,
        connectionMode: ConnectionMode.online,
        clearLiveError: true,
        businessUnits: snap.businessUnits,
        contractors: snap.contractors,
        employees: snap.employees,
        customers: snap.customers,
        parts: snap.parts,
        operations: snap.operations,
        machines: snap.machines,
        groups: snap.groups,
        batches: snap.batches,
        jobs: snap.jobs,
        inspections: snap.inspections,
        devices: snap.devices,
        auditLog: snap.auditLog,
      );
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      final lower = msg.toLowerCase();
      final isSessionExpired = lower.contains('jwt expired') ||
          lower.contains('pgrst303') ||
          lower.contains('session has expired');
      state = state.copyWith(
        isLiveLoading: false,
        connectionMode: (!isSessionExpired && _isTransientNetworkError(e))
            ? ConnectionMode.offline
            : state.connectionMode,
        liveError: isSessionExpired
            ? 'Your session has expired. Please log out and sign in again.'
            : msg,
      );
    }
  }

  Future<String?> loginManagementLive(String email, String password) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      final session = await _live.loginManagement(email, password);
      loginManagementSession(session);
      await refreshLive();
      _startLivePolling();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<({String? fullName, String? photoUrl})> lookupEmployeeProfileLive(
    String code,
  ) async {
    final kiosk = state.kiosk;
    if (kiosk == null) {
      throw StateError('Unenrolled browser: enroll this tablet first.');
    }
    return _live.lookupEmployeeProfile(code, kiosk);
  }

  Future<String?> lookupEmployeeLive(String code) async {
    final profile = await lookupEmployeeProfileLive(code);
    return profile.fullName;
  }

  Future<void> refreshKioskStatus() async {
    final loaded = loadKioskCredentials();
    if (loaded != null) {
      state = state.copyWith(kiosk: loaded);
    }
  }

  Future<String?> enrollKioskLive(String inviteToken) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      final creds = await _live.enrollKiosk(inviteToken);
      state = state.copyWith(isLiveLoading: false, kiosk: creds);
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> loginEmployeeLive(String code, String pin) async {
    final kiosk = state.kiosk;
    if (kiosk == null) {
      return 'Unenrolled browser. Enroll this development tablet first.';
    }
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      final res = await _live.loginEmployee(
        employeeCode: code,
        pin: pin,
        kiosk: kiosk,
      );
      state = state.copyWith(
        session: res.session,
        activeEmployee: res.employee,
        recentPartIds: const [],
        clearFilterBu: true,
        sessionEpoch: state.sessionEpoch + 1,
      );
      await refreshLive();
      _startLivePolling();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> changeEmployeePinLive({
    required String code,
    required String currentPin,
    required String newPin,
  }) async {
    final kiosk = state.kiosk;
    if (kiosk == null) {
      return 'This tablet is not authorized. Ask your administrator to enroll it first.';
    }
    try {
      await _live.changeEmployeePin(
        employeeCode: code,
        currentPin: currentPin,
        newPin: newPin,
        kiosk: kiosk,
      );
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  Future<void> requestPasswordResetLive(String email) =>
      _live.requestPasswordReset(email);

  Future<String?> startProductionJobLive({
    required BusinessUnit bu,
    required PartItem part,
    required OperationItem operation,
    required MachineItem machine,
    required bool isGroup,
    ProductionGroup? group,
    required bool isNewBatch,
    ProductionBatch? existingBatch,
  }) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      await _live.startJob(
        buId: bu.id,
        machineId: machine.id,
        partId: part.id,
        operationId: operation.id,
        isGroup: isGroup,
        isNewBatch: isNewBatch,
        existingBatchId: existingBatch?.id,
        groupId: group?.id,
      );
      await refreshLive();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> saveOrSubmitFpiLive({
    required ProductionJob job,
    required List<InspectionObservation> observations,
    required bool isDraft,
  }) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      await _live.submitFpi(
        job: job,
        observations: observations,
        isDraft: isDraft,
      );
      await refreshLive();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> decideInspectionLive({
    required InspectionReport report,
    required FpiStatus decision,
    required String remarks,
  }) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      await _live.decideFpi(
        reportId: report.id,
        decision: decision,
        remarks: remarks,
      );
      await refreshLive();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> submitProductionCompletionLive({
    required ProductionJob job,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    required bool closeBatch,
    String? remarks,
  }) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    final idem = const Uuid().v4();
    try {
      await _live.submitCompletion(
        jobId: job.id,
        totalQty: totalQty,
        rejectedQty: rejectedQty,
        reworkQty: reworkQty,
        closeBatch: closeBatch,
        remarks: remarks,
        isResubmit: job.status == JobStatus.returned,
        idempotencyKey: idem,
      );
      await refreshLive();
      return null;
    } catch (e) {
      if (_isTransientNetworkError(e)) {
        OfflineOutbox.enqueue(OfflineOutboxItem(
          idempotencyKey: idem,
          actionType: 'production_submit',
          createdAtIso: DateTime.now().toIso8601String(),
          payload: {
            'job_id': job.id,
            'total_qty': totalQty,
            'rejected_qty': rejectedQty,
            'rework_qty': reworkQty,
            'close_batch': closeBatch,
            'remarks': remarks,
            'is_resubmit': job.status == JobStatus.returned,
          },
        ));
        state = state.copyWith(
          isLiveLoading: false,
          connectionMode: ConnectionMode.offline,
        );
        return 'No internet connection. Submission saved safely on this device and will sync automatically when online.';
      }
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> approveProductionJobLive(String jobId) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      await _live.approveProduction(jobId);
      await refreshLive();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> returnProductionJobLive(String jobId, String reason) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      await _live.returnProduction(jobId, reason);
      await refreshLive();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> toggleBusinessUnitLive(BusinessUnit bu, bool activate) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      await _live.toggleBusinessUnit(bu.id, activate);
      await refreshLive();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> createDeviceInviteLive(String buId, String label) async {
    try {
      return await _live.createDeviceInvite(buId, label);
    } catch (e) {
      state = state.copyWith(liveError: e.toString());
      return null;
    }
  }

  Future<String?> setDeviceStatusLive(String deviceId, String status, String reason) async {
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      await _live.setDeviceStatus(deviceId, status, reason);
      await refreshLive();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return msg;
    }
  }

  Future<String?> resetDemoDataLive() async {
    if (AppConfig.environment != AppEnv.dev) {
      return 'Reset Demo Data is disabled outside DEVELOPMENT mode.';
    }
    state = state.copyWith(isLiveLoading: true, clearLiveError: true);
    try {
      final restored = await _live.resetDemoData();
      await refreshLive();
      return 'Restored $restored baseline jobs.';
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(isLiveLoading: false, liveError: msg);
      return 'ERROR: $msg';
    }
  }

  /// Start production with **New Batch** (ALWAYS fresh FPI!) or **Continue Existing Batch**.
  ProductionJob startProductionJob({
    required BusinessUnit bu,
    required PartItem part,
    required OperationItem operation,
    required MachineItem machine,
    required bool isGroup,
    ProductionGroup? group,
    required bool isNewBatch,
    ProductionBatch? existingBatch,
    required bool isNewSetup,
  }) {
    if (!PermissionService.has(state.session, AppPermission.startProduction)) {
      throw StateError('Permission denied: startProduction.');
    }
    if (!BusinessRules.canStartJobOnBusinessUnit(bu)) {
      throw StateError('Cannot start production on inactive business unit.');
    }

    final emp = state.activeEmployee!;
    final now = _now();
    final shiftInfo = BusinessRules.resolveIstShift(now);

    // Stage 1.3: Machine-level production ownership guard!
    // One physical machine activity must have one authoritative active job.
    final conflicting = BusinessRules.findConflictingActiveJobOnMachine(
      allJobs: state.jobs,
      machineId: machine.id,
    );
    if (conflicting != null) {
      throw StateError(
        'Production is already active on this machine (${machine.machineNumber} — ${conflicting.jobCode}, ${conflicting.displayBatchNumber}).',
      );
    }

    final setupCode = isNewSetup
        ? 'STP-${2400 + state.jobSeq}'
        : (machine.activeSetupCode ?? 'STP-${2400 + state.jobSeq}');

    // Anti-bypass: cannot start replacement batch against an unresolved Quality Hold setup!
    if (isNewBatch) {
      final hold = BatchService.findUnresolvedHoldOnSetup(
        allBatches: state.batches,
        machineId: machine.id,
        setupCode: setupCode,
      );
      if (hold != null) {
        throw StateError(
          'Unresolved Quality Hold on setup $setupCode (${hold.displayBatchNumber}). Resolve hold before starting a replacement batch.',
        );
      }
    }

    ProductionBatch targetBatch;
    List<ProductionBatch> updatedBatches;
    int nextBatchSeq = state.batchSeq;

    if (isNewBatch) {
      targetBatch = BatchService.createNewBatch(
        now: now,
        operationalDate: shiftInfo.operationalDate,
        sequenceNumber: state.batchSeq,
        bu: bu,
        machine: machine,
        part: part,
        operation: operation,
        setupCode: setupCode,
        templateRevision: 'T01',
        createdBy: emp,
      );
      updatedBatches = [targetBatch, ...state.batches];
      nextBatchSeq++;
    } else {
      if (existingBatch == null ||
          !BatchService.isCompatibleForContinuation(
            batch: existingBatch,
            buId: bu.id,
            machineId: machine.id,
            partId: part.id,
            operationId: operation.id,
            drawingRevision: part.drawingRevision,
          )) {
        throw StateError('Selected batch is incompatible or closed.');
      }
      targetBatch = existingBatch;
      updatedBatches = [...state.batches];
    }

    final seq = state.jobSeq;
    final initialFpi = BatchService.initialFpiStatusForJob(
      isNewBatch: isNewBatch,
      operationRequiresInspection: operation.inspectionRequired,
      existingBatch: isNewBatch ? null : targetBatch,
    );

    final job = ProductionJob(
      id: 'job-$seq',
      jobCode: 'JB-$seq',
      buId: bu.id,
      batchId: targetBatch.id,
      displayBatchNumber: targetBatch.displayBatchNumber,
      employeeId: emp.id,
      employeeCode: emp.code,
      employeeName: emp.name,
      machineId: machine.id,
      machineNumber: machine.machineNumber,
      partId: part.id,
      partNumber: part.partNumber,
      partName: part.partName,
      customerName: part.customerName,
      operationId: operation.id,
      operationName: operation.name,
      drawingNumber: part.drawingNumber,
      drawingRevision: part.drawingRevision,
      ratePaiseSnapshot: operation.ratePaise,
      rateRevisionNo: operation.rateRevisionNo,
      setupCode: targetBatch.setupCode,
      isNewSetup: isNewSetup,
      shiftType: shiftInfo.shift,
      shiftDate: shiftInfo.operationalDate,
      startedAt: now,
      isGroup: isGroup && group != null,
      groupName: isGroup ? group?.name : null,
      groupMembers: isGroup && group != null ? group.members : const [],
      status: targetBatch.status == BatchStatus.qualityHold
          ? JobStatus.onHold
          : JobStatus.active,
      fpiStatus: initialFpi,
      isOfflinePending: state.isOffline,
    );

    updatedBatches = updatedBatches.map((b) {
      if (b.id != targetBatch.id) return b;
      return b.copyWith(
        associatedJobIds: [...b.associatedJobIds, job.id],
        inspectionStatus: isNewBatch ? initialFpi : b.inspectionStatus,
      );
    }).toList();

    recordRecentPart(part.id);

    state = state.copyWith(
      batches: updatedBatches,
      jobs: [job, ...state.jobs],
      batchSeq: nextBatchSeq,
      jobSeq: seq + 1,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: '${emp.name} (${emp.code})',
          action: isNewBatch ? 'BATCH_CREATED' : 'BATCH_CONTINUED',
          detail:
              '${job.jobCode} • ${targetBatch.displayBatchNumber} on ${machine.machineNumber} (${part.partNumber}).',
        ),
        ...state.auditLog,
      ],
    );
    return job;
  }

  /// Submit or save draft FPI. Reinspection creates a NEW linked attempt
  /// preserving all previous inspection history!
  void saveOrSubmitFpi({
    required ProductionJob job,
    required List<InspectionObservation> observations,
    required bool isDraft,
    String? previousAttemptId,
  }) {
    if (!PermissionService.has(
      state.session,
      AppPermission.submitFpiObservations,
    )) {
      throw StateError('Permission denied: submitFpiObservations.');
    }

    final existingForJob = state.inspections
        .where((r) => r.jobId == job.id && r.batchId == job.batchId)
        .toList();
    final attemptNo = previousAttemptId != null
        ? (existingForJob.length + 1)
        : (existingForJob.isEmpty ? 1 : existingForJob.first.attemptNo);

    final now = _now();
    final hasNg = observations.any((o) => o.param.isMandatory && o.isOk == false);
    final newStatus = isDraft
        ? FpiStatus.draft
        : (hasNg ? FpiStatus.qualityHold : FpiStatus.pendingQualityApproval);
    final seq = state.fpiSeq;

    final report = InspectionReport(
      id: 'fpi-$seq',
      reportCode: 'FPI-2612-${seq.toString().padLeft(3, '0')}',
      jobId: job.id,
      jobCode: job.jobCode,
      batchId: job.batchId,
      displayBatchNumber: job.displayBatchNumber,
      setupCode: job.setupCode,
      employeeName: job.employeeName,
      employeeCode: job.employeeCode,
      buId: job.buId,
      machineNumber: job.machineNumber,
      partNumber: job.partNumber,
      partName: job.partName,
      customerName: job.customerName,
      operationName: job.operationName,
      drawingNumber: job.drawingNumber,
      drawingRevision: job.drawingRevision,
      templateRevision: 'T01',
      status: newStatus,
      observations: observations,
      submittedAt: now,
      hasNg: hasNg,
      attemptNo: attemptNo,
      previousAttemptId: previousAttemptId,
      remarks: isDraft
          ? 'Draft saved — incomplete.'
          : (hasNg
              ? 'Mandatory NG observation detected — placed on Quality Hold.'
              : null),
    );

    // Replace existing draft if updating draft; otherwise append linked attempt!
    final retained = isDraft && previousAttemptId == null
        ? state.inspections
            .where((r) => !(r.jobId == job.id && r.status == FpiStatus.draft))
            .toList()
        : state.inspections;

    final updatedBatches = state.batches.map((b) {
      if (b.id != job.batchId) return b;
      return b.copyWith(
        inspectionStatus: newStatus,
        status: hasNg && !isDraft ? BatchStatus.qualityHold : b.status,
      );
    }).toList();

    final updatedJobs = state.jobs.map((j) {
      if (j.id != job.id) return j;
      return j.copyWith(
        fpiStatus: newStatus,
        status: hasNg && !isDraft ? JobStatus.onHold : j.status,
        exceptionFlags: hasNg && !isDraft
            ? {...j.exceptionFlags, 'NG Observation', 'Quality Hold'}.toList()
            : j.exceptionFlags,
      );
    }).toList();

    state = state.copyWith(
      inspections: [report, ...retained],
      batches: updatedBatches,
      jobs: updatedJobs,
      fpiSeq: seq + 1,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: job.employeeName,
          action: isDraft
              ? 'FPI_DRAFT_SAVED'
              : (hasNg ? 'FPI_HOLD_AUTO' : 'FPI_SUBMITTED'),
          detail:
              '${report.reportCode} (Attempt $attemptNo) • ${job.displayBatchNumber} (${job.machineNumber}).',
        ),
        ...state.auditLog,
      ],
    );
  }

  /// Strict Quality Supervisor decision with hard NG & duplicate approval lockout.
  bool decideInspection({
    required InspectionReport report,
    required FpiStatus decision,
    required String remarks,
  }) {
    final requiredPerm = switch (decision) {
      FpiStatus.approved => AppPermission.approveFpi,
      FpiStatus.rejected => AppPermission.rejectFpi,
      FpiStatus.reinspectionRequired => AppPermission.requestReinspection,
      _ => AppPermission.manageQualityHolds,
    };
    if (!PermissionService.has(state.session, requiredPerm)) return false;
    if (!state.isBuAllowedForSession(report.buId)) return false;

    // Fetch latest persisted report to guard against duplicate concurrent decisions.
    final current =
        state.inspections.where((r) => r.id == report.id).firstOrNull;
    if (current == null) return false;

    if (decision == FpiStatus.approved) {
      final err = BusinessRules.validateFpiApproval(current);
      if (err != null) return false; // Hard block on NG / incomplete / duplicate!
    } else if (current.status == FpiStatus.approved) {
      return false; // Approved FPI is immutable read-only!
    }

    final now = _now();
    final actor = state.session?.fullName ?? 'Quality Supervisor';

    final updatedInspections = state.inspections.map((r) {
      if (r.id != report.id) return r;
      return r.copyWith(
        status: decision,
        remarks: remarks.isEmpty ? r.remarks : remarks,
        decidedBy: actor,
        decidedAt: now,
      );
    }).toList();

    final updatedBatches = state.batches.map((b) {
      if (b.id != report.batchId) return b;
      return b.copyWith(
        inspectionStatus: decision,
        status: decision == FpiStatus.approved
            ? BatchStatus.open
            : (decision == FpiStatus.rejected ||
                    decision == FpiStatus.qualityHold
                ? BatchStatus.qualityHold
                : b.status),
      );
    }).toList();

    final updatedJobs = state.jobs.map((j) {
      if (j.batchId != report.batchId) return j;
      if (decision == FpiStatus.approved) {
        return j.copyWith(
          fpiStatus: FpiStatus.approved,
          status: j.status == JobStatus.onHold && j.totalQty > 0
              ? JobStatus.submitted
              : (j.status == JobStatus.onHold ? JobStatus.active : j.status),
        );
      }
      return j.copyWith(
        fpiStatus: decision,
        status: decision == FpiStatus.rejected ||
                decision == FpiStatus.qualityHold
            ? JobStatus.onHold
            : j.status,
        remarks: remarks.isEmpty ? j.remarks : remarks,
      );
    }).toList();

    state = state.copyWith(
      inspections: updatedInspections,
      batches: updatedBatches,
      jobs: updatedJobs,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: actor,
          action: 'FPI_${decision.key.toUpperCase()}',
          detail:
              '${report.reportCode} (${report.displayBatchNumber}): $remarks',
        ),
        ...state.auditLog,
      ],
    );
    return true;
  }

  /// Complete job submission with duplicate-tap protection and optional batch closure.
  /// Returns null on success or an error message on validation/closure block.
  String? submitProductionCompletion({
    required ProductionJob job,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    required bool closeBatch,
    String? rejectionReason,
    String? remarks,
  }) {
    if (!PermissionService.has(
      state.session,
      AppPermission.submitProductionQuantity,
    )) {
      return 'Permission denied: submitProductionQuantity.';
    }
    if (_submittedJobLock.contains(job.id) && job.status == JobStatus.submitted) {
      return 'Duplicate submission blocked — already submitted.';
    }
    final err = BusinessRules.validateQuantities(
      totalQty: totalQty,
      rejectedQty: rejectedQty,
      reworkQty: reworkQty,
    );
    if (err != null) return err;

    final batch = state.batches.where((b) => b.id == job.batchId).firstOrNull;
    if (closeBatch && batch != null) {
      final closeErr = BatchService.validateBatchClosure(
        batch: batch,
        allJobs: state.jobs,
        closingJobId: job.id,
      );
      if (closeErr != null) return closeErr;
    }

    final now = _now();
    _submittedJobLock.add(job.id);

    final updatedBatches = closeBatch && batch != null
        ? state.batches
            .map((b) => b.id == batch.id
                ? b.copyWith(
                    status: BatchStatus.closed,
                    closedAt: now,
                    closedBy: job.employeeName,
                  )
                : b)
            .toList()
        : state.batches;

    final updatedJobs = state.jobs.map((j) {
      if (j.id != job.id) return j;
      final isOnHold = j.fpiStatus == FpiStatus.qualityHold ||
          j.fpiStatus == FpiStatus.rejected;
      return j.copyWith(
        totalQty: totalQty,
        rejectedQty: rejectedQty,
        reworkQty: reworkQty,
        rejectionReason: rejectionReason,
        remarks: remarks,
        submittedAt: now,
        status: isOnHold ? JobStatus.onHold : JobStatus.submitted,
        isOfflinePending: state.isOffline || j.isOfflinePending,
      );
    }).toList();

    state = state.copyWith(
      batches: updatedBatches,
      jobs: updatedJobs,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: job.employeeName,
          action: closeBatch
              ? 'PROD_SUBMITTED_BATCH_CLOSED'
              : (state.isOffline ? 'PROD_QUEUED_OFFLINE' : 'PROD_SUBMITTED'),
          detail:
              '${job.jobCode} (${job.displayBatchNumber}): Total $totalQty, Rej $rejectedQty, Rework $reworkQty.',
        ),
        ...state.auditLog,
      ],
    );
    return null;
  }

  /// Resubmit a returned job preserving its previous quantity & version history.
  String? resubmitReturnedJob({
    required ProductionJob job,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    String? remarks,
  }) {
    if (job.status != JobStatus.returned) {
      return 'Only returned entries can be resubmitted.';
    }
    final err = BusinessRules.validateQuantities(
      totalQty: totalQty,
      rejectedQty: rejectedQty,
      reworkQty: reworkQty,
    );
    if (err != null) return err;

    final now = _now();
    final updatedJobs = state.jobs.map((j) {
      if (j.id != job.id) return j;
      return j.copyWith(
        previousSubmittedQty: j.totalQty,
        submissionVersion: j.submissionVersion + 1,
        totalQty: totalQty,
        rejectedQty: rejectedQty,
        reworkQty: reworkQty,
        remarks: remarks,
        submittedAt: now,
        status: JobStatus.submitted,
      );
    }).toList();

    state = state.copyWith(
      jobs: updatedJobs,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: job.employeeName,
          action: 'PROD_RESUBMITTED',
          detail:
              '${job.jobCode} v${job.submissionVersion + 1}: ${job.totalQty} → $totalQty Nos.',
        ),
        ...state.auditLog,
      ],
    );
    return null;
  }

  bool approveProductionJobById(String jobId) {
    final job = state.jobs.where((j) => j.id == jobId).firstOrNull;
    if (job == null) return false;
    return approveProductionJob(job);
  }

  bool approveProductionJob(ProductionJob job) {
    if (!PermissionService.has(
      state.session,
      AppPermission.approveProductionQuantity,
    )) {
      return false;
    }
    if (!state.isBuAllowedForSession(job.buId)) return false;

    final canFinalize = BusinessRules.canFinalizeEarnings(
      supervisorApproved: true,
      qualityCleared: job.fpiStatus == FpiStatus.approved,
      hasQualityHold: job.fpiStatus == FpiStatus.qualityHold ||
          job.fpiStatus == FpiStatus.rejected,
      hasValidRate: job.ratePaiseSnapshot > 0,
      hasValidGroup: !job.isGroup ||
          BusinessRules.validateGroupDistribution(job.groupMembers) == null,
      hasSyncConflict: false,
      isPeriodOpen: true,
    );
    if (!canFinalize) return false;

    final now = _now();
    final updatedJobs = state.jobs.map((j) {
      if (j.id != job.id) return j;
      return j.copyWith(status: JobStatus.approved);
    }).toList();

    state = state.copyWith(
      jobs: updatedJobs,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: state.session?.fullName ?? 'Supervisor',
          action: 'PROD_APPROVED',
          detail:
              '${job.jobCode} (${job.displayBatchNumber}) approved — ${job.totalQty} pcs.',
        ),
        ...state.auditLog,
      ],
    );
    return true;
  }

  bool returnProductionJobById(String jobId, String reason) {
    final job = state.jobs.where((j) => j.id == jobId).firstOrNull;
    if (job == null) return false;
    return returnProductionJob(job, reason);
  }

  bool returnProductionJob(ProductionJob job, String reason) {
    if (!PermissionService.has(
      state.session,
      AppPermission.returnProductionQuantity,
    )) {
      return false;
    }
    if (!state.isBuAllowedForSession(job.buId)) return false;

    final now = _now();
    final updatedJobs = state.jobs.map((j) {
      if (j.id != job.id) return j;
      return j.copyWith(
        status: JobStatus.returned,
        returnReason: reason,
        remarks: reason,
      );
    }).toList();

    state = state.copyWith(
      jobs: updatedJobs,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: state.session?.fullName ?? 'Supervisor',
          action: 'PROD_RETURNED',
          detail: '${job.jobCode} returned: $reason',
        ),
        ...state.auditLog,
      ],
    );
    return true;
  }

  bool toggleBusinessUnit(BusinessUnit bu, {required bool activate}) {
    if (!PermissionService.has(
      state.session,
      AppPermission.manageBusinessUnits,
    )) {
      return false;
    }
    final now = _now();
    final updated = state.businessUnits.map((b) {
      if (b.id != bu.id) return b;
      return b.copyWith(
        isActive: activate,
        lastUpdatedLabel: activate ? 'Activated (Demo)' : 'Deactivated (Demo)',
      );
    }).toList();

    state = state.copyWith(
      businessUnits: updated,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: state.session?.fullName ?? 'Plant Head',
          action: activate ? 'BU_ACTIVATED' : 'BU_DEACTIVATED',
          detail: '${bu.name} set to ${activate ? 'Active' : 'Inactive'}.',
        ),
        ...state.auditLog,
      ],
    );
    return true;
  }

  bool setDeviceStatus(RegisteredDevice device, String newStatus) {
    if (!PermissionService.has(state.session, AppPermission.manageDevices)) {
      return false;
    }
    final now = _now();
    final updated = state.devices.map((d) {
      if (d.id != device.id) return d;
      return d.copyWith(status: newStatus);
    }).toList();

    state = state.copyWith(
      devices: updated,
      auditLog: [
        AuditEntry(
          timestamp: now,
          actor: state.session?.fullName ?? 'Plant Head',
          action: 'DEVICE_${newStatus.toUpperCase()}',
          detail: '${device.deviceCode} (${device.deviceName}) -> $newStatus.',
        ),
        ...state.auditLog,
      ],
    );
    return true;
  }
}

final demoAppProvider = NotifierProvider<DemoAppNotifier, DemoAppState>(
  DemoAppNotifier.new,
);

/// Role & BU-scoped production jobs for dashboards and Report Centre.
final scopedJobsProvider = Provider.autoDispose<List<ProductionJob>>((ref) {
  final app = ref.watch(demoAppProvider);
  final session = app.session;
  if (session == null) return const [];
  if (session.isEmployee) {
    final empId = app.activeEmployee?.id;
    if (empId == null) return const [];
    return app.jobs
        .where((j) =>
            j.employeeId == empId ||
            j.groupMembers.any((m) => m.employeeId == empId))
        .toList(growable: false);
  }
  return app.jobs
      .where((j) => app.isBuAllowedForSession(j.buId))
      .toList(growable: false);
});

/// Role & BU-scoped FPI reports for Quality Dashboard and Report Centre.
final scopedInspectionsProvider =
    Provider.autoDispose<List<InspectionReport>>((ref) {
  final app = ref.watch(demoAppProvider);
  final session = app.session;
  if (session == null) return const [];
  if (session.isEmployee) {
    final empId = app.activeEmployee?.id;
    if (empId == null) return const [];
    final myJobIds = app.jobs
        .where((j) =>
            j.employeeId == empId ||
            j.groupMembers.any((m) => m.employeeId == empId))
        .map((j) => j.id)
        .toSet();
    return app.inspections
        .where((r) => myJobIds.contains(r.jobId))
        .toList(growable: false);
  }
  return app.inspections
      .where((r) => app.isBuAllowedForSession(r.buId))
      .toList(growable: false);
});

// -----------------------------------------------------------------------------
// STRICT ROLE-SCOPED SELECTORS (autoDispose — cleared on logout/role switch!)
// -----------------------------------------------------------------------------

final quantityOnlyJobsProvider =
    Provider.autoDispose<List<QuantityOnlyJobView>>((ref) {
  final app = ref.watch(demoAppProvider);
  final session = app.session;
  if (session == null ||
      !(PermissionService.has(
              session, AppPermission.viewAssignedBuProduction) ||
          PermissionService.has(
              session, AppPermission.viewAllActiveBuProduction))) {
    return const [];
  }
  return app.jobs
      .where((j) => app.isBuAllowedForSession(j.buId))
      .map(QuantityOnlyJobView.fromJob)
      .toList(growable: false);
});

final qualityOnlyInspectionsProvider =
    Provider.autoDispose<List<QualityInspectionView>>((ref) {
  final app = ref.watch(demoAppProvider);
  final session = app.session;
  if (session == null ||
      !PermissionService.has(session, AppPermission.viewQualityStatus)) {
    return const [];
  }
  final now = ref.read(businessClockProvider).now();
  return app.inspections
      .where((r) => app.isBuAllowedForSession(r.buId))
      .map((r) {
        final linkedJob = app.jobs.where((j) => j.id == r.jobId).firstOrNull;
        final ctqFails = r.observations
            .where((o) => o.param.isCtq && o.isOk == false)
            .length;
        final prev = app.inspections
            .where((other) => other.batchId == r.batchId && other.attemptNo < r.attemptNo)
            .toList();
        return QualityInspectionView(
          report: r,
          waitingMinutes: now.difference(r.submittedAt).inMinutes.clamp(0, 9999),
          ctqFailureCount: ctqFails,
          affectedQty: linkedJob?.totalQty ?? 0,
          rejectedQty: linkedJob?.rejectedQty ?? 0,
          reworkQty: linkedJob?.reworkQty ?? 0,
          previousAttempts: prev,
        );
      })
      .toList(growable: false);
});

/// Company-wide financial jobs strictly scoped to **active** BUs for current KPIs
/// (inactive historical fixtures excluded unless explicitly requested!).
final companyActiveFinancialJobsProvider =
    Provider.autoDispose<List<ProductionJob>>((ref) {
  final app = ref.watch(demoAppProvider);
  final session = app.session;
  if (!PermissionService.canViewCompanyFinancials(session)) return const [];
  return app.jobs
      .where((j) =>
          app.isBuAllowedForSession(j.buId) &&
          (app.buById(j.buId)?.isActive ?? false))
      .toList(growable: false);
});

/// All authorized financial jobs INCLUDING historical inactive BUs (Plant Head comparison only).
final companyFinancialJobsProvider =
    Provider.autoDispose<List<ProductionJob>>((ref) {
  final app = ref.watch(demoAppProvider);
  final session = app.session;
  if (!PermissionService.canViewCompanyFinancials(session)) return const [];
  return app.jobs
      .where((j) => app.isBuAllowedForSession(j.buId))
      .toList(growable: false);
});

/// Personal-only employee jobs selector.
final employeeOwnJobsProvider =
    Provider.autoDispose<List<ProductionJob>>((ref) {
  final app = ref.watch(demoAppProvider);
  final session = app.session;
  if (session == null || !session.isEmployee || session.employeeId == null) {
    return const [];
  }
  final empId = session.employeeId!;
  return app.jobs
      .where((j) => EarningsAggregationService.jobBelongsToEmployee(j, empId))
      .toList(growable: false);
});

/// Audit logs selector — Plant Head ONLY.
final auditLogsProvider = Provider.autoDispose<List<AuditEntry>>((ref) {
  final app = ref.watch(demoAppProvider);
  if (!PermissionService.has(app.session, AppPermission.viewAuditLogs)) {
    return const [];
  }
  return app.auditLog;
});
