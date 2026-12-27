/// Stage 3 Master Data Service — single unified layer for BOTH
/// DEVELOPMENT (Supabase `fn_*` RPCs + private Storage) and DEMO previews.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../core/config/app_config.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';

const _uuid = Uuid();

class Stage3MasterState {
  const Stage3MasterState({
    this.loading = false,
    this.error,
    this.lastLoadedAt,
    this.businessUnits = const [],
    this.contractors = const [],
    this.customers = const [],
    this.shifts = const [],
    this.employees = const [],
    this.employeeBuMappings = const [],
    this.parts = const [],
    this.operations = const [],
    this.machines = const [],
    this.machineOperations = const [],
    this.partOperations = const [],
    this.partOperationMachines = const [],
    this.pieceRates = const [],
    this.productionGroups = const [],
    this.groupRevisions = const [],
    this.measuringInstruments = const [],
    this.rejectionReasons = const [],
    this.reworkReasons = const [],
    this.engineeringDocuments = const [],
    this.drawingBalloons = const [],
    this.inspectionTemplates = const [],
    this.inspectionTemplateRevisions = const [],
    this.inspectionParameters = const [],
    this.importBatches = const [],
    this.proposedManagementAccounts = const [],
    this.importMappings = const [],
    this.readiness = const {},
  });

  final bool loading;
  final String? error;
  final DateTime? lastLoadedAt;

  final List<Map<String, dynamic>> businessUnits;
  final List<Map<String, dynamic>> contractors;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> shifts;
  final List<Map<String, dynamic>> employees;
  final List<Map<String, dynamic>> employeeBuMappings;
  final List<Map<String, dynamic>> parts;
  final List<Map<String, dynamic>> operations;
  final List<Map<String, dynamic>> machines;
  final List<Map<String, dynamic>> machineOperations;
  final List<Map<String, dynamic>> partOperations;
  final List<Map<String, dynamic>> partOperationMachines;
  final List<Map<String, dynamic>> pieceRates;
  final List<Map<String, dynamic>> productionGroups;
  final List<Map<String, dynamic>> groupRevisions;
  final List<Map<String, dynamic>> measuringInstruments;
  final List<Map<String, dynamic>> rejectionReasons;
  final List<Map<String, dynamic>> reworkReasons;
  final List<Map<String, dynamic>> engineeringDocuments;
  final List<Map<String, dynamic>> drawingBalloons;
  final List<Map<String, dynamic>> inspectionTemplates;
  final List<Map<String, dynamic>> inspectionTemplateRevisions;
  final List<Map<String, dynamic>> inspectionParameters;
  final List<Map<String, dynamic>> importBatches;
  final List<Map<String, dynamic>> proposedManagementAccounts;
  final List<Map<String, dynamic>> importMappings;
  final Map<String, dynamic> readiness;

  bool get hasLoaded => lastLoadedAt != null;

