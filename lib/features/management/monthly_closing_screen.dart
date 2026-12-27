/// Real Monthly Earnings Closing screen (Plant Head only).
/// Pre-close checklist, blocking safeguards, period lock, audited reopen,
/// and closure history backed by Supabase RPCs.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import 'management_shell.dart';

class MonthlyClosingScreen extends ConsumerStatefulWidget {
  const MonthlyClosingScreen({super.key});

  @override
  ConsumerState<MonthlyClosingScreen> createState() =>
      _MonthlyClosingScreenState();
}

class _MonthlyClosingScreenState extends ConsumerState<MonthlyClosingScreen> {
  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  late int _year = DateTime.now().year;
  late int _month = DateTime.now().month;
  Map<String, dynamic>? _summary;
  bool _loading = true;
  bool _acting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  double _num(dynamic v) =>
      v is num ? v.toDouble() : (double.tryParse('${v ?? 0}') ?? 0);

  int _int(dynamic v) =>
      v is num ? v.toInt() : (int.tryParse('${v ?? 0}') ?? 0);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    if (AppConfig.isDemo) {
      setState(() {
        _summary = {
          'period_exists': true,
          'year': _year,
          'month': _month,
          'status': 'open',
          'approved_direct': 0,
          'approved_contract': 0,
          'approved_total': 0,
          'approved_count': 0,
          'pending_qc_count': 0,
          'pending_qc_amount': 0,
          'pending_supervisor_count': 0,
          'pending_supervisor_amount': 0,
          'quality_hold_count': 0,
          'quality_hold_amount': 0,
          'returned_count': 0,
          'returned_amount': 0,
          'active_jobs_count': 0,
          'blocking_count': 0,
          'can_close': false,
          'periods': const [],
          'history': const [],
        };
        _loading = false;
      });
      return;
    }
    try {
      final res = await ref
          .read(liveBackendServiceProvider)
          .fetchMonthlyClosingSummary(_year, _month);
      if (mounted) {
        setState(() {
          _summary = res;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _promptCloseOrReopen({required bool isClose}) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isClose
              ? 'Close ${_monthNames[_month - 1]} $_year?'
              : 'Reopen ${_monthNames[_month - 1]} $_year?',
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isClose
                    ? 'Closing this period locks all approved earnings entries for HR payroll export. You cannot modify approved records inside a closed month without reopening.'
                    : 'Reopening a closed earning period unlocks its earnings rows and is permanently recorded in the audit trail. Enter a detailed reason (minimum 5 characters).',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 3,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: isClose ? 'Closing remarks' : 'Reason for reopening',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: isClose ? AppColors.navy : const Color(0xFFB45309),
            ),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(isClose ? 'Close & Lock Month' : 'Reopen Month'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || !mounted) return;
    if (reason.length < 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter at least 5 characters for audit trail.'),
          backgroundColor: AppColors.red,
        ),
      );
      return;
    }

    setState(() => _acting = true);
    final live = ref.read(liveBackendServiceProvider);
    final err = isClose
        ? await live.closeMonthlyPeriod(_year, _month, reason)
        : await live.reopenMonthlyPeriod(_year, _month, reason);
    if (!mounted) return;
    setState(() => _acting = false);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.red),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(isClose
            ? '${_monthNames[_month - 1]} $_year closed and locked.'
            : '${_monthNames[_month - 1]} $_year reopened.'),
        backgroundColor: AppColors.green,
      ),
    );
    await _load();
    await ref.read(demoAppProvider.notifier).refreshLive(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final status = (s?['status'] ?? 'open').toString();
    final isClosed = status == 'closed';
    final canClose = s?['can_close'] == true;
    final blocking = _int(s?['blocking_count']);
    final history = (s?['history'] as List? ?? const []);

    return ManagementScaffold(
      pageTitle: 'Monthly Earnings Closing',
      activeRoute: '/management/monthly-closing',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Controls row
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<int>(
                        key: ValueKey('mc_m_$_month'),
                        initialValue: _month,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Month',
                          isDense: true,
                        ),
                        items: List.generate(
                          12,
                          (i) => DropdownMenuItem(
                            value: i + 1,
                            child: Text(_monthNames[i]),
                          ),
                        ),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _month = v);
                            _load();
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 120,
                      child: DropdownButtonFormField<int>(
                        key: ValueKey('mc_y_$_year'),
                        initialValue: _year,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Year',
                          isDense: true,
                        ),
                        items: [
                          for (var y = 2025; y <= 2030; y++)
                            DropdownMenuItem(value: y, child: Text('$y')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _year = v);
                            _load();
                          }
                        },
                      ),
                    ),
                    IconButton.outlined(
                      tooltip: 'Refresh checklist',
                      onPressed: _loading ? null : _load,
                      icon: const Icon(Icons.refresh),
                    ),
                    if (s != null)
                      StatusPill(
                        label: status.toUpperCase(),
                        icon: isClosed
                            ? Icons.lock_outline
                            : Icons.lock_open_outlined,
                        color: isClosed
                            ? AppColors.green
                            : (status == 'reopened'
                                ? const Color(0xFFB45309)
                                : AppColors.blue),
                        backgroundColor: isClosed
                            ? AppColors.greenSoft
                            : (status == 'reopened'
                                ? AppColors.orangeSoft
                                : AppColors.blueSoft),
                      ),
                    if (s != null && isClosed && !AppConfig.isDemo)
                      OutlinedButton.icon(
                        onPressed:
                            _acting ? null : () => _promptCloseOrReopen(isClose: false),
                        icon: const Icon(Icons.lock_open, size: 17),
                        label: const Text('Reopen Period'),
                      )
                    else if (s != null && !isClosed && !AppConfig.isDemo)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.navy,
                        ),
                        onPressed: (_acting || !canClose)
                            ? null
                            : () => _promptCloseOrReopen(isClose: true),
                        icon: const Icon(Icons.lock_outline, size: 17),
                        label: Text(
                          _acting ? 'Closing...' : 'Close & Lock Month',
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            if (_loading)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Card(
                color: AppColors.redSoft,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!, style: const TextStyle(color: AppColors.red)),
                ),
              )
            else if (s != null) ...[
              if (blocking > 0 && !isClosed)
                InfoNoticeBar(
                  message:
                      '$blocking pending/hold/returned earnings record(s) must be resolved before ${_monthNames[_month - 1]} $_year can be closed and locked.',
                  color: const Color(0xFFB45309),
                  backgroundColor: AppColors.orangeSoft,
                  icon: Icons.warning_amber_rounded,
                )
              else if (isClosed)
                InfoNoticeBar(
                  message:
                      'Closed & locked${s['closed_by_name'] != null ? ' by ${s['closed_by_name']}' : ''}. Approved earnings are frozen for HR payroll export.',
                  color: AppColors.green,
                  backgroundColor: AppColors.greenSoft,
                  icon: Icons.verified_outlined,
                ),
              const SizedBox(height: 14),

              // Approved Payable Summary
              LayoutBuilder(
                builder: (context, c) {
                  final cols = c.maxWidth >= 900 ? 3 : 1;
                  final w = (c.maxWidth - (cols - 1) * 12) / cols;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: w,
                        child: KpiCard(
                          title: 'Approved Direct Payable',
                          value: AppFormatters.inrFromPaise(
                            (_num(s['approved_direct']) * 100).round(),
                          ),
                          subtitle: 'Company payroll only',
                          icon: Icons.account_balance_wallet_outlined,
                          accent: AppColors.green,
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: KpiCard(
                          title: 'Approved Contractor Payable',
                          value: AppFormatters.inrFromPaise(
                            (_num(s['approved_contract']) * 100).round(),
                          ),
                          subtitle: 'Separate from direct payroll',
                          icon: Icons.handshake_outlined,
                          accent: AppColors.blue,
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: KpiCard(
                          title: 'Total Approved Earnings',
                          value: AppFormatters.inrFromPaise(
                            (_num(s['approved_total']) * 100).round(),
                          ),
                          subtitle: '${_int(s['approved_count'])} approved entries',
                          icon: Icons.currency_rupee,
                          accent: AppColors.navy,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),

              // Pre-Close Verification Checklist
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Pre-Close Verification Checklist',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const Divider(height: 18),
                      _checkRow(
                        'Pending Quality Approvals',
                        _int(s['pending_qc_count']),
                        _num(s['pending_qc_amount']),
                        blocking: true,
                      ),
                      _checkRow(
                        'Pending Supervisor Quantity Approvals',
                        _int(s['pending_supervisor_count']),
                        _num(s['pending_supervisor_amount']),
                        blocking: true,
                      ),
                      _checkRow(
                        'Quality Hold Records',
                        _int(s['quality_hold_count']),
                        _num(s['quality_hold_amount']),
                        blocking: true,
                      ),
                      _checkRow(
                        'Returned for Correction',
                        _int(s['returned_count']),
                        _num(s['returned_amount']),
                        blocking: true,
                      ),
                      _checkRow(
                        'Open Active Jobs (Not Yet Submitted)',
                        _int(s['active_jobs_count']),
                        0,
                        blocking: false,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Audit History
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Closing / Reopen Audit History (${history.length})',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (history.isEmpty)
                        const Text(
                          'No close or reopen actions recorded for this month yet.',
                          style: TextStyle(color: AppColors.textSecondary),
                        )
                      else
                        for (final h in history)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              h['action'] == 'closed'
                                  ? Icons.lock_outline
                                  : Icons.lock_open_outlined,
                              color: h['action'] == 'closed'
                                  ? AppColors.green
                                  : const Color(0xFFB45309),
                            ),
                            title: Text(
                              '${(h['action'] ?? '').toString().toUpperCase()} by ${h['performed_by_name'] ?? 'Plant Head'}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              '${h['reason'] ?? ''} • ${h['performed_at'] ?? ''}',
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _checkRow(
    String label,
    int count,
    double amount, {
    required bool blocking,
  }) {
    final ok = count == 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(
            ok
                ? Icons.check_circle_outline
                : (blocking ? Icons.cancel_outlined : Icons.info_outline),
            color: ok
                ? AppColors.green
                : (blocking ? AppColors.red : const Color(0xFFB45309)),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
          if (amount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                AppFormatters.inrFromPaise((amount * 100).round()),
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          StatusPill(
            label: ok ? 'Clear (0)' : '$count open',
            icon: ok ? Icons.check : Icons.warning_amber_rounded,
            color: ok
                ? AppColors.green
                : (blocking ? AppColors.red : const Color(0xFFB45309)),
            backgroundColor: ok
                ? AppColors.greenSoft
                : (blocking ? AppColors.redSoft : AppColors.orangeSoft),
          ),
        ],
      ),
    );
  }
}
