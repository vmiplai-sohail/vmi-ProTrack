import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/async_action_button.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../core/widgets/searchable_dropdown.dart';
import '../../data/demo/demo_seed.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../domain/entities/entities.dart';
import '../../domain/rules/business_rules.dart';
import '../../domain/services/batch_service.dart';
import '../masters/drawing_and_balloon_screens.dart';
import '../masters/master_data_service.dart';
import 'employee_shell.dart';
import 'part_selector_sheet.dart';

/// START PRODUCTION — Stage 1.2 Refined:
/// - Searchable bounded Part selector (2,000+ parts ready)
/// - Auto-selects single valid BU / Operation / Machine
/// - New Batch (ALWAYS fresh FPI!) vs Continue Existing Batch (validated)
/// - Anti-bypass Quality Hold check
/// - Zero photos, zero production targets
class StartProductionScreen extends ConsumerStatefulWidget {
  const StartProductionScreen({super.key});

  @override
  ConsumerState<StartProductionScreen> createState() =>
      _StartProductionScreenState();
}

class _StartProductionScreenState extends ConsumerState<StartProductionScreen> {
  String? _selectedBuId;
  PartItem? _selectedPart;
  OperationItem? _selectedOp;
  MachineItem? _selectedMachine;
  // Individual production only for new entries (historical group records preserved).
  bool _isNewBatch = true;
  ProductionBatch? _selectedBatch;
  final bool _isNewSetup = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final live = ref.read(liveBackendServiceProvider);
    final s = app.strings;
    final activeBus = app.activeBusinessUnits;

    // Auto-select single valid BU!
    final bu = activeBus.where((b) => b.id == _selectedBuId).firstOrNull ??
        activeBus.firstOrNull;
    _selectedPart ??= app.parts.where((p) => p.isActive).firstOrNull;

    // Authoritative Part → Operation → Machine mapping in live mode!
    final matrixRows = (!AppConfig.isDemo && bu != null && _selectedPart != null)
        ? live.partOpMatrix
            .where((r) =>
                r['part_id'] == _selectedPart!.id &&
                r['business_unit_id'] == bu.id)
            .toList()
        : const <Map<String, dynamic>>[];

    final List<OperationItem> validOps;
    final Map<String, Map<String, dynamic>> matrixByOpId = {};
    if (!AppConfig.isDemo && _selectedPart != null && bu != null) {
      for (final row in matrixRows) {
        final oid = row['operation_id']?.toString();
        if (oid != null) matrixByOpId[oid] = row;
      }
      validOps = app.operations
          .where((o) => o.buId == bu.id && matrixByOpId.containsKey(o.id))
          .toList();
    } else {
      validOps = bu == null
          ? const <OperationItem>[]
          : app.operations.where((o) => o.buId == bu.id).toList();
    }

    // Ensure selected op belongs to validOps; auto-select if single/invalid.
    if (_selectedOp == null || !validOps.any((o) => o.id == _selectedOp!.id)) {
      _selectedOp = validOps.firstOrNull;
    }

    // Check assigned Business Unit (employees without BU cannot start production!)
    final activeEmp = app.activeEmployee;
    final hasAssignedBu = activeBus.isNotEmpty &&
        (AppConfig.isDemo ||
            (activeEmp == null || activeEmp.authorizedBuIds.isNotEmpty));

    // Identify currently occupied physical machines (active or on_hold jobs!).
    final occupiedMachineIds = app.jobs
        .where((j) => j.status == JobStatus.active || j.status == JobStatus.onHold)
        .map((j) => j.machineId)
        .toSet();

    // Resolve authoritative compatible machines for selected part + op!
    final selectedMatrixRow =
        _selectedOp != null ? matrixByOpId[_selectedOp!.id] : null;
    final rawCompatIds = (selectedMatrixRow?['compatible_machine_ids'] as List?)
            ?.map((e) => e.toString())
            .toSet() ??
        const <String>{};
    final eligibleMachines = bu == null
        ? const <MachineItem>[]
        : app.machines.where((m) {
            if (m.buId != bu.id || !m.isActive) return false;
            if (!AppConfig.isDemo && rawCompatIds.isNotEmpty) {
              return rawCompatIds.contains(m.id);
            }
            return true;
          }).toList();
    // Hide occupied physical machines immediately from available dropdown!
    final buMachines = eligibleMachines
        .where((m) => !occupiedMachineIds.contains(m.id))
        .toList();
    final allEligibleOccupied =
        eligibleMachines.isNotEmpty && buMachines.isEmpty;

    if (_selectedMachine == null ||
        !buMachines.any((m) => m.id == _selectedMachine!.id)) {
      _selectedMachine = buMachines.firstOrNull;
    }

    // Resolve authoritative piece rate (paise) & revision
    final bool hasRate;
    final int displayRatePaise;
    final int displayRateRev;
    if (!AppConfig.isDemo) {
      final rawRate = selectedMatrixRow?['rate_per_piece'];
      final parsedRate = rawRate is num
          ? rawRate.toDouble()
          : double.tryParse(rawRate?.toString() ?? '');
      if (parsedRate != null && parsedRate > 0) {
        hasRate = true;
        displayRatePaise = (parsedRate * 100).round();
        displayRateRev =
            (selectedMatrixRow?['rate_revision_no'] as num?)?.toInt() ?? 1;
      } else {
        hasRate = false;
        displayRatePaise = 0;
        displayRateRev = 0;
      }
    } else {
      hasRate = _selectedOp != null && _selectedOp!.ratePaise > 0;
      displayRatePaise = _selectedOp?.ratePaise ?? 0;
      displayRateRev = _selectedOp?.rateRevisionNo ?? 1;
    }

    final compatibleBatches = (bu != null &&
            _selectedPart != null &&
            _selectedOp != null &&
            _selectedMachine != null)
        ? BatchService.eligibleBatches(
            allBatches: app.batches,
            buId: bu.id,
            machineId: _selectedMachine!.id,
            partId: _selectedPart!.id,
            operationId: _selectedOp!.id,
            drawingRevision: _selectedPart!.drawingRevision,
          )
        : const <ProductionBatch>[];

    if (!_isNewBatch &&
        (_selectedBatch == null ||
            !compatibleBatches.any((b) => b.id == _selectedBatch!.id))) {
      _selectedBatch = compatibleBatches.firstOrNull;
    }

    final activeSetupCode = _isNewSetup
        ? null
        : _selectedMachine?.activeSetupCode;
    final conflictingMachineJob = _selectedMachine != null
        ? BusinessRules.findConflictingActiveJobOnMachine(
            allJobs: app.jobs,
            machineId: _selectedMachine!.id,
          )
        : null;
    final holdOnSetup = (_isNewBatch &&
            _selectedMachine != null &&
            activeSetupCode != null)
        ? BatchService.findUnresolvedHoldOnSetup(
            allBatches: app.batches,
            machineId: _selectedMachine!.id,
            setupCode: activeSetupCode,
          )
        : null;