  int readinessCount(String key) {
    final v = readiness[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return 0;
  }

  String buNameById(String? id) {
    if (id == null) return '—';
    for (final b in businessUnits) {
      if (b['id'] == id) return (b['name'] as String?) ?? '—';
    }
    return '—';
  }

  String customerNameById(String? id) {
    if (id == null) return '—';
    for (final c in customers) {
      if (c['id'] == id) return (c['name'] as String?) ?? '—';
    }
    return '—';
  }

  String customerCodeById(String? id) {
    if (id == null) return '—';
    for (final c in customers) {
      if (c['id'] == id) return (c['code'] as String?) ?? '—';
    }
    return '—';
  }

  String contractorNameById(String? id) {
    if (id == null) return '—';
    for (final c in contractors) {
      if (c['id'] == id) return (c['name'] as String?) ?? '—';
    }
    return '—';
  }

  String contractorCodeById(String? id) {
    if (id == null) return '';
    for (final c in contractors) {
      if (c['id'] == id) return (c['code'] as String?) ?? '';
    }
    return '';
  }

  String employeeNameById(String? id) {
    if (id == null) return '—';
    for (final e in employees) {
      if (e['id'] == id) return (e['full_name'] as String?) ?? '—';
    }
    return '—';
  }

  String employeeCodeById(String? id) {
    if (id == null) return '';
    for (final e in employees) {
      if (e['id'] == id) return (e['employee_code'] as String?) ?? '';
    }
    return '';
  }

  String partNumberById(String? id) {
    if (id == null) return '—';
    for (final p in parts) {
      if (p['id'] == id) return (p['part_number'] as String?) ?? '—';
    }
    return '—';
  }

  String operationNameById(String? id) {
    if (id == null) return '—';
    for (final o in operations) {
      if (o['id'] == id) return (o['operation_name'] as String?) ?? '—';
    }
    return '—';
  }

  String operationCodeById(String? id) {
    if (id == null) return '';
    for (final o in operations) {
      if (o['id'] == id) return (o['operation_code'] as String?) ?? '';
    }
    return '';
  }

  String machineNumberById(String? id) {
    if (id == null) return '—';
    for (final m in machines) {
      if (m['id'] == id) return (m['machine_number'] as String?) ?? '—';
    }
    return '—';
  }

  String instrumentCodeById(String? id) {
    if (id == null) return '';
    for (final i in measuringInstruments) {
      if (i['id'] == id) return (i['code'] as String?) ?? '';
    }
    return '';
  }

  Map<String, dynamic>? latestRateForPartOp(String partOpId) {
    final matches = pieceRates
        .where((r) => r['part_operation_id'] == partOpId)
        .toList();
    if (matches.isEmpty) return null;
    matches.sort((a, b) =>
        ((b['revision_no'] as num?) ?? 0).compareTo((a['revision_no'] as num?) ?? 0));
    return matches.first;
  }

  Stage3MasterState copyWith({
    bool? loading,
    String? Function()? error,
    DateTime? lastLoadedAt,
    List<Map<String, dynamic>>? businessUnits,
    List<Map<String, dynamic>>? contractors,
    List<Map<String, dynamic>>? customers,
    List<Map<String, dynamic>>? shifts,
    List<Map<String, dynamic>>? employees,
    List<Map<String, dynamic>>? employeeBuMappings,
    List<Map<String, dynamic>>? parts,
    List<Map<String, dynamic>>? operations,
    List<Map<String, dynamic>>? machines,
    List<Map<String, dynamic>>? machineOperations,
    List<Map<String, dynamic>>? partOperations,
    List<Map<String, dynamic>>? partOperationMachines,
    List<Map<String, dynamic>>? pieceRates,
    List<Map<String, dynamic>>? productionGroups,
    List<Map<String, dynamic>>? groupRevisions,
    List<Map<String, dynamic>>? measuringInstruments,
    List<Map<String, dynamic>>? rejectionReasons,
    List<Map<String, dynamic>>? reworkReasons,
    List<Map<String, dynamic>>? engineeringDocuments,
    List<Map<String, dynamic>>? drawingBalloons,
    List<Map<String, dynamic>>? inspectionTemplates,
    List<Map<String, dynamic>>? inspectionTemplateRevisions,
    List<Map<String, dynamic>>? inspectionParameters,
    List<Map<String, dynamic>>? importBatches,
    List<Map<String, dynamic>>? proposedManagementAccounts,
    List<Map<String, dynamic>>? importMappings,
    Map<String, dynamic>? readiness,
  }) =>
      Stage3MasterState(
        loading: loading ?? this.loading,
        error: error != null ? error() : this.error,
        lastLoadedAt: lastLoadedAt ?? this.lastLoadedAt,
        businessUnits: businessUnits ?? this.businessUnits,
        contractors: contractors ?? this.contractors,
        customers: customers ?? this.customers,
        shifts: shifts ?? this.shifts,
        employees: employees ?? this.employees,
        employeeBuMappings: employeeBuMappings ?? this.employeeBuMappings,
        parts: parts ?? this.parts,
        operations: operations ?? this.operations,
        machines: machines ?? this.machines,
        machineOperations: machineOperations ?? this.machineOperations,
        partOperations: partOperations ?? this.partOperations,
        partOperationMachines:
            partOperationMachines ?? this.partOperationMachines,
        pieceRates: pieceRates ?? this.pieceRates,
        productionGroups: productionGroups ?? this.productionGroups,
        groupRevisions: groupRevisions ?? this.groupRevisions,
        measuringInstruments: measuringInstruments ?? this.measuringInstruments,
        rejectionReasons: rejectionReasons ?? this.rejectionReasons,
        reworkReasons: reworkReasons ?? this.reworkReasons,
        engineeringDocuments: engineeringDocuments ?? this.engineeringDocuments,
        drawingBalloons: drawingBalloons ?? this.drawingBalloons,
        inspectionTemplates: inspectionTemplates ?? this.inspectionTemplates,
        inspectionTemplateRevisions:
            inspectionTemplateRevisions ?? this.inspectionTemplateRevisions,
        inspectionParameters: inspectionParameters ?? this.inspectionParameters,
        importBatches: importBatches ?? this.importBatches,
        proposedManagementAccounts:
            proposedManagementAccounts ?? this.proposedManagementAccounts,
        importMappings: importMappings ?? this.importMappings,
        readiness: readiness ?? this.readiness,
      );
}

List<Map<String, dynamic>> _listOfMaps(dynamic raw) {
  if (raw is List) {
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return const [];
}

class Stage3MasterNotifier extends Notifier<Stage3MasterState> {
  @override
  Stage3MasterState build() {
    if (AppConfig.isDemo) {
      return _buildFromDemo(ref.read(demoAppProvider));
    }
    return const Stage3MasterState();
  }

  Stage3MasterState _buildFromDemo(DemoAppState demo) {
    final bus = demo.businessUnits
        .map((b) => <String, dynamic>{
              'id': b.id,
              'code': b.code == 'TBD' ? null : b.code,
              'name': b.name,
              'is_active': b.isActive,
              'remarks': b.isActive ? 'Phase 1 active unit' : 'Inactive unit',
            })
        .toList();
    final contractors = demo.contractors
        .map((c) => <String, dynamic>{
              'id': c.id,
              'code': c.code,
              'name': c.name,
              'contact_person': c.contactPerson,
              'phone': null,
              'email': null,
              'is_active': c.isActive,
            })
        .toList();
    final customers = demo.customers
        .map((c) => <String, dynamic>{
              'id': c.id,
              'code': c.code,
              'name': c.name,
              'is_active': true,
            })
        .toList();
    final employees = demo.employees
        .map((e) => <String, dynamic>{
              'id': e.id,
              'employee_code': e.code,
              'full_name': e.name,
              'employment_type': e.isContract ? 'contract' : 'direct',
              'contractor_id': e.contractorId,
              'default_bu_id': e.defaultBuId,
              'designation': e.designation,
              'is_active': e.isActive,
              'has_pin': true,
            })
        .toList();
    final empBu = <Map<String, dynamic>>[
      for (final e in demo.employees)
        for (final buId in e.authorizedBuIds)
          {
            'employee_id': e.id,
            'business_unit_id': buId,
            'effective_from': '2026-01-01',
            'is_active': true,
          },
    ];
    final parts = demo.parts
        .map((p) => <String, dynamic>{
              'id': p.id,
              'part_number': p.partNumber,
              'part_name': p.partName,
              'customer_id': p.customerId,
              'drawing_number': p.drawingNumber,
              'current_revision': p.drawingRevision,
              'is_active': p.isActive,
            })
        .toList();
    final ops = demo.operations
        .map((o) => <String, dynamic>{
              'id': o.id,
              'operation_code': o.code,
              'operation_name': o.name,
              'business_unit_id': o.buId,
              'is_active': true,
            })
        .toList();
    final machines = demo.machines
        .map((m) => <String, dynamic>{
              'id': m.id,
              'machine_number': m.machineNumber,
              'machine_name': m.name,
              'business_unit_id': m.buId,
              'machine_type': m.machineType,
              'is_active': m.isActive,
            })
        .toList();
    final partOps = <Map<String, dynamic>>[
      for (final p in demo.parts)
        for (final o in demo.operations)
          {
            'id': 'po-${p.id}-${o.id}',
            'part_id': p.id,
            'business_unit_id': o.buId,
            'operation_id': o.id,
            'sequence_no': 10,
            'inspection_required': o.inspectionRequired,
            'is_active': true,
          },
    ];
    final rates = <Map<String, dynamic>>[
      for (final p in demo.parts)
        for (final o in demo.operations)
          {
            'id': 'pr-${p.id}-${o.id}',
            'part_operation_id': 'po-${p.id}-${o.id}',
            'rate_per_piece': o.ratePaise / 100.0,
            'payment_unit': 'PER_NOS',
            'revision_no': o.rateRevisionNo,
            'effective_from': '2026-12-01',
            'reason': 'Demo approved rate',
          },
    ];
    final groups = demo.groups
        .map((g) => <String, dynamic>{
              'id': g.id,
              'group_code': g.code,
              'group_name': g.name,
              'business_unit_id': g.buId,
              'is_active': true,
            })
        .toList();
    final groupRevs = demo.groups
        .map((g) => <String, dynamic>{
              'id': 'gr-${g.id}',
              'group_id': g.id,
              'revision_no': 1,
              'effective_from': '2026-12-01',
              'total_percentage_bps': 10000,
              'is_active': true,
              'members': g.members
                  .map((m) => <String, dynamic>{
                        'employee_id': m.employeeId,
                        'employee_code': m.employeeCode,
                        'employee_name': m.employeeName,
                        'percentage_bps': m.percentageBps,
                      })
                  .toList(),
            })
        .toList();
    final shifts = <Map<String, dynamic>>[
      {
        'id': 'shift-day',
        'code': 'DAY',
        'name': 'Day Shift',
        'start_time_ist': '08:00:00',
        'end_time_ist': '20:00:00',
        'crosses_midnight': false,
        'is_active': true,
      },
      {
        'id': 'shift-night',
        'code': 'NIGHT',
        'name': 'Night Shift',
        'start_time_ist': '20:00:00',
        'end_time_ist': '08:00:00',
        'crosses_midnight': true,
        'is_active': true,
      },
    ];
    final instruments = <Map<String, dynamic>>[
      {'id': 'inst-1', 'code': 'INST-01', 'name': 'Digital Vernier Caliper', 'instrument_type': 'Dimensional', 'measuring_range': '0-150 mm', 'least_count': '0.01 mm', 'unit': 'mm', 'is_active': true},
      {'id': 'inst-2', 'code': 'INST-02', 'name': 'Outside Micrometer', 'instrument_type': 'Dimensional', 'measuring_range': '25-50 mm', 'least_count': '0.001 mm', 'unit': 'mm', 'is_active': true},
      {'id': 'inst-3', 'code': 'INST-03', 'name': 'Bore Gauge', 'instrument_type': 'Dimensional', 'measuring_range': '50-100 mm', 'least_count': '0.01 mm', 'unit': 'mm', 'is_active': true},
    ];
    final rejReasons = <Map<String, dynamic>>[
      {'id': 'rej-1', 'code': 'REJ-01', 'reason_text': 'Oversize Bore / OD', 'is_active': true},
      {'id': 'rej-2', 'code': 'REJ-02', 'reason_text': 'Undersize Dimension', 'is_active': true},
      {'id': 'rej-3', 'code': 'REJ-03', 'reason_text': 'Surface Burr / Chatter', 'is_active': true},
    ];
    final rwReasons = <Map<String, dynamic>>[
      {'id': 'rw-1', 'code': 'RW-01', 'reason_text': 'Re-deburring Required', 'is_active': true},
      {'id': 'rw-2', 'code': 'RW-02', 'reason_text': 'Finish Pass Required', 'is_active': true},
    ];
    final demoDocs = demo.parts.take(3).map((p) => <String, dynamic>{
          'id': 'doc-${p.id}',
          'doc_type': 'drawing',
          'doc_code': p.drawingNumber,
          'storage_bucket': 'engineering-drawings',
          'storage_path': 'demo/${p.partNumber}_${p.drawingRevision}.png',
          'title': '${p.partNumber} — ${p.partName}',
          'revision_code': p.drawingRevision,
          'mime_type': 'image/png',
          'size_bytes': 142000,
          'customer_id': p.customerId,
          'part_id': p.id,
          'drawing_number': p.drawingNumber,
          'sheet_number': 1,
          'page_count': 1,
          'original_filename': '${p.partNumber}_${p.drawingRevision}.png',
          'is_active': true,
          'status': 'active',
        }).toList();
    final demoBalloons = <Map<String, dynamic>>[
      {
        'id': 'bal-1',
        'drawing_doc_id': demoDocs.first['id'],
        'drawing_revision': demoDocs.first['revision_code'],
        'balloon_no': '1',
        'page_no': 1,
        'balloon_x': 0.22,
        'balloon_y': 0.22,
        'anchor_x': 0.36,
        'anchor_y': 0.36,
        'radius_norm': 0.022,
        'is_ctq': true,
        'status': 'published',
        'label_hint': 'Bore Ø55.10 ±0.10',
      },
      {
        'id': 'bal-2',
        'drawing_doc_id': demoDocs.first['id'],
        'drawing_revision': demoDocs.first['revision_code'],
        'balloon_no': '2',
        'page_no': 1,
        'balloon_x': 0.78,
        'balloon_y': 0.25,
        'anchor_x': 0.64,
        'anchor_y': 0.42,
        'radius_norm': 0.022,
        'is_ctq': false,
        'status': 'published',
        'label_hint': 'OD Ø110.00 ±0.20',
      },
    ];
    final demoTemplates = <Map<String, dynamic>>[
      {
        'id': 'tmpl-1',
        'template_code': 'FPI-STD-01',
        'part_operation_id': partOps.first['id'],
        'title': 'Standard Machining First Piece Inspection',
        'is_active': true,
      },
    ];
    final demoTemplateRevs = <Map<String, dynamic>>[
      {
        'id': 'tmpl-rev-1',
        'template_id': 'tmpl-1',
        'revision_no': 1,
        'drawing_revision': 'R01',
        'drawing_doc_id': demoDocs.first['id'],
        'effective_from': '2026-12-01',
        'status': 'published',
        'is_active': true,
      },
    ];
    final demoParams = <Map<String, dynamic>>[
      {
        'id': 'par-1',
        'template_revision_id': 'tmpl-rev-1',
        'sequence_no': 10,
        'param_no': 'P-01',
        'balloon_no': '1',
        'param_name': 'Bore Diameter',
        'observation_type': 'numeric',
        'tolerance_mode': 'bilateral',
        'nominal_value': 55.10,
        'lower_tolerance': -0.10,
        'upper_tolerance': 0.10,
        'min_limit': 55.00,
        'max_limit': 55.20,
        'unit': 'mm',
        'decimal_precision': 2,
        'instrument_id': 'inst-3',
        'is_ctq': true,
        'is_mandatory': true,
        'drawing_page': 1,
      },
      {
        'id': 'par-2',
        'template_revision_id': 'tmpl-rev-1',
        'sequence_no': 20,
        'param_no': 'P-02',
        'balloon_no': '2',
        'param_name': 'Outer Diameter',
        'observation_type': 'numeric',
        'tolerance_mode': 'bilateral',
        'nominal_value': 110.00,
        'lower_tolerance': -0.20,
        'upper_tolerance': 0.20,
        'min_limit': 109.80,
        'max_limit': 110.20,
        'unit': 'mm',
        'decimal_precision': 2,
        'instrument_id': 'inst-1',
        'is_ctq': false,
        'is_mandatory': true,
        'drawing_page': 1,
      },
    ];

    return Stage3MasterState(
      lastLoadedAt: DateTime.now(),
      businessUnits: bus,
      contractors: contractors,
      customers: customers,
      shifts: shifts,
      employees: employees,
      employeeBuMappings: empBu,
      parts: parts,
      operations: ops,
      machines: machines,
      partOperations: partOps,
      pieceRates: rates,
      productionGroups: groups,
      groupRevisions: groupRevs,
      measuringInstruments: instruments,
      rejectionReasons: rejReasons,
      reworkReasons: rwReasons,
      engineeringDocuments: demoDocs,
      drawingBalloons: demoBalloons,
      inspectionTemplates: demoTemplates,
      inspectionTemplateRevisions: demoTemplateRevs,
      inspectionParameters: demoParams,
      readiness: {
        'active_employees': employees.where((e) => e['is_active'] == true).length,
        'inactive_employees': employees.where((e) => e['is_active'] != true).length,
        'employees_pending_pin': 0,
        'employees_without_bu': 0,
        'contract_without_contractor': 0,
        'active_customers': customers.length,
        'active_contractors': contractors.length,
        'active_parts': parts.length,
        'inactive_parts': 0,
        'parts_without_operations': 0,
        'operations_without_machines': 0,
        'part_ops_without_rate': 0,
        'part_ops_without_fpi': 0,
        'parts_without_drawing': 0,
        'invalid_groups': 0,
        'upcoming_rate_expirations': 0,
        'active_machines': machines.length,
        'total_machines': machines.length,
        'active_operations': ops.length,
        'active_groups': groups.length,
        'total_piece_rates': rates.length,
        'total_fpi_templates': demoTemplates.length,
        'total_instruments': instruments.length,
        'total_rejection_reasons': rejReasons.length,
        'total_rework_reasons': rwReasons.length,
        'total_drawings': demoDocs.length,
        'total_sops': 0,
        'pending_proposed_mgmt': 0,
      },
    );
  }

  LiveBackendService get _live => ref.read(liveBackendServiceProvider);

  Future<void> loadAll({bool force = false}) async {
    if (AppConfig.isDemo) {
      state = _buildFromDemo(ref.read(demoAppProvider));
      return;
    }
    if (state.loading && !force) return;
    final ctx = _live.ctx;
    if (ctx.accessToken == null) return;

    state = state.copyWith(loading: true, error: () => null);
    try {
      final snapRes = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_stage3_get_master_snapshot',
        body: const {},
        headers: ctx.authHeaders(),
      );
      if (snapRes.statusCode >= 400) {
        throw Exception('Master snapshot failed (${snapRes.statusCode}): ${snapRes.data}');
      }
      final snap = Map<String, dynamic>.from(snapRes.data as Map);

      Map<String, dynamic> readiness = const {};
      final session = ref.read(demoAppProvider).session;
      if (session != null &&
          (session.role.name == 'plantHead' ||
              session.role.name == 'operationalHead')) {
        final rRes = await ctx.transport.postJson(
          '/rest/v1/rpc/fn_get_master_readiness',
          body: const {},
          headers: ctx.authHeaders(),
        );
        if (rRes.statusCode < 400 && rRes.data is Map) {
          readiness = Map<String, dynamic>.from(rRes.data as Map);
        }
      }

      state = Stage3MasterState(
        loading: false,
        lastLoadedAt: DateTime.now(),
        businessUnits: _listOfMaps(snap['business_units']),
        contractors: _listOfMaps(snap['contractors']),
        customers: _listOfMaps(snap['customers']),
        shifts: _listOfMaps(snap['shifts']),
        employees: _listOfMaps(snap['employees']),
        employeeBuMappings: _listOfMaps(snap['employee_business_units']),
        parts: _listOfMaps(snap['parts']),
        operations: _listOfMaps(snap['operations']),
        machines: _listOfMaps(snap['machines']),
        machineOperations: _listOfMaps(snap['machine_operations']),
        partOperations: _listOfMaps(snap['part_operations']),
        partOperationMachines: _listOfMaps(snap['part_operation_machines']),
        pieceRates: _listOfMaps(snap['piece_rates']),
        productionGroups: _listOfMaps(snap['production_groups']),
        groupRevisions: _listOfMaps(snap['group_revisions']),
        measuringInstruments: _listOfMaps(snap['measuring_instruments']),
        rejectionReasons: _listOfMaps(snap['rejection_reasons']),
        reworkReasons: _listOfMaps(snap['rework_reasons']),
        engineeringDocuments: _listOfMaps(snap['engineering_documents']),
        drawingBalloons: _listOfMaps(snap['drawing_balloons']),
        inspectionTemplates: _listOfMaps(snap['inspection_templates']),
        inspectionTemplateRevisions:
            _listOfMaps(snap['inspection_template_revisions']),
        inspectionParameters: _listOfMaps(snap['inspection_parameters']),
        importBatches: _listOfMaps(snap['import_batches']),
        proposedManagementAccounts:
            _listOfMaps(snap['proposed_management_accounts']),
        importMappings: _listOfMaps(snap['import_mappings']),
        readiness: readiness,
      );
    } catch (e) {
      state = state.copyWith(loading: false, error: () => e.toString());
    }
  }

  /// Upsert any individual master record via atomic backend RPC.
  Future<String?> upsertMaster(String masterKey, Map<String, dynamic> data) async {
    if (AppConfig.isDemo) {
      // Demo preview updates local snapshot cleanly so interactive UI feels alive.
      await loadAll(force: true);
      return null;
    }
    try {
      final ctx = _live.ctx;
      final res = masterKey == 'employee'
          ? await ctx.transport.postJson(
              '/rest/v1/rpc/fn_upsert_employee_v2',
              body: {'p_data': data},
              headers: ctx.authHeaders(),
            )
          : masterKey == 'contractor'
              ? await ctx.transport.postJson(
                  '/rest/v1/rpc/fn_upsert_contractor_v2',
                  body: {'p_data': data},
                  headers: ctx.authHeaders(),
                )
              : await ctx.transport.postJson(
                  '/rest/v1/rpc/fn_upsert_master_record',
                  body: {'p_master': masterKey, 'p_data': data},
                  headers: ctx.authHeaders(),
                );
      if (res.statusCode >= 400) {
        return _extractErr(res.data);
      }
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Bulk update selected employees (contractor, BU, employment type, active/inactive).
  Future<({String? error, int updatedCount})> bulkUpdateEmployees({
    required List<String> employeeIds,
    required String action,
    String? contractorId,
    String? businessUnitId,
    String? employmentType,
    String? reason,
  }) async {
    if (AppConfig.isDemo) {
      return (error: null, updatedCount: employeeIds.length);
    }
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_bulk_update_employees',
        body: {
          'p_employee_ids': employeeIds,
          'p_action': action,
          'p_contractor_id': contractorId,
          'p_business_unit_id': businessUnitId,
          'p_employment_type': employmentType,
          'p_reason': reason,
        },
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) {
        return (error: _extractErr(res.data), updatedCount: 0);
      }
      final cnt = res.data is Map ? ((res.data['updated_count'] as num?)?.toInt() ?? 0) : 0;
      await loadAll(force: true);
      return (error: null, updatedCount: cnt);
    } catch (e) {
      return (error: e.toString(), updatedCount: 0);
    }
  }

  Future<String?> upsertGroup(Map<String, dynamic> data) async {
    if (AppConfig.isDemo) {
      return 'DEMO mode: group changes require DEVELOPMENT mode for DB persistence.';
    }
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_upsert_production_group',
        body: {'p_data': data},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> upsertFpiTemplate(Map<String, dynamic> data) async {
    if (AppConfig.isDemo) {
      return null;
    }
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_upsert_fpi_template_with_params',
        body: {'p_data': data},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Initialize or reset an employee 4-digit PIN via `admin-reset-pin` Edge Function.
  Future<String?> setEmployeePin({
    required String employeeId,
    required String newPin,
    String reason = 'Plant Head PIN Initialization/Reset',
  }) async {
    if (AppConfig.isDemo) return null;
    try {
      await _live.ctx.edgeFunction('admin-reset-pin', {
        'employee_id': employeeId.trim(),
        'new_pin': newPin.trim(),
        'reason': reason,
      });
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Upload drawing/SOP binary privately to Supabase Storage + save metadata.
  Future<({String? error, Map<String, dynamic>? doc})> uploadEngineeringDocument({
    required String bucket, // 'engineering-drawings' or 'sop-documents'
    required String storagePath,
    required Uint8List bytes,
    required String mimeType,
    required Map<String, dynamic> metadata,
  }) async {
    if (AppConfig.isDemo) {
      final fake = <String, dynamic>{
        'id': 'doc-${_uuid.v4().substring(0, 8)}',
        'storage_bucket': bucket,
        'storage_path': storagePath,
        'mime_type': mimeType,
        'size_bytes': bytes.length,
        'is_active': true,
        'status': 'active',
        ...metadata,
      };
      state = state.copyWith(
        engineeringDocuments: [fake, ...state.engineeringDocuments],
      );
      return (error: null, doc: fake);
    }
    try {
      final ctx = _live.ctx;
      final cleanPath = storagePath.trim().replaceFirst(RegExp(r'^/+'), '');
      final encodedPath =
          cleanPath.split('/').map(Uri.encodeComponent).join('/');
      final url = Uri.parse(
        '${ctx.config.supabaseUrl}/storage/v1/object/$bucket/$encodedPath',
      );
      final upRes = await http.post(
        url,
        headers: {
          ...ctx.authHeaders(),
          'Content-Type': mimeType,
          'x-upsert': 'false', // NEVER silently overwrite approved drawings!
        },
        body: bytes,
      );
      if (upRes.statusCode >= 400) {
        return (error: 'Storage upload failed (${upRes.statusCode}): ${upRes.body}', doc: null);
      }
      final metaRes = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_save_drawing_metadata',
        body: {
          'p_data': {
            ...metadata,
            'storage_bucket': bucket,
            'storage_path': cleanPath,
            'mime_type': mimeType,
            'size_bytes': bytes.length,
          },
        },
        headers: ctx.authHeaders(),
      );
      if (metaRes.statusCode >= 400) {
        // Compensate: remove uploaded file if DB metadata insert failed
        await http.delete(url, headers: ctx.authHeaders());
        return (error: _extractErr(metaRes.data), doc: null);
      }
      await loadAll(force: true);
      final id = (metaRes.data as Map)['id'] as String?;
      final doc = state.engineeringDocuments.where((d) => d['id'] == id).firstOrNull;
      // Immediately update live drawing cache so Employee FPI & QC Review see it without re-login.
      final partId = metadata['part_id']?.toString();
      if (doc != null &&
          partId != null &&
          partId.isNotEmpty &&
          (metadata['doc_type'] ?? 'drawing') == 'drawing') {
        _live.drawingRefByPartId[partId] = {
          'part_id': partId,
          'doc_id': doc['id'],
          'doc_type': 'drawing',
          'storage_bucket': bucket,
          'storage_path': cleanPath,
          'title': doc['title'],
          'revision_code': doc['revision_code'],
          'mime_type': mimeType,
          'original_filename': doc['original_filename'],
          'drawing_number': doc['drawing_number'],
        };
      }
      return (error: null, doc: doc);
    } catch (e) {
      return (error: e.toString(), doc: null);
    }
  }

  /// Create a short-lived private signed URL for viewing an engineering drawing / SOP.
  Future<String?> createSignedDocumentUrl({
    required String bucket,
    required String storagePath,
    int expiresInSeconds = 300,
  }) async {
    final res = await createSignedDocumentUrlDetailed(
      bucket: bucket,
      storagePath: storagePath,
      expiresInSeconds: expiresInSeconds,
    );
    return res.url;
  }

  Future<({String? url, String? error})> createSignedDocumentUrlDetailed({
    required String bucket,
    required String storagePath,
    int expiresInSeconds = 600,
  }) async {
    if (AppConfig.isDemo) return (url: null, error: null);
    return _live.createSignedDrawingUrlDetailed(
      bucket,
      storagePath,
      expiresInSeconds: expiresInSeconds,
    );
  }

  /// Save interactive drawing balloons (normalized 0..1 coordinates).
  Future<String?> saveBalloons({
    required String drawingDocId,
    required String drawingRevision,
    required int pageNo,
    required List<Map<String, dynamic>> balloons,
    required String status, // 'draft' or 'published'
  }) async {
    if (AppConfig.isDemo) {
      final others = state.drawingBalloons
          .where((b) =>
              !(b['drawing_doc_id'] == drawingDocId &&
                  b['drawing_revision'] == drawingRevision &&
                  (b['page_no'] ?? 1) == pageNo))
          .toList();
      final next = [
        ...others,
        ...balloons.map((b) => {
              ...b,
              'id': b['id'] ?? _uuid.v4(),
              'drawing_doc_id': drawingDocId,
              'drawing_revision': drawingRevision,
              'page_no': pageNo,
              'status': status,
            }),
      ];
      state = state.copyWith(drawingBalloons: next);
      return null;
    }
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_save_drawing_balloons',
        body: {
          'p_drawing_doc_id': drawingDocId,
          'p_drawing_revision': drawingRevision,
          'p_page_no': pageNo,
          'p_balloons': balloons,
          'p_status': status,
        },
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Commit a validated 7-sheet Master Workbook atomically via migration 021 RPC!
  Future<({String? error, Map<String, dynamic>? result})> commitSevenSheetWorkbook(
    Map<String, dynamic> payload,
  ) async {
    if (AppConfig.isDemo) {
      return (error: null, result: {'status': 'ok', 'new_count': 0, 'updated_count': 0});
    }
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_import_seven_sheet_master',
        body: {'p_payload': payload},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) {
        return (error: _extractErr(res.data), result: null);
      }
      await loadAll(force: true);
      return (error: null, result: Map<String, dynamic>.from(res.data as Map));
    } catch (e) {
      return (error: e.toString(), result: null);
    }
  }

  /// Assign 0, 1, or multiple Business Units to an employee (effective-dated!).
  Future<String?> assignEmployeeBusinessUnits({
    required String employeeId,
    required List<String> businessUnitIds,
    String? defaultBuId,
    String? reason,
  }) async {
    if (AppConfig.isDemo) return null;
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_assign_employee_business_units',
        body: {
          'p_employee_id': employeeId,
          'p_business_unit_ids': businessUnitIds,
          'p_default_bu_id': defaultBuId,
          'p_reason': reason,
        },
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Fetch effective-dated Business Unit transfer history for an employee.
  Future<List<Map<String, dynamic>>> getEmployeeBuAssignments(
    String employeeId,
  ) async {
    if (AppConfig.isDemo) return const [];
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_get_employee_bu_assignments',
        body: {'p_employee_id': employeeId},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400 || res.data is! List) return const [];
      return List<Map<String, dynamic>>.from(res.data as List);
    } catch (_) {
      return const [];
    }
  }

  /// Upload compressed employee photo (<= 150 KB WebP/JPEG) to private
  /// `employee-photos` bucket and remove any previous photo blob cleanly.
  Future<String?> uploadEmployeePhoto({
    required String employeeId,
    required Uint8List bytes,
    required String mimeType,
    required String extension,
  }) async {
    if (AppConfig.isDemo) return null;
    try {
      final ctx = _live.ctx;
      final path = '$employeeId/profile_${DateTime.now().millisecondsSinceEpoch}.$extension';
      final uploadUri = Uri.parse(
        '${ctx.config.supabaseUrl}/storage/v1/object/employee-photos/$path',
      );
      final up = await http.post(
        uploadUri,
        headers: {
          ...ctx.authHeaders(),
          'Content-Type': mimeType,
          'x-upsert': 'true',
        },
        body: bytes,
      );
      if (up.statusCode >= 400) {
        return 'Photo upload failed (HTTP ${up.statusCode}).';
      }
      final rpc = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_set_employee_photo',
        body: {
          'p_employee_id': employeeId,
          'p_storage_path': path,
          'p_reason': 'Uploaded via Employee Master',
        },
        headers: ctx.authHeaders(),
      );
      if (rpc.statusCode >= 400) return _extractErr(rpc.data);
      final prevPath = rpc.data is Map ? (rpc.data['previous_path'] as String?) : null;
      if (prevPath != null && prevPath.isNotEmpty && prevPath != path) {
        try {
          await http.delete(
            Uri.parse('${ctx.config.supabaseUrl}/storage/v1/object/employee-photos/$prevPath'),
            headers: ctx.authHeaders(),
          );
        } catch (_) {}
      }
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> removeEmployeePhoto(String employeeId) async {
    if (AppConfig.isDemo) return null;
    try {
      final ctx = _live.ctx;
      final rpc = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_set_employee_photo',
        body: {
          'p_employee_id': employeeId,
          'p_storage_path': null,
          'p_reason': 'Removed via Employee Master',
        },
        headers: ctx.authHeaders(),
      );
      if (rpc.statusCode >= 400) return _extractErr(rpc.data);
      final prevPath = rpc.data is Map ? (rpc.data['previous_path'] as String?) : null;
      if (prevPath != null && prevPath.isNotEmpty) {
        try {
          await http.delete(
            Uri.parse('${ctx.config.supabaseUrl}/storage/v1/object/employee-photos/$prevPath'),
            headers: ctx.authHeaders(),
          );
        } catch (_) {}
      }
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Create or edit a shift configuration (day/night, break minutes, BU scope).
  Future<String?> upsertShift({
    String? id,
    required String code,
    required String name,
    required String startTimeIst,
    required String endTimeIst,
    required int breakMinutes,
    required String shiftKind,
    String? businessUnitId,
    bool isActive = true,
  }) async {
    if (AppConfig.isDemo) return null;
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_upsert_shift',
        body: {
          'p_id': id,
          'p_code': code,
          'p_name': name,
          'p_start_time_ist': startTimeIst,
          'p_end_time_ist': endTimeIst,
          'p_break_minutes': breakMinutes,
          'p_shift_kind': shiftKind,
          'p_business_unit_id': businessUnitId,
          'p_is_active': isActive,
        },
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Toggle machine maintenance status with mandatory audit trail.
  Future<String?> setMachineMaintenance({
    required String machineId,
    required bool underMaintenance,
    String? reason,
  }) async {
    if (AppConfig.isDemo) return null;
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_set_machine_maintenance',
        body: {
          'p_machine_id': machineId,
          'p_under_maintenance': underMaintenance,
          'p_reason': reason,
        },
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Fetch real-time machine availability across authorized Business Units.
  Future<List<Map<String, dynamic>>> getMachineAvailability({
    String? businessUnitId,
  }) async {
    if (AppConfig.isDemo) return const [];
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_get_machine_availability',
        body: {'p_business_unit_id': businessUnitId},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400 || res.data is! List) return const [];
      return List<Map<String, dynamic>>.from(res.data as List);
    } catch (_) {
      return const [];
    }
  }

  /// Authorized Emergency Machine Release (Plant Head or Production Supervisor).
  Future<String?> emergencyReleaseMachine({
    required String machineId,
    required String action,
    required String reason,
    int? actualQty,
  }) async {
    if (AppConfig.isDemo) return null;
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_emergency_release_machine',
        body: {
          'p_machine_id': machineId,
          'p_action': action,
          'p_reason': reason,
          'p_actual_qty': actualQty,
        },
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Export a non-sensitive backup data slice for Plant Head download.
  Future<List<Map<String, dynamic>>> exportBackupSlice(String slice) async {
    if (AppConfig.isDemo) return const [];
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_export_backup_slice',
        body: {'p_slice': slice},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400 || res.data is! List) return const [];
      return List<Map<String, dynamic>>.from(res.data as List);
    } catch (_) {
      return const [];
    }
  }

  /// Commit a validated simplified 5-sheet Master Workbook atomically!
  Future<({String? error, Map<String, dynamic>? result})> commitSimpleWorkbook(
    Map<String, dynamic> payload,
  ) async {
    if (AppConfig.isDemo) {
      return (
        error: null,
        result: {
          'batch_code': 'DEMO-SMP-${DateTime.now().millisecondsSinceEpoch}',
          'inserted': 0,
          'updated': 0,
          'skipped': 0,
        },
      );
    }
    try {
      final ctx = _live.ctx;
      final body = {
        ...payload,
        'idempotency_key': payload['idempotency_key'] ?? _uuid.v4(),
      };
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_commit_simple_workbook',
        body: {'p_payload': body},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) {
        return (error: _extractErr(res.data), result: null);
      }
      await loadAll(force: true);
      return (error: null, result: Map<String, dynamic>.from(res.data as Map));
    } catch (e) {
      return (error: e.toString(), result: null);
    }
  }

  /// Commit an entire validated Master Workbook atomically inside ONE PostgreSQL transaction!
  Future<({String? error, Map<String, dynamic>? result})> commitImportBatch(
    Map<String, dynamic> payload,
  ) async {
    if (AppConfig.isDemo) {
      return (
        error: null,
        result: {
          'batch_code': 'DEMO-IMP-${DateTime.now().millisecondsSinceEpoch}',
          'inserted': 0,
          'updated': 0,
          'skipped': 0,
          'note': 'Switch to DEVELOPMENT (localhost:8081) for permanent PostgreSQL commits.',
        },
      );
    }
    try {
      final ctx = _live.ctx;
      final body = {
        ...payload,
        'idempotency_key': payload['idempotency_key'] ?? _uuid.v4(),
      };
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_commit_master_import_batch',
        body: {'p_payload': body},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) {
        return (error: _extractErr(res.data), result: null);
      }
      await loadAll(force: true);
      return (error: null, result: Map<String, dynamic>.from(res.data as Map));
    } catch (e) {
      return (error: e.toString(), result: null);
    }
  }

  Future<String?> reverseImportBatch(String batchId, String reason) async {
    if (AppConfig.isDemo) return null;
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_reverse_import_batch',
        body: {'p_batch_id': batchId, 'p_reason': reason},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Safe audited hard delete for unused master records (Plant Head only).
  Future<String?> deleteMaster(String masterKey, String id) async {
    if (AppConfig.isDemo) {
      return null;
    }
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.postJson(
        '/rest/v1/rpc/fn_delete_master_record',
        body: {'p_master': masterKey, 'p_id': id},
        headers: ctx.authHeaders(),
      );
      if (res.statusCode >= 400) return _extractErr(res.data);
      if (res.data is Map) {
        final map = res.data as Map;
        if (map['deleted'] != true) {
          return (map['message'] ?? 'Cannot delete this record because it is in use.').toString();
        }
        // Best-effort storage cleanup for deleted engineering documents.
        if (masterKey == 'engineering_document') {
          final bucket = map['storage_bucket']?.toString();
          final path = map['storage_path']?.toString();
          if (bucket != null && path != null && path.isNotEmpty) {
            final encoded = path
                .replaceFirst(RegExp(r'^/+'), '')
                .split('/')
                .map(Uri.encodeComponent)
                .join('/');
            try {
              await http.delete(
                Uri.parse('${ctx.config.supabaseUrl}/storage/v1/object/$bucket/$encoded'),
                headers: ctx.authHeaders(),
              );
            } catch (_) {}
          }
          _live.drawingRefByPartId.removeWhere((_, v) => v['doc_id'] == id);
        }
      }
      await loadAll(force: true);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// Record-level change history lookup.
  Future<List<Map<String, dynamic>>> fetchChangeHistory(
    String entityType,
    String entityId,
  ) async {
    if (AppConfig.isDemo) return const [];
    try {
      final ctx = _live.ctx;
      final res = await ctx.transport.getJson(
        '/rest/v1/master_change_log',
        query: {
          'entity_type': 'eq.$entityType',
          'entity_id': 'eq.$entityId',
          'order': 'created_at.desc',
          'limit': '50',
        },
        headers: ctx.authHeaders(),
      );
      if (res.statusCode < 400 && res.data is List) {
        return _listOfMaps(res.data);
      }
    } catch (_) {}
    return const [];
  }

  String _extractErr(dynamic data) {
    if (data is Map) {
      return (data['message'] ?? data['details'] ?? data['hint'] ?? data.toString()).toString();
    }
    return data.toString();
  }
}

final stage3MasterProvider =
    NotifierProvider<Stage3MasterNotifier, Stage3MasterState>(
  Stage3MasterNotifier.new,
);
