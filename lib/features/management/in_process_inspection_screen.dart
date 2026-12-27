/// In-Process Inspection Role Dashboard (Zero Financial Access!).
///
/// Allows In-Process Inspectors (and Quality Supervisors / Plant Head) to:
///  - Monitor active shop-floor jobs in their assigned Business Unit
///  - Log periodic in-process quality checks (OK / NG / Rework / Hold)
///  - View engineering drawings & SOPs
///  - Review recent in-process inspection history
///  - Strictly ZERO piece rates, earnings, or labour cost values!
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/security/rbac.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../domain/entities/entities.dart';
import 'management_shell.dart';

class InProcessInspectionDashboardScreen extends ConsumerStatefulWidget {
  const InProcessInspectionDashboardScreen({super.key});

  @override
  ConsumerState<InProcessInspectionDashboardScreen> createState() =>
      _InProcessInspectionDashboardScreenState();
}

class _InProcessInspectionDashboardScreenState
    extends ConsumerState<InProcessInspectionDashboardScreen> {
  List<Map<String, dynamic>> _checks = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    if (AppConfig.isDemo) {
      setState(() {
        _checks = const [];
        _loading = false;
      });
      return;
    }
    try {
      final rows = await ref
          .read(liveBackendServiceProvider)
          .fetchInProcessInspections();
      if (mounted) {
        setState(() {
          _checks = rows;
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

  Future<void> _openLogDialog({ProductionJob? job}) async {
    final app = ref.read(demoAppProvider);
    final activeJobs = app.jobs
        .where((j) =>
            j.status == JobStatus.active ||
            j.status == JobStatus.submitted ||
            j.status == JobStatus.onHold)
        .toList();

    String? selectedJobId = job?.id ?? activeJobs.firstOrNull?.id;
    String result = 'ok';
    final qtyCtrl = TextEditingController(text: '1');
    final dimCtrl = TextEditingController();
    final remCtrl = TextEditingController();
    bool ctqChecked = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Log In-Process Inspection'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (activeJobs.isNotEmpty)
                    DropdownButtonFormField<String?>(
                      initialValue: selectedJobId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Active Job / Machine',
                        isDense: true,
                      ),
                      items: activeJobs
                          .map((j) => DropdownMenuItem<String?>(
                                value: j.id,
                                child: Text(
                                  '${j.machineNumber} • ${j.partNumber} (${j.displayBatchNumber})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (v) => setDlg(() => selectedJobId = v),
                    ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: result,
                    decoration: const InputDecoration(
                      labelText: 'Inspection Result *',
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'ok', child: Text('OK — Within Tolerance')),
                      DropdownMenuItem(value: 'ng', child: Text('NG — Out of Tolerance')),
                      DropdownMenuItem(value: 'rework', child: Text('Rework Required')),
                      DropdownMenuItem(value: 'hold', child: Text('Quality Hold')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDlg(() => result = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Sample Qty Checked',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: dimCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Dimension / Reading Summary (optional)',
                      hintText: 'e.g. Bore Ø55.12 mm OK',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: remCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Inspector Remarks',
                      isDense: true,
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: ctqChecked,
                    onChanged: (v) => setDlg(() => ctqChecked = v ?? true),
                    title: const Text('CTQ parameters verified'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor:
                    result == 'ok' ? AppColors.green : AppColors.navy,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.check_circle_outline, size: 17),
              label: const Text('Save Check'),
            ),
          ],
        ),
      ),
    );

    final sampleQty = int.tryParse(qtyCtrl.text.trim()) ?? 1;
    final dimSummary = dimCtrl.text.trim();
    final remarks = remCtrl.text.trim();
    qtyCtrl.dispose();
    dimCtrl.dispose();
    remCtrl.dispose();

    if (confirmed != true || !mounted) return;
    if (AppConfig.isDemo) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved in preview mode.')),
      );
      return;
    }
    final err = await ref
        .read(liveBackendServiceProvider)
        .submitInProcessInspection({
      if (selectedJobId != null) 'job_id': selectedJobId,
      'result': result,
      'sample_qty': sampleQty,
      'ctq_checked': ctqChecked,
      'dimension_summary': dimSummary,
      'remarks': remarks,
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(err ?? 'In-process inspection check logged.'),
        backgroundColor: err != null ? AppColors.red : AppColors.green,
      ),
    );
    if (err == null) await _load();
  }

  Future<void> _deleteCheck(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Inspection Check?'),
        content: const Text('Permanently remove this in-process inspection entry?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final err = await ref
        .read(liveBackendServiceProvider)
        .deleteMasterRecord('in_process_inspection', id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(err ?? 'Inspection entry deleted.'),
        backgroundColor: err != null ? AppColors.red : AppColors.green,
      ),
    );
    if (err == null) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final isPlantHead = app.session?.role == UserRole.plantHead;
    final activeJobs = app.jobs
        .where((j) =>
            j.status == JobStatus.active ||
            j.status == JobStatus.onHold ||
            j.status == JobStatus.submitted)
        .toList();
    final okCount = _checks.where((c) => c['result'] == 'ok').length;
    final issueCount = _checks
        .where((c) =>
            c['result'] == 'ng' ||
            c['result'] == 'hold' ||
            c['result'] == 'rework')
        .length;

    return ManagementScaffold(
      pageTitle: 'In-Process Inspection',
      activeRoute: '/management/in-process-inspection',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Live Process Quality Monitoring (Zero Financial Access)',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    if (PermissionService.has(
                        app.session, AppPermission.approveFpi))
                      OutlinedButton.icon(
                        onPressed: () => context.go('/management/qc/pending'),
                        icon: const Icon(Icons.hourglass_top_outlined, size: 17),
                        label: const Text('Pending FPI'),
                      ),
                    if (PermissionService.has(
                        app.session, AppPermission.viewDrawingsAndSops))
                      OutlinedButton.icon(
                        onPressed: () => context.go('/management/qc/drawings'),
                        icon: const Icon(Icons.description_outlined, size: 17),
                        label: const Text('Drawings & SOPs'),
                      ),
                    FilledButton.icon(
                      onPressed: () => _openLogDialog(),
                      icon: const Icon(Icons.add_task, size: 17),
                      label: const Text('Log Inspection Check'),
                    ),
                    IconButton.outlined(
                      tooltip: 'Refresh',
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 900 ? 4 : 2;
                final w = (c.maxWidth - (cols - 1) * 12) / cols;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Active Jobs',
                        value: '${activeJobs.length}',
                        subtitle: 'Available for checks',
                        icon: Icons.precision_manufacturing_outlined,
                        accent: AppColors.navy,
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Total Checks',
                        value: '${_checks.length}',
                        subtitle: 'Logged in-process',
                        icon: Icons.fact_check_outlined,
                        accent: AppColors.blue,
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'OK Checks',
                        value: '$okCount',
                        subtitle: 'Within tolerance',
                        icon: Icons.check_circle_outline,
                        accent: AppColors.green,
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'NG / Hold / Rework',
                        value: '$issueCount',
                        subtitle: 'Attention needed',
                        icon: Icons.warning_amber_outlined,
                        accent: AppColors.red,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Active Shop-Floor Jobs',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (activeJobs.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('No active jobs right now.'),
                      )
                    else
                      for (final j in activeJobs.take(15))
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                          leading: const CircleAvatar(
                            backgroundColor: AppColors.blueSoft,
                            child: Icon(Icons.precision_manufacturing_outlined,
                                color: AppColors.navy, size: 18),
                          ),
                          title: Text(
                            '${j.machineNumber} • ${j.partNumber} (${j.operationName})',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            'Batch ${j.displayBatchNumber} • Operator: ${j.employeeName} • FPI: ${j.fpiStatus.label}',
                          ),
                          trailing: OutlinedButton.icon(
                            onPressed: () => _openLogDialog(job: j),
                            icon: const Icon(Icons.rule, size: 16),
                            label: const Text('Check'),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Recent In-Process Inspection Log',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      Text(_error!, style: const TextStyle(color: AppColors.red))
                    else if (_checks.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('No in-process inspection checks recorded yet.'),
                      )
                    else
                      for (final c in _checks)
                        Builder(builder: (context) {
                          final res = (c['result'] ?? 'ok').toString();
                          final color = res == 'ok'
                              ? AppColors.green
                              : (res == 'rework'
                                  ? const Color(0xFFB45309)
                                  : AppColors.red);
                          final bg = res == 'ok'
                              ? AppColors.greenSoft
                              : (res == 'rework'
                                  ? AppColors.orangeSoft
                                  : AppColors.redSoft);
                          final dt = DateTime.tryParse(
                            (c['inspected_at'] ?? '').toString(),
                          );
                          return ListTile(
                            dense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 6),
                            title: Text(
                              '${c['machine_number'] ?? '—'} • ${c['part_number'] ?? '—'} • Sample: ${c['sample_qty'] ?? 1}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              '${c['dimension_summary'] ?? ''} ${c['remarks'] ?? ''} • By ${c['inspected_by_name'] ?? 'Inspector'}${dt != null ? ' • ${AppFormatters.dateTimeIst(dt)}' : ''}'
                                  .trim(),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                StatusPill(
                                  label: res.toUpperCase(),
                                  color: color,
                                  backgroundColor: bg,
                                  icon: res == 'ok'
                                      ? Icons.check_circle_outline
                                      : Icons.warning_amber_outlined,
                                ),
                                if (isPlantHead)
                                  IconButton(
                                    tooltip: 'Delete entry',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: AppColors.red),
                                    onPressed: () =>
                                        _deleteCheck(c['id'].toString()),
                                  ),
                              ],
                            ),
                          );
                        }),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
