import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/entities/entities.dart';
import '../../domain/rules/business_rules.dart';

enum DashboardDatePreset {
  allRecords('All Records'),
  today('Today'),
  yesterday('Yesterday'),
  currentWeek('Current Week'),
  currentMonth('Current Month'),
  previousMonth('Previous Month'),
  custom('Custom Range');

  const DashboardDatePreset(this.label);
  final String label;
}

class DashboardFilterState {
  const DashboardFilterState({
    this.datePreset = DashboardDatePreset.allRecords,
    this.customFrom,
    this.customTo,
    this.selectedBuId,
    this.shiftFilter,
  });

  final DashboardDatePreset datePreset;
  final DateTime? customFrom;
  final DateTime? customTo;
  final String? selectedBuId; // null = all active BUs
  final String? shiftFilter; // null = all, 'DAY', 'NIGHT'

  ({DateTime? from, DateTime? to}) resolveDates(DateTime opToday) {
    final today = BusinessRules.dateOnly(opToday);
    return switch (datePreset) {
      DashboardDatePreset.allRecords => (from: null, to: null),
      DashboardDatePreset.today => (from: today, to: today),
      DashboardDatePreset.yesterday => (
          from: today.subtract(const Duration(days: 1)),
          to: today.subtract(const Duration(days: 1)),
        ),
      DashboardDatePreset.currentWeek => (
          from: today.subtract(Duration(days: today.weekday - 1)),
          to: today,
        ),
      DashboardDatePreset.currentMonth => (
          from: DateTime(today.year, today.month, 1),
          to: DateTime(today.year, today.month + 1, 0),
        ),
      DashboardDatePreset.previousMonth => (
          from: DateTime(today.year, today.month - 1, 1),
          to: DateTime(today.year, today.month, 0),
        ),
      DashboardDatePreset.custom => (
          from: customFrom != null ? BusinessRules.dateOnly(customFrom!) : null,
          to: customTo != null ? BusinessRules.dateOnly(customTo!) : null,
        ),
    };
  }

  String scopeLabel(DateTime opToday) {
    final r = resolveDates(opToday);
    if (r.from == null && r.to == null) return 'All Operational Dates';
    if (r.from != null && r.to != null && r.from == r.to) {
      return AppFormatters.dateIst(r.from!);
    }
    return '${r.from != null ? AppFormatters.dateIst(r.from!) : '...'} – ${r.to != null ? AppFormatters.dateIst(r.to!) : '...'}';
  }

  List<ProductionJob> applyJobs(List<ProductionJob> jobs, DateTime opToday) {
    final r = resolveDates(opToday);
    return jobs.where((j) {
      if (selectedBuId != null && j.buId != selectedBuId) return false;
      if (shiftFilter != null && j.shiftType.name.toUpperCase() != shiftFilter) {
        return false;
      }
      final op = BusinessRules.dateOnly(j.shiftDate);
      if (r.from != null && op.isBefore(r.from!)) return false;
      if (r.to != null && op.isAfter(r.to!)) return false;
      return true;
    }).toList();
  }

  DashboardFilterState copyWith({
    DashboardDatePreset? datePreset,
    DateTime? customFrom,
    DateTime? customTo,
    String? Function()? selectedBuId,
    String? Function()? shiftFilter,
  }) =>
      DashboardFilterState(
        datePreset: datePreset ?? this.datePreset,
        customFrom: customFrom ?? this.customFrom,
        customTo: customTo ?? this.customTo,
        selectedBuId: selectedBuId != null ? selectedBuId() : this.selectedBuId,
        shiftFilter: shiftFilter != null ? shiftFilter() : this.shiftFilter,
      );
}

class DashboardFilterBar extends StatelessWidget {
  const DashboardFilterBar({
    super.key,
    required this.filter,
    required this.activeBus,
    required this.operationalToday,
    required this.onChanged,
  });

  final DashboardFilterState filter;
  final List<BusinessUnit> activeBus;
  final DateTime operationalToday;
  final ValueChanged<DashboardFilterState> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.filter_list, size: 18, color: AppColors.navy),
                SizedBox(width: 6),
                Text(
                  'Filters',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
            SizedBox(
              width: 175,
              child: DropdownButtonFormField<DashboardDatePreset>(
                initialValue: filter.datePreset,
                isDense: true,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Date Range',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: DashboardDatePreset.values
                    .map((p) => DropdownMenuItem(
                          value: p,
                          child: Text(p.label, style: const TextStyle(fontSize: 13)),
                        ))
                    .toList(),
                onChanged: (v) async {
                  if (v == null) return;
                  if (v == DashboardDatePreset.custom) {
                    final range = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2025),
                      lastDate: DateTime(2030),
                      initialDateRange: DateTimeRange(
                        start: filter.customFrom ??
                            operationalToday.subtract(const Duration(days: 7)),
                        end: filter.customTo ?? operationalToday,
                      ),
                    );
                    if (range != null) {
                      onChanged(filter.copyWith(
                        datePreset: v,
                        customFrom: range.start,
                        customTo: range.end,
                      ));
                    }
                    return;
                  }
                  onChanged(filter.copyWith(datePreset: v));
                },
              ),
            ),
            SizedBox(
              width: 215,
              child: DropdownButtonFormField<String?>(
                initialValue: filter.selectedBuId,
                isDense: true,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Business Unit',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Active Business Units',
                        style: TextStyle(fontSize: 13)),
                  ),
                  ...activeBus.map((bu) => DropdownMenuItem<String?>(
                        value: bu.id,
                        child: Text(bu.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13)),
                      )),
                ],
                onChanged: (v) =>
                    onChanged(filter.copyWith(selectedBuId: () => v)),
              ),
            ),
            SizedBox(
              width: 150,
              child: DropdownButtonFormField<String?>(
                initialValue: filter.shiftFilter,
                isDense: true,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Shift',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: const [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Shifts', style: TextStyle(fontSize: 13)),
                  ),
                  DropdownMenuItem<String?>(
                    value: 'DAY',
                    child: Text('Day (8AM–8PM)', style: TextStyle(fontSize: 13)),
                  ),
                  DropdownMenuItem<String?>(
                    value: 'NIGHT',
                    child: Text('Night (8PM–8AM)', style: TextStyle(fontSize: 13)),
                  ),
                ],
                onChanged: (v) =>
                    onChanged(filter.copyWith(shiftFilter: () => v)),
              ),
            ),
            Text(
              'Scope: ${filter.scopeLabel(operationalToday)}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared sort priority for Live Machine Status:
/// 1. Quality Hold -> 2. Pending FPI -> 3. Active Production -> 4. No Active Job
int machineStatusSortPriority(ProductionJob? active, bool hasConflict) {
  if (active == null) return 4;
  if (hasConflict ||
      active.status == JobStatus.onHold ||
      active.fpiStatus == FpiStatus.qualityHold) {
    return 1;
  }
  if (active.fpiStatus == FpiStatus.pendingQualityApproval ||
      active.fpiStatus == FpiStatus.notSubmitted ||
      active.fpiStatus == FpiStatus.reinspectionRequired ||
      active.fpiStatus == FpiStatus.rejected) {
    return 2;
  }
  return 3;
}