    return EmployeePortalScaffold(
      title: s.startProduction,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ConnectionStatusBanner(),
                if (!hasAssignedBu) ...[
                  const InfoNoticeBar(
                    message:
                        'Your business unit has not been assigned. Please contact your supervisor.',
                    color: AppColors.red,
                    backgroundColor: AppColors.redSoft,
                    icon: Icons.block_outlined,
                  ),
                  const SizedBox(height: 12),
                ],
                if (allEligibleOccupied) ...[
                  Card(
                    color: AppColors.orangeSoft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.hourglass_top, color: Color(0xFFB45309)),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'All suitable machines are currently occupied.',
                              style: TextStyle(
                                color: Color(0xFFB45309),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              if (!AppConfig.isDemo) {
                                ref.read(demoAppProvider.notifier).refreshLive();
                              }
                            },
                            icon: const Icon(Icons.refresh, size: 17),
                            label: const Text('Refresh'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Business Unit (hidden when only 1 active BU)
                        if (activeBus.length > 1) ...[
                          Text(s.businessUnit,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 15)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: activeBus
                                .map((b) => ChoiceChip(
                                      label: Text(b.name),
                                      selected: bu?.id == b.id,
                                      onSelected: (_) => setState(() {
                                        _selectedBuId = b.id;
                                        _selectedOp = null;
                                        _selectedMachine = null;
                                        _selectedBatch = null;
                                        _error = null;
                                      }),
                                    ))
                                .toList(),
                          ),
                          const Divider(height: 26),
                        ] else if (bu != null) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Chip(
                              avatar: const Icon(Icons.factory_outlined,
                                  size: 16, color: AppColors.navy),
                              label: Text(bu.name,
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.navy)),
                              backgroundColor: AppColors.blueSoft,
                              side: BorderSide.none,
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Searchable Part Picker (handles 2,000+ parts cleanly!)
                        Text(s.partSelection,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 15)),
                        const SizedBox(height: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () async {
                            final picked = await showSearchablePartPicker(
                              context: context,
                              allParts: app.parts,
                              recentPartIds: app.recentPartIds,
                              strings: s,
                              current: _selectedPart,
                            );
                            if (picked != null) {
                              setState(() {
                                _selectedPart = picked;
                                _selectedOp = null;
                                _selectedMachine = null;
                                _selectedBatch = null;
                                _error = null;
                              });
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.borderStrong),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.search, color: AppColors.navy),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _selectedPart == null
                                      ? Text(s.searchPartHint)
                                      : Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${_selectedPart!.partNumber} — ${_selectedPart!.partName}',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 15,
                                              ),
                                            ),
                                            Text(
                                              '${_selectedPart!.customerName} • ${_selectedPart!.drawingNumber} (${_selectedPart!.drawingRevision})',
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                                const Icon(Icons.unfold_more,
                                    color: AppColors.textSecondary),
                              ],
                            ),
                          ),
                        ),
                        const Divider(height: 26),

                        // Operation & Machine (filtered strictly by authoritative Part-Op-Machine mapping!)
                        LayoutBuilder(
                          builder: (context, c) {
                            final wide = c.maxWidth >= 620;
                            final opField = SearchableDropdownField<String>(
                              label: s.operation,
                              prefixIcon: Icons.build_outlined,
                              allowClear: false,
                              value: _selectedOp?.id,
                              hintText: validOps.isEmpty
                                  ? 'No operations mapped to this part'
                                  : 'Select operation...',
                              items: validOps
                                  .map((o) => SearchableDropdownItem<String>(
                                        value: o.id,
                                        label: o.code,
                                        subtitle: o.name,
                                      ))
                                  .toList(),
                              onChanged: (oid) => setState(() {
                                _selectedOp = validOps
                                    .where((o) => o.id == oid)
                                    .firstOrNull;
                                _selectedMachine = null;
                                _selectedBatch = null;
                                _error = null;
                              }),
                            );
                            final mcField = SearchableDropdownField<String>(
                              label: s.machine,
                              prefixIcon: Icons.precision_manufacturing_outlined,
                              allowClear: false,
                              value: _selectedMachine?.id,
                              hintText: buMachines.isEmpty
                                  ? 'No compatible machines available'
                                  : 'Select machine...',
                              items: buMachines
                                  .map((m) => SearchableDropdownItem<String>(
                                        value: m.id,
                                        label: m.name,
                                        searchText: m.machineNumber,
                                      ))
                                  .toList(),
                              onChanged: (mid) => setState(() {
                                _selectedMachine = buMachines
                                    .where((m) => m.id == mid)
                                    .firstOrNull;
                                _selectedBatch = null;
                                _error = null;
                              }),
                            );
                            if (wide) {
                              return Row(
                                children: [
                                  Expanded(child: opField),
                                  const SizedBox(width: 14),
                                  Expanded(child: mcField),
                                ],
                              );
                            }
                            return Column(
                              children: [
                                opField,
                                const SizedBox(height: 14),
                                mcField,
                              ],
                            );
                          },
                        ),
                        if (validOps.isEmpty && _selectedPart != null) ...[
                          const SizedBox(height: 12),
                          const InfoNoticeBar(
                            message:
                                'No operation is mapped to this part for the active business unit. Please contact your supervisor.',
                            color: AppColors.red,
                            backgroundColor: AppColors.redSoft,
                            icon: Icons.warning_amber_outlined,
                          ),
                        ] else if (_selectedOp != null && hasRate) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.greenSoft,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: AppColors.green.withValues(alpha: 0.4)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.currency_rupee,
                                    color: AppColors.green, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${s.pieceRate}: ${AppFormatters.inrFromPaise(displayRatePaise)} ${s.perNos} (R$displayRateRev)',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.green,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else if (_selectedOp != null && !hasRate) ...[
                          const SizedBox(height: 12),
                          const InfoNoticeBar(
                            message:
                                'Piece rate is not configured for this part and operation. Please contact Plant Head before starting.',
                            color: Color(0xFFB45309),
                            backgroundColor: AppColors.orangeSoft,
                            icon: Icons.money_off_outlined,
                          ),
                        ],
                        const Divider(height: 26),

                        // Individual Production Only (Group Production removed from new entry)
                        // Automatic Batch Selection (New Batch vs Continue Existing)
                        Text(s.batchSelection,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 15)),
                        const SizedBox(height: 8),
                        RadioGroup<bool>(
                          groupValue: _isNewBatch,
                          onChanged: (v) => setState(() {
                            _isNewBatch = v ?? true;
                            _error = null;
                          }),
                          child: Column(
                            children: [
                              RadioListTile<bool>(
                                value: true,
                                title: Text(
                                    AppConfig.requireMandatoryFpi
                                        ? s.newBatchLabel
                                        : 'New Batch (FPI Optional)',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                subtitle: Text(
                                  AppConfig.requireMandatoryFpi
                                      ? s.newBatchDesc
                                      : 'Auto-generates unique Batch ID. Start production directly; FPI is optional until Quality data is loaded.',
                                ),
                              ),
                              RadioListTile<bool>(
                                value: false,
                                title: Text(s.continueBatchLabel,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                subtitle: Text(
                                  compatibleBatches.isEmpty
                                      ? s.noCompatibleBatches
                                      : '${compatibleBatches.length} compatible batch(es) available',
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (conflictingMachineJob != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            key: const Key('machine_conflict_banner'),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.redSoft,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.red.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.block,
                                        color: AppColors.red, size: 20),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Production is already active on this machine.',
                                        style: TextStyle(
                                          color: AppColors.red,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${conflictingMachineJob.machineNumber} • ${conflictingMachineJob.partNumber} • ${conflictingMachineJob.displayBatchNumber} • ${conflictingMachineJob.isGroup ? "Group" : "Individual"} (${conflictingMachineJob.employeeName})',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          context.go('/employee/active-jobs'),
                                      icon: const Icon(Icons.play_arrow,
                                          size: 18),
                                      label: const Text('Resume Existing Job'),
                                    ),
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: AppColors.navy,
                                      ),
                                      onPressed: () => context.go(
                                        '/employee/complete/${conflictingMachineJob.id}',
                                      ),
                                      icon: const Icon(Icons.task_alt,
                                          size: 18),
                                      label: const Text(
                                          'Complete Existing Production'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_isNewBatch && holdOnSetup != null) ...[
                          const SizedBox(height: 8),
                          InfoNoticeBar(
                            message:
                                '${s.holdBypassBlocked} (${holdOnSetup.displayBatchNumber})',
                            color: AppColors.red,
                            backgroundColor: AppColors.redSoft,
                            icon: Icons.gpp_maybe_outlined,
                          ),
                        ],
                        if (!_isNewBatch && compatibleBatches.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final b in compatibleBatches) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _selectedBatch?.id == b.id
                                    ? AppColors.blueSoft
                                    : AppColors.background,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _selectedBatch?.id == b.id
                                      ? AppColors.blue
                                      : AppColors.border,
                                ),
                              ),
                              child: InkWell(
                                onTap: () => setState(() => _selectedBatch = b),
                                child: Wrap(
                                  spacing: 10,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      b.displayBatchNumber,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navy,
                                      ),
                                    ),
                                    StatusPill.fpi(b.inspectionStatus,
                                        strings: s),
                                    Text(
                                      '${s.setup}: ${b.setupCode} • Drg ${b.drawingRevision}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                        const SizedBox(height: 10),
                        // Compact job summary before start
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            '${s.jobSummary}: ${_selectedMachine?.machineNumber ?? "-"} • ${_selectedPart?.partNumber ?? "-"} • ${_selectedOp?.code ?? "-"} • ${_isNewBatch ? "New Batch (Fresh FPI)" : (_selectedBatch?.displayBatchNumber ?? "Select batch")}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.navy,
                            ),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          InfoNoticeBar(
                            message: _error!,
                            color: AppColors.red,
                            backgroundColor: AppColors.redSoft,
                            icon: Icons.error_outline,
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 58,
                          child: AsyncActionButton(
                            key: const Key('start_job_confirm_btn'),
                            backgroundColor: AppConfig.requireMandatoryFpi
                                ? AppColors.blue
                                : AppColors.green,
                            icon: AppConfig.requireMandatoryFpi
                                ? Icons.fact_check_outlined
                                : Icons.play_arrow_rounded,
                            label: AppConfig.requireMandatoryFpi && _isNewBatch
                                ? 'Proceed to First Piece Inspection'
                                : 'Start Production',
                            loadingLabel: 'Starting...',
                            enabled: hasAssignedBu &&
                                bu != null &&
                                _selectedPart != null &&
                                _selectedOp != null &&
                                _selectedMachine != null &&
                                hasRate &&
                                conflictingMachineJob == null &&
                                holdOnSetup == null &&
                                (_isNewBatch || _selectedBatch != null),
                            onPressed: () async {
                                    final openFpi =
                                        AppConfig.requireMandatoryFpi &&
                                            _isNewBatch;
                                    if (!AppConfig.isDemo) {
                                      final err = await ref
                                          .read(demoAppProvider.notifier)
                                          .startProductionJobLive(
                                            bu: bu!,
                                            part: _selectedPart!,
                                            operation: _selectedOp!,
                                            machine: _selectedMachine!,
                                            isGroup: false,
                                            group: null,
                                            isNewBatch: _isNewBatch,
                                            existingBatch: _selectedBatch,
                                          );
                                      if (!context.mounted) return false;
                                      if (err != null) {
                                        setState(() => _error =
                                            friendlyErrorMessage(err));
                                        return false;
                                      }
                                      final newest = ref
                                          .read(demoAppProvider)
                                          .jobs
                                          .where((j) =>
                                              j.machineId ==
                                                  _selectedMachine!.id &&
                                              j.status == JobStatus.active)
                                          .firstOrNull;
                                      if (openFpi && newest != null) {
                                        context.go('/employee/fpi/${newest.id}');
                                      } else {
                                        context.go('/employee/active-jobs');
                                      }
                                      return true;
                                    }
                                    try {
                                      final job = ref
                                          .read(demoAppProvider.notifier)
                                          .startProductionJob(
                                            bu: bu!,
                                            part: _selectedPart!,
                                            operation: _selectedOp!,
                                            machine: _selectedMachine!,
                                            isGroup: false,
                                            group: null,
                                            isNewBatch: _isNewBatch,
                                            existingBatch: _selectedBatch,
                                            isNewSetup: _isNewSetup,
                                          );
                                      if (openFpi &&
                                          job.fpiStatus ==
                                              FpiStatus.notSubmitted) {
                                        context.go('/employee/fpi/${job.id}');
                                      } else {
                                        context.go('/employee/active-jobs');
                                      }
                                      return true;
                                    } catch (e) {
                                      setState(() => _error =
                                          friendlyErrorMessage(e));
                                      return false;
                                    }
                                  },
                          ),
                        ),
                        if (!AppConfig.requireMandatoryFpi && _isNewBatch) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 46,
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.fact_check_outlined,
                                  size: 18),
                              label: const Text(
                                  'Start & Open Optional FPI Report'),
                              onPressed: (hasAssignedBu &&
                                      bu != null &&
                                      _selectedPart != null &&
                                      _selectedOp != null &&
                                      _selectedMachine != null &&
                                      hasRate &&
                                      conflictingMachineJob == null &&
                                      holdOnSetup == null)
                                  ? () async {
                                      if (!AppConfig.isDemo) {
                                        final err = await ref
                                            .read(demoAppProvider.notifier)
                                            .startProductionJobLive(
                                              bu: bu,
                                              part: _selectedPart!,
                                              operation: _selectedOp!,
                                              machine: _selectedMachine!,
                                              isGroup: false,
                                              group: null,
                                              isNewBatch: true,
                                              existingBatch: null,
                                            );
                                        if (!context.mounted) return;
                                        if (err != null) {
                                          setState(() => _error =
                                              friendlyErrorMessage(err));
                                          return;
                                        }
                                        final newest = ref
                                            .read(demoAppProvider)
                                            .jobs
                                            .where((j) =>
                                                j.machineId ==
                                                    _selectedMachine!.id &&
                                                j.status == JobStatus.active)
                                            .firstOrNull;
                                        if (newest != null) {
                                          context
                                              .go('/employee/fpi/${newest.id}');
                                        } else {
                                          context.go('/employee/active-jobs');
                                        }
                                        return;
                                      }
                                      try {
                                        final job = ref
                                            .read(demoAppProvider.notifier)
                                            .startProductionJob(
                                              bu: bu,
                                              part: _selectedPart!,
                                              operation: _selectedOp!,
                                              machine: _selectedMachine!,
                                              isGroup: false,
                                              group: null,
                                              isNewBatch: true,
                                              existingBatch: null,
                                              isNewSetup: _isNewSetup,
                                            );
                                        context.go('/employee/fpi/${job.id}');
                                      } catch (e) {
                                        setState(() =>
                                            _error = friendlyErrorMessage(e));
                                      }
                                    }
                                  : null,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// REDESIGNED FIRST PIECE INSPECTION SCREEN (Stage 1.2)
/// - Approved FPI is strictly READ-ONLY (never overwritten!)
/// - Rejected / Reinspection creates a NEW linked attempt preserving history!
/// - Completion indicator, CTQ highlights, balloon refs, deviation display
/// - ZERO photography actions
class FpiEntryScreen extends ConsumerStatefulWidget {
  const FpiEntryScreen({super.key, required this.jobId});
  final String jobId;

  @override
  ConsumerState<FpiEntryScreen> createState() => _FpiEntryScreenState();
}

class _FpiEntryScreenState extends ConsumerState<FpiEntryScreen> {
  final _params = DemoSeed.defaultFpiParameters();
  final Map<String, TextEditingController> _numCtrls = {};
  final Map<String, String?> _choices = {};
  String? _loadedIdentityKey;
  bool _reinspectionMode = false;
  String? _error;
  String? _selectedBalloonNo;
  bool _showDrawingPanel = true;
  String? _signedDrawingPartId;
  String? _signedDrawingUrl;
  bool _signedDrawingIsPdf = false;
  bool _drawingLoading = false;
  bool _drawingMissing = false;

  Future<void> _ensureDrawingLoaded(String partId) async {
    if (_signedDrawingPartId == partId) return;
    _signedDrawingPartId = partId;
    if (AppConfig.isDemo) {
      _signedDrawingUrl = null;
      _drawingMissing = true;
      return;
    }
    final live = ref.read(liveBackendServiceProvider);
    final refDoc = live.drawingRefByPartId[partId];
    if (refDoc == null) {
      if (mounted) {
        setState(() {
          _signedDrawingUrl = null;
          _drawingMissing = true;
          _drawingLoading = false;
        });
      }
      return;
    }
    final bucket = refDoc['storage_bucket']?.toString() ?? 'engineering-drawings';
    final path = refDoc['storage_path']?.toString() ?? '';
    final mime = (refDoc['mime_type']?.toString() ?? '').toLowerCase();
    final fname = (refDoc['original_filename']?.toString() ?? '').toLowerCase();
    final isPdf = mime.contains('pdf') || fname.endsWith('.pdf');
    if (path.isEmpty) {
      if (mounted) {
        setState(() {
          _signedDrawingUrl = null;
          _drawingMissing = true;
          _drawingLoading = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _drawingLoading = true);
    final url = await live.createSignedDrawingUrl(bucket, path);
    if (!mounted || _signedDrawingPartId != partId) return;
    setState(() {
      _signedDrawingUrl = url;
      _signedDrawingIsPdf = isPdf;
      _drawingMissing = url == null;
      _drawingLoading = false;
    });
  }

  @override
  void initState() {
    super.initState();
    for (final p in _params) {
      if (p.observationType == 'numeric') {
        _numCtrls[p.paramNo] = TextEditingController();
      }
    }
  }

  @override
  void didUpdateWidget(covariant FpiEntryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.jobId != widget.jobId) {
      _resetControllers();
      _loadedIdentityKey = null;
      _reinspectionMode = false;
      _error = null;
    }
  }

  @override
  void dispose() {
    for (final c in _numCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _resetControllers() {
    for (final c in _numCtrls.values) {
      c.clear();
    }
    _choices.clear();
  }

  /// Strictly synchronize controller values with composite record identity:
  /// (sessionUserId | jobId | batchId | reportId | attemptNo | templateRev).
  /// Never allows stale values from a different job/attempt/session to leak.
  void _syncIdentity({
    required String identityKey,
    required InspectionReport? report,
    required bool shouldPopulate,
  }) {
    if (_loadedIdentityKey == identityKey) return;
    _loadedIdentityKey = identityKey;
    _resetControllers();
    _error = null;
    if (shouldPopulate && report != null) {
      for (final obs in report.observations) {
        if (obs.param.observationType == 'numeric' &&
            obs.numericValue != null) {
          _numCtrls[obs.param.paramNo]?.text =
              obs.numericValue!.toStringAsFixed(obs.param.decimalPrecision);
        } else if (obs.choiceValue != null) {
          _choices[obs.param.paramNo] = obs.choiceValue;
        }
      }
    }
  }

  bool? _evalNumeric(InspectionParamSpec p) {
    final raw = _numCtrls[p.paramNo]?.text.trim() ?? '';
    if (raw.isEmpty || raw == '.' || raw.endsWith('.')) return null;
    final val = double.tryParse(raw);
    if (val == null || p.nominal == null) return null;
    return BusinessRules.evaluateNumericTolerance(
      nominal: p.nominal!,
      lowerTolerance: p.lowerTol ?? 0,
      upperTolerance: p.upperTol ?? 0,
      actual: val,
    );
  }

  double? _deviation(InspectionParamSpec p) {
    final raw = _numCtrls[p.paramNo]?.text.trim() ?? '';
    final val = double.tryParse(raw);
    if (val == null || p.minValue == null || p.maxValue == null) return null;
    if (val < p.minValue! - 1e-9) return val - p.minValue!;
    if (val > p.maxValue! + 1e-9) return val - p.maxValue!;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final s = app.strings;
    final job = app.jobs.where((j) => j.id == widget.jobId).firstOrNull;
    if (job == null) {
      return EmployeePortalScaffold(
        title: s.firstPieceInspection,
        body: const Center(child: Text('Job not found.')),
      );
    }

    final attempts = app.inspections
        .where((r) => r.jobId == job.id && r.batchId == job.batchId)
        .toList()
      ..sort((a, b) => b.attemptNo.compareTo(a.attemptNo));
    final latest = attempts.firstOrNull;
    final isReadOnlyApproved = latest?.isApprovedReadOnly == true ||
        job.fpiStatus == FpiStatus.approved;
    final isLockedPrevious = isReadOnlyApproved ||
        (latest != null &&
            !_reinspectionMode &&
            (latest.status == FpiStatus.pendingQualityApproval ||
                latest.status == FpiStatus.approved ||
                latest.status == FpiStatus.qualityHold ||
                latest.status == FpiStatus.rejected));

    final sessionId = app.session?.userId ?? 'anon';
    final identityKey =
        '$sessionId|${job.id}|${job.batchId}|${latest?.id ?? "none"}|${latest?.attemptNo ?? 0}|${latest?.templateRevision ?? "T01"}|$_reinspectionMode';

    final shouldPopulate = latest != null &&
        !_reinspectionMode &&
        (isLockedPrevious || latest.status == FpiStatus.draft);
    _syncIdentity(
      identityKey: identityKey,
      report: latest,
      shouldPopulate: shouldPopulate,
    );

    final canPerformReinspect = latest != null &&
        !isReadOnlyApproved &&
        (latest.status == FpiStatus.rejected ||
            latest.status == FpiStatus.reinspectionRequired ||
            latest.status == FpiStatus.qualityHold);

    // Live completion counts
    var completed = 0;
    var passed = 0;
    var failed = 0;
    for (final p in _params) {
      if (p.observationType == 'numeric') {
        final ok = _evalNumeric(p);
        if (ok != null) {
          completed++;
          if (ok) {
            passed++;
          } else {
            failed++;
          }
        }
      } else {
        final ch = _choices[p.paramNo];
        if (ch != null) {
          completed++;
          if (ch == 'OK') {
            passed++;
          } else {
            failed++;
          }
        }
      }
    }
    final remaining = _params.length - completed;
    final masterState = ref.watch(stage3MasterProvider);
    final live = ref.read(liveBackendServiceProvider);
    final liveDoc = !AppConfig.isDemo ? live.drawingRefByPartId[job.partId] : null;
    final partDoc = masterState.engineeringDocuments
        .where((d) => d['part_id'] == job.partId && d['doc_type'] == 'drawing')
        .firstOrNull;

    if (!AppConfig.isDemo && _signedDrawingPartId != job.partId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ensureDrawingLoaded(job.partId);
      });
    }

    final savedBalloons = partDoc != null
        ? masterState.drawingBalloons
            .where((b) => b['drawing_doc_id'] == partDoc['id'])
            .toList()
        : const <Map<String, dynamic>>[];

    final hasRealDrawing = !AppConfig.isDemo
        ? (_signedDrawingUrl != null && !_drawingMissing)
        : (partDoc != null && (partDoc['signed_url'] != null));

    final drawingTitle = liveDoc?['drawing_number']?.toString() ??
        liveDoc?['title']?.toString() ??
        job.drawingNumber;
    final drawingRev = liveDoc?['revision_code']?.toString() ??
        job.drawingRevision;

    final drawingWidget = Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: _drawingLoading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 10),
                  Text('Loading engineering drawing...'),
                ],
              ),
            )
          : !hasRealDrawing
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(Icons.architecture_outlined,
                              size: 32, color: AppColors.textMuted),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '${job.partNumber} • ${job.drawingNumber} ($drawingRev)',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                            fontSize: 14,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Drawing unavailable. Contact your supervisor if required.',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: EngineeringDrawingCanvas(
                        title: '${job.partNumber} • $drawingTitle',
                        revision: drawingRev,
                        signedImageUrl: !AppConfig.isDemo
                            ? _signedDrawingUrl
                            : partDoc?['signed_url']?.toString(),
                        isPdf: !AppConfig.isDemo
                            ? _signedDrawingIsPdf
                            : (partDoc?['mime_type']
                                    ?.toString()
                                    .toLowerCase()
                                    .contains('pdf') ??
                                false),
                        balloons: savedBalloons,
                        selectedBalloonNo: _selectedBalloonNo,
                        onBalloonTap: (no) =>
                            setState(() => _selectedBalloonNo = no),
                      ),
                    ),
                    if (_selectedBalloonNo != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          'Selected Balloon #$_selectedBalloonNo',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                  ],
                ),
    );

    final formScroll = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ConnectionStatusBanner(),
          // Header metadata card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${job.machineNumber} • ${job.partNumber} (${job.partName})',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      StatusPill.fpi(job.fpiStatus, strings: s),
                      if (latest != null)
                        StatusPill(
                          label: 'Attempt #${latest.attemptNo}',
                          color: AppColors.navy,
                          backgroundColor: AppColors.background,
                          icon: Icons.history,
                        ),
                      ActionChip(
                        avatar: Icon(
                          _showDrawingPanel
                              ? Icons.visibility_off_outlined
                              : Icons.architecture_outlined,
                          size: 16,
                        ),
                        label: Text(
                          _showDrawingPanel ? 'Hide Drawing' : 'Show Drawing',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () => setState(
                            () => _showDrawingPanel = !_showDrawingPanel),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${job.customerName} • ${job.operationName} • ${s.batch}: ${job.displayBatchNumber} • Drg: ${job.drawingNumber} (${job.drawingRevision}) • ${job.employeeName}',
                    style: const TextStyle(
                        fontSize: 12.5, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                            OutlinedButton.icon(
                              onPressed: () {
                                showDialog<void>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(s.viewDrawing),
                                    content: Text(
                                      '${job.drawingNumber} • Rev ${job.drawingRevision}\nCustomer: ${job.customerName}\n\nSigned-URL PDF drawing viewer connects to private Supabase Storage in Stage 5.',
                                    ),
                                    actions: [
                                      FilledButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Close'),
                                      ),
                                    ],
                                  ),
                                );
                              },
                              icon: const Icon(Icons.description_outlined,
                                  size: 18),
                              label: Text(s.viewDrawing),
                            ),
                            Text(
                              '$completed of ${_params.length} parameters completed',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: _params.isEmpty ? 0 : completed / _params.length,
                          backgroundColor: AppColors.border,
                          color: failed > 0 ? AppColors.red : AppColors.green,
                          minHeight: 7,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (isReadOnlyApproved)
                  InfoNoticeBar(
                    message: latest == null
                        ? 'FPI Approved — Detailed measurement breakdown is unavailable for this record. Please contact your supervisor if required.'
                        : s.fpiReadOnlyNotice,
                    color: AppColors.green,
                    backgroundColor: AppColors.greenSoft,
                    icon: Icons.lock_outline,
                  )
                else
                  InfoNoticeBar(
                    message: s.fpiActualNotice,
                    color: const Color(0xFFB45309),
                    backgroundColor: AppColors.orangeSoft,
                    icon: Icons.warning_amber_outlined,
                  ),
                const SizedBox(height: 12),
                // Compact Inspection Table (Sr | Parameter | Min | Max | Actual | Result)
                // Clean neutral styling on untouched rows — NEVER red failure before entry!
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        color: AppColors.navy,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 9),
                        child: const Row(
                          children: [
                            SizedBox(
                              width: 30,
                              child: Text('Sr',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text('Parameter',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                            SizedBox(
                              width: 58,
                              child: Text('Min',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                            SizedBox(
                              width: 58,
                              child: Text('Max',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: Text('Actual',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                            SizedBox(width: 8),
                            SizedBox(
                              width: 70,
                              child: Text('Result',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      ),
                      for (var idx = 0; idx < _params.length; idx++) ...[
                        Builder(builder: (context) {
                          final p = _params[idx];
                          final isNumeric = p.observationType == 'numeric';
                          final bool? ok = isNumeric
                              ? _evalNumeric(p)
                              : (_choices[p.paramNo] == null
                                  ? null
                                  : _choices[p.paramNo] == 'OK');
                          final dev = isNumeric ? _deviation(p) : null;
                          final selectedMatch = _selectedBalloonNo != null &&
                              (_selectedBalloonNo == '${idx + 1}' ||
                                  _selectedBalloonNo == p.balloonNo);
                          final rowBg = selectedMatch
                              ? AppColors.blueSoft
                              : (ok == false
                                  ? AppColors.redSoft.withValues(alpha: 0.45)
                                  : (idx.isEven
                                      ? Colors.white
                                      : const Color(0xFFF8FAFC)));
                          return Container(
                            decoration: BoxDecoration(
                              color: rowBg,
                              border: const Border(
                                bottom: BorderSide(color: AppColors.border),
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    SizedBox(
                                      width: 30,
                                      child: Text(
                                        '${p.paramNo}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
                                          color: AppColors.navy,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: Wrap(
                                        spacing: 5,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            p.name,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (p.isCtq)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 1.5),
                                              decoration: BoxDecoration(
                                                color: AppColors.navy
                                                    .withValues(alpha: 0.1),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                'CTQ',
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: AppColors.navy,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(
                                      width: 58,
                                      child: Text(
                                        isNumeric && p.minValue != null
                                            ? p.minValue!.toStringAsFixed(2)
                                            : '—',
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textSecondary,
                                          fontFeatures: [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: 58,
                                      child: Text(
                                        isNumeric && p.maxValue != null
                                            ? p.maxValue!.toStringAsFixed(2)
                                            : '—',
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textSecondary,
                                          fontFeatures: [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      flex: 2,
                                      child: isNumeric
                                          ? SizedBox(
                                              height: 38,
                                              child: TextField(
                                                key: Key(
                                                    'fpi_input_${p.paramNo}'),
                                                controller:
                                                    _numCtrls[p.paramNo],
                                                readOnly: isLockedPrevious,
                                                keyboardType: const TextInputType
                                                    .numberWithOptions(
                                                    decimal: true),
                                                textInputAction:
                                                    TextInputAction.next,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  fontFeatures: [
                                                    FontFeature.tabularFigures()
                                                  ],
                                                ),
                                                decoration: InputDecoration(
                                                  isDense: true,
                                                  contentPadding:
                                                      const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 8,
                                                          vertical: 8),
                                                  hintText: p.unit,
                                                ),
                                                onChanged: (_) => setState(
                                                    () => _error = null),
                                              ),
                                            )
                                          : SegmentedButton<String>(
                                              style: ButtonStyle(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                              segments: const [
                                                ButtonSegment(
                                                    value: 'OK',
                                                    label: Text('OK',
                                                        style: TextStyle(
                                                            fontSize: 11))),
                                                ButtonSegment(
                                                    value: 'NG',
                                                    label: Text('NG',
                                                        style: TextStyle(
                                                            fontSize: 11))),
                                              ],
                                              selected: _choices[p.paramNo] !=
                                                      null
                                                  ? {_choices[p.paramNo]!}
                                                  : <String>{},
                                              emptySelectionAllowed: true,
                                              onSelectionChanged:
                                                  isLockedPrevious
                                                      ? null
                                                      : (sel) => setState(() {
                                                            _choices[p
                                                                    .paramNo] =
                                                                sel.isEmpty
                                                                    ? null
                                                                    : sel.first;
                                                            _error = null;
                                                          }),
                                            ),
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      width: 70,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: ok == null
                                              ? const Color(0xFFF1F5F9)
                                              : (ok
                                                  ? AppColors.greenSoft
                                                  : AppColors.redSoft),
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          ok == null
                                              ? 'Pending'
                                              : (ok ? 'OK' : 'NG'),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: ok == null
                                                ? AppColors.textMuted
                                                : (ok
                                                    ? AppColors.green
                                                    : AppColors.red),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (dev != null)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                        left: 30, top: 4),
                                    child: Text(
                                      'Out of tolerance: ${dev >= 0 ? "+" : ""}${dev.toStringAsFixed(2)} ${p.unit}',
                                      style: const TextStyle(
                                        color: AppColors.red,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // Bottom parameter summary strip
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Wrap(
                    spacing: 18,
                    runSpacing: 6,
                    children: [
                      Text('${s.totalParams}: ${_params.length}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${s.completedParams}: $completed'),
                      Text('${s.passedParams}: $passed',
                          style: const TextStyle(
                              color: AppColors.green,
                              fontWeight: FontWeight.w700)),
                      Text('${s.failedParams}: $failed',
                          style: TextStyle(
                              color: failed > 0
                                  ? AppColors.red
                                  : AppColors.textSecondary,
                              fontWeight: FontWeight.w700)),
                      Text('${s.remainingParams}: $remaining'),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  InfoNoticeBar(
                    message: _error!,
                    color: AppColors.red,
                    backgroundColor: AppColors.redSoft,
                    icon: Icons.error_outline,
                  ),
                ],
                const SizedBox(height: 14),
                if (canPerformReinspect && !_reinspectionMode)
                  SizedBox(
                    height: 54,
                    child: FilledButton.icon(
                      key: const Key('fpi_reinspection_btn'),
                      style: FilledButton.styleFrom(
                          backgroundColor: AppColors.blue),
                      onPressed: () {
                        setState(() {
                          _reinspectionMode = true;
                          _resetControllers();
                          _loadedIdentityKey =
                              '${app.session?.userId ?? "anon"}|${job.id}|${job.batchId}|${latest.id}|${latest.attemptNo}|${latest.templateRevision}|true';
                          _error = null;
                        });
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Start New Reinspection Attempt'),
                    ),
                  )
                else if (!isLockedPrevious)
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 54,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final obs = _buildObservations(requireAll: false);
                              if (obs == null) return;
                              if (!AppConfig.isDemo) {
                                final err = await ref
                                    .read(demoAppProvider.notifier)
                                    .saveOrSubmitFpiLive(
                                      job: job,
                                      observations: obs,
                                      isDraft: true,
                                    );
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(err ?? 'FPI draft saved to database.'),
                                  ),
                                );
                                return;
                              }
                              ref
                                  .read(demoAppProvider.notifier)
                                  .saveOrSubmitFpi(
                                    job: job,
                                    observations: obs,
                                    isDraft: true,
                                    previousAttemptId:
                                        _reinspectionMode ? latest?.id : null,
                                  );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Incomplete FPI draft saved.')),
                              );
                            },
                            icon: const Icon(Icons.save_outlined),
                            label: Text(s.saveDraft),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 54,
                          child: AsyncActionButton(
                            icon: Icons.send,
                            label: 'Submit FPI & Proceed to Production',
                            loadingLabel: 'Submitting FPI...',
                            onPressed: () async {
                              final obs = _buildObservations(requireAll: true);
                              if (obs == null) return false;
                              if (!AppConfig.isDemo) {
                                final err = await ref
                                    .read(demoAppProvider.notifier)
                                    .saveOrSubmitFpiLive(
                                      job: job,
                                      observations: obs,
                                      isDraft: false,
                                    );
                                if (!context.mounted) return false;
                                if (err != null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(friendlyErrorMessage(err)),
                                    ),
                                  );
                                  return false;
                                }
                              } else {
                                ref
                                    .read(demoAppProvider.notifier)
                                    .saveOrSubmitFpi(
                                      job: job,
                                      observations: obs,
                                      isDraft: false,
                                      previousAttemptId:
                                          _reinspectionMode ? latest?.id : null,
                                    );
                              }
                              final hasNg = obs.any((o) => o.isOk == false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(hasNg
                                      ? 'NG recorded — Batch placed on Quality Hold for inspection review.'
                                      : 'First Piece Inspection submitted. You may continue production.'),
                                ),
                              );
                              context.go('/employee/active-jobs');
                              return true;
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                if (attempts.length > 1) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Previous Inspection Attempts (Preserved History)',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final old in attempts.skip(1)) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.history),
                        title: Text(
                            'Attempt #${old.attemptNo} • ${old.reportCode}'),
                        subtitle: Text(
                            '${old.status.label} • ${old.remarks ?? ""}'),
                      ),
                    ),
                  ],
                ],
              ],
            ),
    );

    return EmployeePortalScaffold(
      title: s.firstPieceInspection,
      backRoute: '/employee/active-jobs',
      body: LayoutBuilder(
        builder: (context, constraints) {
          final landscapeSplit =
              _showDrawingPanel && constraints.maxWidth >= 920;
          if (landscapeSplit) {
            return Row(
              children: [
                Expanded(
                  flex: 55,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
                    child: drawingWidget,
                  ),
                ),
                Expanded(
                  flex: 45,
                  child: formScroll,
                ),
              ],
            );
          }
          if (!_showDrawingPanel) return formScroll;
          return Column(
            children: [
              SizedBox(
                height: 290,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: drawingWidget,
                ),
              ),
              Expanded(child: formScroll),
            ],
          );
        },
      ),
    );
  }

  List<InspectionObservation>? _buildObservations({required bool requireAll}) {
    final obs = <InspectionObservation>[];
    for (final p in _params) {
      if (p.observationType == 'numeric') {
        final raw = _numCtrls[p.paramNo]!.text.trim();
        final val = double.tryParse(raw);
        if (requireAll && p.isMandatory && val == null) {
          setState(() => _error =
              'Please enter a valid numeric measurement for ${p.name}.');
          return null;
        }
        obs.add(InspectionObservation(
          param: p,
          numericValue: val,
          isOk: val == null ? null : _evalNumeric(p),
        ));
      } else {
        final ch = _choices[p.paramNo];
        if (requireAll && p.isMandatory && ch == null) {
          setState(() => _error = 'Please select OK or NG for ${p.name}.');
          return null;
        }
        obs.add(InspectionObservation(
          param: p,
          choiceValue: ch,
          isOk: ch == null ? null : (ch == 'OK'),
        ));
      }
    }
    return obs;
  }
}

/// PRODUCTION COMPLETION SCREEN — Stage 1.2 Refined
/// Clear Accepted vs Payable Original Qty + Anti-double-submit + Batch Continues/Finished!
class ProductionCompletionScreen extends ConsumerStatefulWidget {
  const ProductionCompletionScreen({super.key, required this.jobId});
  final String jobId;

  @override
  ConsumerState<ProductionCompletionScreen> createState() =>
      _ProductionCompletionScreenState();
}

class _ProductionCompletionScreenState
    extends ConsumerState<ProductionCompletionScreen> {
  final _totalCtrl = TextEditingController();
  final _rejCtrl = TextEditingController(text: '0');
  final _reworkCtrl = TextEditingController(text: '0');
  final _remarksCtrl = TextEditingController();
  final _totalFocus = FocusNode();
  final _rejFocus = FocusNode();
  final _reworkFocus = FocusNode();
  final _remarksFocus = FocusNode();
  String? _loadedCompletionKey;
  String _rejReason = 'Oversize / Tool Wear';
  bool _closeBatch = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _totalCtrl.dispose();
    _rejCtrl.dispose();
    _reworkCtrl.dispose();
    _remarksCtrl.dispose();
    _totalFocus.dispose();
    _rejFocus.dispose();
    _reworkFocus.dispose();
    _remarksFocus.dispose();
    super.dispose();
  }

  void _syncCompletionIdentity(String key) {
    if (_loadedCompletionKey == key) return;
    _loadedCompletionKey = key;
    _totalCtrl.clear();
    _rejCtrl.text = '0';
    _reworkCtrl.text = '0';
    _remarksCtrl.clear();
    _closeBatch = false;
    _submitting = false;
    _error = null;
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final s = app.strings;
    final job = app.jobs.where((j) => j.id == widget.jobId).firstOrNull;
    if (job == null) {
      return EmployeePortalScaffold(
        title: s.completeProduction,
        body: const Center(child: Text('Job not found.')),
      );
    }
    _syncCompletionIdentity('${app.session?.userId ?? "anon"}|${job.id}|${job.batchId}');

    final total = int.tryParse(_totalCtrl.text.trim()) ?? 0;
    final rej = int.tryParse(_rejCtrl.text.trim()) ?? 0;
    final rework = int.tryParse(_reworkCtrl.text.trim()) ?? 0;
    final qtyErr = total > 0
        ? BusinessRules.validateQuantities(
            totalQty: total, rejectedQty: rej, reworkQty: rework)
        : null;
    final accepted = (qtyErr == null && total > 0) ? total - rej - rework : 0;
    final grossPaise = total > 0
        ? BusinessRules.calculatePieceRateEarningsPaise(
            totalOriginalQty: total,
            ratePerPiecePaise: job.ratePaiseSnapshot,
            reworkQty: rework,
          )
        : 0;

    return EmployeePortalScaffold(
      title: s.completeProduction,
      backRoute: '/employee/active-jobs',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ConnectionStatusBanner(),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${job.machineNumber} • ${job.partNumber}',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy,
                              ),
                            ),
                            StatusPill(
                              label: '${s.batch}: ${job.displayBatchNumber}',
                              color: AppColors.navy,
                              backgroundColor: AppColors.background,
                              icon: Icons.layers_outlined,
                            ),
                            StatusPill.fpi(job.fpiStatus, strings: s),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${job.partName} • ${job.operationName} • ${s.started}: ${AppFormatters.timeIst(job.startedAt)} • ${s.rate}: ${AppFormatters.inrFromPaise(job.ratePaiseSnapshot)} ${s.perNos}',
                          style: const TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                InfoNoticeBar(
                  message: s.earningsRuleHint,
                  color: AppColors.blue,
                  backgroundColor: AppColors.blueSoft,
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LayoutBuilder(
                          builder: (context, c) {
                            final wide = c.maxWidth >= 600;
                            final f1 = TextField(
                              key: const Key('qty_total_field'),
                              controller: _totalCtrl,
                              focusNode: _totalFocus,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.next,
                              onSubmitted: (_) => _rejFocus.requestFocus(),
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w700),
                              decoration: InputDecoration(
                                labelText: s.totalQuantity,
                                suffixText: 'Nos',
                              ),
                              onChanged: (_) => setState(() => _error = null),
                            );
                            final f2 = TextField(
                              key: const Key('qty_rejected_field'),
                              controller: _rejCtrl,
                              focusNode: _rejFocus,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.next,
                              onSubmitted: (_) => _reworkFocus.requestFocus(),
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w700),
                              decoration: InputDecoration(
                                labelText: s.rejectedQuantity,
                                suffixText: 'Nos',
                              ),
                              onChanged: (_) => setState(() => _error = null),
                            );
                            final f3 = TextField(
                              key: const Key('qty_rework_field'),
                              controller: _reworkCtrl,
                              focusNode: _reworkFocus,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.next,
                              onSubmitted: (_) => _remarksFocus.requestFocus(),
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w700),
                              decoration: InputDecoration(
                                labelText: s.reworkQuantity,
                                suffixText: 'Nos',
                              ),
                              onChanged: (_) => setState(() => _error = null),
                            );
                            if (wide) {
                              return Row(
                                children: [
                                  Expanded(child: f1),
                                  const SizedBox(width: 12),
                                  Expanded(child: f2),
                                  const SizedBox(width: 12),
                                  Expanded(child: f3),
                                ],
                              );
                            }
                            return Column(
                              children: [
                                f1,
                                const SizedBox(height: 12),
                                f2,
                                const SizedBox(height: 12),
                                f3,
                              ],
                            );
                          },
                        ),
                        if (rej > 0) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _rejReason,
                            decoration: const InputDecoration(
                                labelText: 'Rejection Reason'),
                            items: const [
                              'Oversize / Tool Wear',
                              'Undersize',
                              'Surface Finish Defect',
                              'Material Blowhole',
                              'Setup Trial Scrap',
                            ]
                                .map((r) =>
                                    DropdownMenuItem(value: r, child: Text(r)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _rejReason = v);
                            },
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          key: const Key('qty_remarks_field'),
                          controller: _remarksCtrl,
                          focusNode: _remarksFocus,
                          textInputAction: TextInputAction.done,
                          decoration: const InputDecoration(
                              labelText: 'Remarks (Optional)'),
                        ),
                        const Divider(height: 24),
                        // Batch continuation vs closure option
                        Text(s.batchSelection,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 15)),
                        RadioGroup<bool>(
                          groupValue: _closeBatch,
                          onChanged: (v) =>
                              setState(() => _closeBatch = v ?? false),
                          child: Column(
                            children: [
                              RadioListTile<bool>(
                                value: false,
                                title: Text(s.batchContinuesOption,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                              ),
                              RadioListTile<bool>(
                                value: true,
                                title: Text(s.batchFinishedOption,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ),
                        ),
                        if (qtyErr != null || _error != null) ...[
                          const SizedBox(height: 10),
                          InfoNoticeBar(
                            message: qtyErr ?? _error!,
                            color: AppColors.red,
                            backgroundColor: AppColors.redSoft,
                            icon: Icons.error_outline,
                          ),
                        ],
                        const SizedBox(height: 14),
                        // Distinct Accepted vs Payable Original Quantity panel!
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Wrap(
                            spacing: 20,
                            runSpacing: 12,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s.acceptedQuantity}: $accepted Nos',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                  Text(
                                    '${s.payableOriginalQty}: $total Nos × ${AppFormatters.inrFromPaise(job.ratePaiseSnapshot)}  (Rework $rework = ₹0)',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    s.calculatedEarnings,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  Text(
                                    AppFormatters.inrFromPaise(grossPaise),
                                    style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.green,
                                      fontFeatures: [
                                        FontFeature.tabularFigures()
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 58,
                          child: FilledButton.icon(
                            onPressed: _submitting
                                ? null
                                : () async {
                                    final t =
                                        int.tryParse(_totalCtrl.text.trim());
                                    final rj =
                                        int.tryParse(_rejCtrl.text.trim());
                                    final rw =
                                        int.tryParse(_reworkCtrl.text.trim());
                                    if (t == null || rj == null || rw == null) {
                                      setState(() => _error =
                                          'All quantities must be valid whole numbers.');
                                      return;
                                    }
                                    final err =
                                        BusinessRules.validateQuantities(
                                      totalQty: t,
                                      rejectedQty: rj,
                                      reworkQty: rw,
                                    );
                                    if (err != null) {
                                      setState(() => _error = err);
                                      return;
                                    }
                                    // Final confirmation dialog
                                    final ok = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text(
                                            'Confirm Production Submission'),
                                        content: Text(
                                          'Machine: ${job.machineNumber}\nPart: ${job.partNumber}\nBatch: ${job.displayBatchNumber}\nOriginal Qty: $t Nos (Rej $rj, Rework $rw)\nCalculated Earnings: ${AppFormatters.inrFromPaise(t * job.ratePaiseSnapshot)}\nAction: ${_closeBatch ? "CLOSE ENTIRE BATCH" : "Batch Continues"}',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: Text(s.cancel),
                                          ),
                                          FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: Text(s.confirm),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (ok != true || !mounted) return;
                                    setState(() => _submitting = true);
                                    final String? resErr;
                                    if (!AppConfig.isDemo) {
                                      resErr = await ref
                                          .read(demoAppProvider.notifier)
                                          .submitProductionCompletionLive(
                                            job: job,
                                            totalQty: t,
                                            rejectedQty: rj,
                                            reworkQty: rw,
                                            closeBatch: _closeBatch,
                                            remarks:
                                                _remarksCtrl.text.trim().isEmpty
                                                    ? null
                                                    : _remarksCtrl.text.trim(),
                                          );
                                    } else {
                                      resErr = ref
                                          .read(demoAppProvider.notifier)
                                          .submitProductionCompletion(
                                            job: job,
                                            totalQty: t,
                                            rejectedQty: rj,
                                            reworkQty: rw,
                                            closeBatch: _closeBatch,
                                            rejectionReason:
                                                rj > 0 ? _rejReason : null,
                                            remarks:
                                                _remarksCtrl.text.trim().isEmpty
                                                    ? null
                                                    : _remarksCtrl.text.trim(),
                                          );
                                    }
                                    if (!context.mounted) return;
                                    if (resErr != null) {
                                      setState(() {
                                        _error = friendlyErrorMessage(resErr);
                                        _submitting = false;
                                      });
                                      return;
                                    }
                                    await showDialog<void>(
                                      context: context,
                                      barrierDismissible: false,
                                      builder: (ctx) => AlertDialog(
                                        icon: const Icon(
                                          Icons.check_circle,
                                          color: AppColors.green,
                                          size: 46,
                                        ),
                                        title: const Text(
                                          'Production Submitted Successfully',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800),
                                        ),
                                        content: Text(
                                          '${job.machineNumber} • ${job.partNumber}\n'
                                          'Batch: ${job.displayBatchNumber}\n'
                                          'Payable Qty: $t Nos (Rej $rj, Rework $rw)\n'
                                          'Estimated Earnings: ${AppFormatters.inrFromPaise(t * job.ratePaiseSnapshot)}\n\n'
                                          '${app.isOffline ? "Saved offline and queued for sync." : "Sent for Production Supervisor approval."}',
                                          textAlign: TextAlign.center,
                                        ),
                                        actionsAlignment:
                                            MainAxisAlignment.center,
                                        actions: [
                                          OutlinedButton(
                                            onPressed: () {
                                              Navigator.pop(ctx);
                                              context.go('/employee/earnings');
                                            },
                                            child: const Text('View Earnings'),
                                          ),
                                          FilledButton(
                                            onPressed: () {
                                              Navigator.pop(ctx);
                                              context.go('/employee/dashboard');
                                            },
                                            child: const Text('Go to Dashboard'),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                            icon: const Icon(Icons.check_circle_outline),
                            label: Text(s.submitForApproval),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
