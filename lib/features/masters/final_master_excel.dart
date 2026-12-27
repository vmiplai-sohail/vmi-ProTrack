/// Consolidated 7-Sheet Master Data Setup Workbook (`VMI_ProTrack_Master_Data.xlsx`).
///
/// Exactly 7 visible sheets:
///   01. Employees
///   02. Machines
///   03. Parts
///   04. Operations_Rates
///   05. FPI
///   06. Management_Users (NO passwords/PINs/secrets!)
///   07. Rejection_Reasons
///
/// Features:
///   - Explicit `@` text formatting for leading zeros (001, 002, etc.)
///   - Frozen headers, AutoFilters, dropdown validations, mandatory markers
///   - Cross-sheet validation, duplicate detection, error report download
///   - Partial updates & idempotent re-upload (never creates duplicates)
library;

import 'dart:typed_data';

import 'master_data_service.dart';
import 'xlsx_engine.dart';

class SevenSheetIssue {
  const SevenSheetIssue({
    required this.sheet,
    required this.row,
    required this.column,
    required this.value,
    required this.problem,
    required this.fix,
  });

  final String sheet;
  final int row;
  final String column;
  final String value;
  final String problem;
  final String fix;
}

class SevenSheetValidationResult {
  const SevenSheetValidationResult({
    required this.newCount,
    required this.updatedCount,
    required this.unchangedCount,
    required this.duplicateCount,
    required this.issues,
    required this.payload,
  });

  final int newCount;
  final int updatedCount;
  final int unchangedCount;
  final int duplicateCount;
  final List<SevenSheetIssue> issues;
  final Map<String, dynamic> payload;

  int get invalidCount => issues.length;
  bool get canImport => issues.isEmpty && (newCount + updatedCount) > 0;
}

class FinalSevenSheetExcel {
  const FinalSevenSheetExcel._();

  static const String sEmployees = 'Employees';
  static const String sMachines = 'Machines';
  static const String sParts = 'Parts';
  static const String sOpsRates = 'Operations_Rates';
  static const String sFpi = 'FPI';
  static const String sMgmtUsers = 'Management_Users';
  static const String sRejReasons = 'Rejection_Reasons';

  static const List<String> _buList = [
    'Cutting Business Unit',
    'Fabrication Business Unit',
    'Bending Business Unit',
    'Powder Business Unit',
    'Machining Business Unit',
  ];
  static const List<String> _mgmtBuAccessList = [
    'All Plant Locations',
    'Cutting Business Unit',
    'Fabrication Business Unit',
    'Bending Business Unit',
    'Powder Business Unit',
    'Machining Business Unit',
  ];
  static const List<String> _statusList = ['Active', 'Inactive'];
  static const List<String> _empTypeList = ['Direct', 'Contract'];
  static const List<String> _inspTypeList = ['Numerical', 'Visual OK/NG'];
  static const List<String> _yesNoList = ['Yes', 'No'];
  static const List<String> _roleList = [
    'Plant Head',
    'Operational Head',
    'Production Supervisor',
    'Quality Supervisor',
    'In-Process Inspection',
  ];

  static List<ExcelSheetData> _sheetDefs({
    Map<String, List<List<String>>> rowsBySheet = const {},
    int blankRows = 50,
    int validationRows = 5000,
  }) =>
      [
        ExcelSheetData(
          name: sEmployees,
          columns: const [
            ExcelColumnSpec(header: 'Employee Code', key: 'employee_code', kind: ExcelColKind.mandatory, width: 16),
            ExcelColumnSpec(header: 'Employee Name', key: 'employee_name', kind: ExcelColKind.mandatory, width: 24),
            ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.optional, width: 28, dropdownValues: _buList),
            ExcelColumnSpec(header: 'Employment Type', key: 'employment_type', kind: ExcelColKind.mandatory, width: 18, dropdownValues: _empTypeList),
            ExcelColumnSpec(header: 'Contractor Name', key: 'contractor_name', width: 24),
            ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _statusList),
          ],
          rows: rowsBySheet[sEmployees] ?? const [],
          blankInputRows: blankRows,
          validationRows: validationRows,
        ),
        ExcelSheetData(
          name: sMachines,
          columns: const [
            ExcelColumnSpec(header: 'Machine Code', key: 'machine_code', kind: ExcelColKind.mandatory, width: 16),
            ExcelColumnSpec(header: 'Machine Name', key: 'machine_name', kind: ExcelColKind.mandatory, width: 26),
            ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.optional, width: 28, dropdownValues: _buList),
            ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _statusList),
          ],
          rows: rowsBySheet[sMachines] ?? const [],
          blankInputRows: blankRows,
          validationRows: validationRows,
        ),
        ExcelSheetData(
          name: sParts,
          columns: const [
            ExcelColumnSpec(header: 'Customer Name', key: 'customer_name', kind: ExcelColKind.mandatory, width: 24),
            ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20),
            ExcelColumnSpec(header: 'Part Name', key: 'part_name', kind: ExcelColKind.mandatory, width: 28),
            ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.optional, width: 28, dropdownValues: _buList),
            ExcelColumnSpec(header: 'Drawing Number', key: 'drawing_number', width: 18),
            ExcelColumnSpec(header: 'Drawing Revision', key: 'drawing_revision', width: 16),
            ExcelColumnSpec(header: 'Drawing File Name', key: 'drawing_filename', width: 24),
            ExcelColumnSpec(header: 'Material Grade', key: 'material_grade', width: 18),
            ExcelColumnSpec(header: 'Thickness', key: 'thickness_mm', width: 14, isNumeric: true),
            ExcelColumnSpec(header: 'Weight', key: 'part_weight_kg', width: 14, isNumeric: true),
            ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _statusList),
          ],
          rows: rowsBySheet[sParts] ?? const [],
          blankInputRows: blankRows,
          validationRows: validationRows,
        ),
        ExcelSheetData(
          name: sOpsRates,
          columns: const [
            ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20),
            ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.optional, width: 28, dropdownValues: _buList),
            ExcelColumnSpec(header: 'Operation Name', key: 'operation_name', kind: ExcelColKind.mandatory, width: 26),
            ExcelColumnSpec(header: 'Operation Sequence', key: 'sequence_no', width: 18, isNumeric: true),
            ExcelColumnSpec(header: 'Eligible Machine Codes', key: 'machine_code', width: 28),
            ExcelColumnSpec(header: 'Piece Rate', key: 'rate_per_piece', kind: ExcelColKind.mandatory, width: 14, isNumeric: true),
            ExcelColumnSpec(header: 'Effective From', key: 'effective_from', width: 16),
            ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _statusList),
          ],
          rows: rowsBySheet[sOpsRates] ?? const [],
          blankInputRows: blankRows,
          validationRows: validationRows,
        ),
        ExcelSheetData(
          name: sFpi,
          columns: const [
            ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20),
            ExcelColumnSpec(header: 'Drawing Revision', key: 'drawing_revision', width: 16),
            ExcelColumnSpec(header: 'Operation Name', key: 'operation_name', kind: ExcelColKind.mandatory, width: 24),
            ExcelColumnSpec(header: 'Parameter Sequence', key: 'sequence_no', width: 18, isNumeric: true),
            ExcelColumnSpec(header: 'Parameter Name', key: 'param_name', kind: ExcelColKind.mandatory, width: 26),
            ExcelColumnSpec(header: 'Inspection Type', key: 'inspection_type', kind: ExcelColKind.mandatory, width: 18, dropdownValues: _inspTypeList),
            ExcelColumnSpec(header: 'Nominal Value', key: 'nominal_value', width: 14, isNumeric: true),
            ExcelColumnSpec(header: 'Minimum Limit', key: 'min_limit', width: 14, isNumeric: true),
            ExcelColumnSpec(header: 'Maximum Limit', key: 'max_limit', width: 14, isNumeric: true),
            ExcelColumnSpec(header: 'Unit', key: 'unit', width: 12),
            ExcelColumnSpec(header: 'Mandatory', key: 'is_mandatory', width: 12, dropdownValues: _yesNoList),
            ExcelColumnSpec(header: 'Balloon Number', key: 'balloon_no', width: 14),
            ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _statusList),
          ],
          rows: rowsBySheet[sFpi] ?? const [],
          blankInputRows: blankRows,
          validationRows: validationRows,
        ),
        ExcelSheetData(
          name: sMgmtUsers,
          columns: const [
            ExcelColumnSpec(header: 'Full Name', key: 'full_name', kind: ExcelColKind.mandatory, width: 24),
            ExcelColumnSpec(header: 'Username', key: 'username', kind: ExcelColKind.mandatory, width: 18),
            ExcelColumnSpec(header: 'Role', key: 'role', kind: ExcelColKind.mandatory, width: 24, dropdownValues: _roleList),
            ExcelColumnSpec(header: 'Business Unit Access', key: 'business_unit', width: 28, dropdownValues: _mgmtBuAccessList),
            ExcelColumnSpec(header: 'Email', key: 'email', width: 28),
            ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _statusList),
          ],
          rows: rowsBySheet[sMgmtUsers] ?? const [],
          blankInputRows: blankRows,
          validationRows: validationRows,
        ),
        ExcelSheetData(
          name: sRejReasons,
          columns: const [
            ExcelColumnSpec(header: 'Reason Name', key: 'reason_text', kind: ExcelColKind.mandatory, width: 32),
            ExcelColumnSpec(header: 'Category', key: 'category', width: 18, dropdownValues: ['Dimensional', 'Surface', 'Material', 'Visual', 'Setup']),
            ExcelColumnSpec(header: 'Business Unit Access', key: 'business_unit', width: 28, dropdownValues: _mgmtBuAccessList),
            ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _statusList),
          ],
          rows: rowsBySheet[sRejReasons] ?? const [],
          blankInputRows: blankRows,
          validationRows: validationRows,
        ),
      ];

  /// Blank 7-sheet template (`VMI_ProTrack_Master_Data.xlsx`) — zero demo entries,
  /// DataValidation covering rows 2..5001 (5,000 rows).
  static Uint8List buildBlankTemplate({int blankRows = 200}) =>
      XlsxEngine.buildWorkbook(
        _sheetDefs(blankRows: blankRows, validationRows: 5000),
      );

  /// Sample 7-sheet workbook (`VMI_ProTrack_Master_Data_Sample.xlsx`)
  static Uint8List buildSampleWorkbook() => XlsxEngine.buildWorkbook(
        _sheetDefs(
          blankRows: 20,
          rowsBySheet: {
            sEmployees: [
              ['901', 'Sample Operator One', 'Machining Business Unit', 'Direct', '', 'Active'],
              ['902', 'Sample Operator Two', 'Machining Business Unit', 'Contract', 'Sahyadri Sample Workforce', 'Active'],
              ['903', 'Sample Unassigned Operator', '', 'Direct', '', 'Active'],
            ],
            sMachines: [
              ['CNC-S01', 'CNC Turning Center S01', 'Machining Business Unit', 'Active'],
              ['CNC-S02', 'CNC Turning Center S02', 'Machining Business Unit', 'Active'],
              ['VMC-S01', 'VMC Center S01', 'Machining Business Unit', 'Active'],
            ],
            sParts: [
              ['Sample OEM Pvt. Ltd.', 'VM-SMP-01', 'Sample Flange Housing', 'Machining Business Unit', 'DRG-SMP-01', 'R01', 'VM-SMP-01_R01.pdf', 'EN8', '12.5', '1.85', 'Active'],
            ],
            sOpsRates: [
              ['VM-SMP-01', 'Machining Business Unit', 'CNC Turning', '10', 'CNC-S01,CNC-S02', '4.50', '2026-12-26', 'Active'],
              ['VM-SMP-01', 'Machining Business Unit', 'VMC Drilling', '20', 'VMC-S01', '6.00', '2026-12-26', 'Active'],
            ],
            sFpi: [
              ['VM-SMP-01', 'R01', 'CNC Turning', '1', 'Bore Diameter', 'Numerical', '55.10', '55.00', '55.20', 'mm', 'Yes', '1', 'Active'],
              ['VM-SMP-01', 'R01', 'CNC Turning', '2', 'Surface Finish', 'Visual OK/NG', '', '', '', 'Visual', 'Yes', '2', 'Active'],
            ],
            sMgmtUsers: [
              ['Sample Inspector', 'sample_inspector', 'In-Process Inspection', 'All Plant Locations', '', 'Active'],
            ],
            sRejReasons: [
              ['Dimension Variation', 'Dimensional', 'Machining Business Unit', 'Active'],
              ['Tool Mark / Burr', 'Surface', 'Machining Business Unit', 'Active'],
            ],
          },
        ),
      );

  /// Export live database state into the exact same 7-sheet format!
  static Uint8List buildExportFromState(Stage3MasterState s) {
    final poById = {for (final po in s.partOperations) po['id']: po};
    final revById = {for (final r in s.inspectionTemplateRevisions) r['id']: r};
    final tmplById = {for (final t in s.inspectionTemplates) t['id']: t};

    return XlsxEngine.buildWorkbook(
      _sheetDefs(
        blankRows: 10,
        rowsBySheet: {
          sEmployees: s.employees
              .map((e) => [
                    (e['employee_code'] ?? '').toString(),
                    (e['full_name'] ?? '').toString(),
                    s.buNameById(e['default_bu_id'] as String?),
                    e['employment_type'] == 'contract' ? 'Contract' : 'Direct',
                    e['employment_type'] == 'contract'
                        ? s.contractorNameById(e['contractor_id'] as String?)
                        : '',
                    e['is_active'] == false ? 'Inactive' : 'Active',
                  ])
              .toList(),
          sMachines: s.machines
              .map((m) => [
                    (m['machine_number'] ?? '').toString(),
                    (m['machine_name'] ?? '').toString(),
                    s.buNameById(m['business_unit_id'] as String?),
                    m['is_active'] == false ? 'Inactive' : 'Active',
                  ])
              .toList(),
          sParts: s.parts
              .map((p) => [
                    s.customerNameById(p['customer_id'] as String?),
                    (p['part_number'] ?? '').toString(),
                    (p['part_name'] ?? '').toString(),
                    'Machining Business Unit',
                    (p['drawing_number'] ?? '').toString(),
                    (p['current_revision'] ?? 'R01').toString(),
                    '',
                    (p['material_grade'] ?? '').toString(),
                    (p['thickness_mm'] ?? '').toString(),
                    (p['part_weight_kg'] ?? '').toString(),
                    p['is_active'] == false ? 'Inactive' : 'Active',
                  ])
              .toList(),
          sOpsRates: s.partOperations.map((po) {
            final rate = s.latestRateForPartOp(po['id'].toString());
            return [
              s.partNumberById(po['part_id'] as String?),
              s.buNameById(po['business_unit_id'] as String?),
              s.operationNameById(po['operation_id'] as String?),
              (po['sequence_no'] ?? 10).toString(),
              '',
              (rate?['rate_per_piece'] ?? '').toString(),
              (rate?['effective_from'] ?? '').toString(),
              po['is_active'] == false ? 'Inactive' : 'Active',
            ];
          }).toList(),
          sFpi: s.inspectionParameters.map((par) {
            final rev = revById[par['template_revision_id']];
            final tmpl = tmplById[rev?['template_id']];
            final po = poById[tmpl?['part_operation_id']];
            return [
              s.partNumberById(po?['part_id'] as String?),
              (rev?['drawing_revision'] ?? 'R01').toString(),
              s.operationNameById(po?['operation_id'] as String?),
              (par['sequence_no'] ?? 1).toString(),
              (par['param_name'] ?? '').toString(),
              par['observation_type'] == 'numeric' ? 'Numerical' : 'Visual OK/NG',
              (par['nominal_value'] ?? '').toString(),
              (par['min_limit'] ?? '').toString(),
              (par['max_limit'] ?? '').toString(),
              (par['unit'] ?? 'mm').toString(),
              par['is_mandatory'] == false ? 'No' : 'Yes',
              (par['balloon_no'] ?? '').toString(),
              'Active',
            ];
          }).toList(),
          sMgmtUsers: const [], // Exported separately via User Management (zero credentials!)
          sRejReasons: s.rejectionReasons
              .map((r) => [
                    (r['reason_text'] ?? '').toString(),
                    'Dimensional',
                    r['business_unit_id'] == null
                        ? ''
                        : s.buNameById(r['business_unit_id'] as String?),
                    r['is_active'] == false ? 'Inactive' : 'Active',
                  ])
              .toList(),
        },
      ),
    );
  }

  /// Build downloadable validation error report `.xlsx`.
  static Uint8List buildErrorReport(List<SevenSheetIssue> issues) =>
      XlsxEngine.buildWorkbook([
        ExcelSheetData(
          name: 'Validation_Errors',
          columns: const [
            ExcelColumnSpec(header: 'Sheet', key: 'sheet', width: 22),
            ExcelColumnSpec(header: 'Row', key: 'row', width: 10),
            ExcelColumnSpec(header: 'Column', key: 'col', width: 22),
            ExcelColumnSpec(header: 'Value', key: 'val', width: 24),
            ExcelColumnSpec(header: 'Problem', key: 'prob', width: 36),
            ExcelColumnSpec(header: 'How to Fix', key: 'fix', width: 36),
          ],
          rows: issues
              .map((i) => [i.sheet, '${i.row}', i.column, i.value, i.problem, i.fix])
              .toList(),
          blankInputRows: 0,
        ),
      ]);

  /// Validate a parsed 7-sheet workbook against existing DB state & produce atomic RPC payload.
  static SevenSheetValidationResult validate({
    required ParsedWorkbook workbook,
    required Stage3MasterState existing,
    required String filename,
  }) {
    final issues = <SevenSheetIssue>[];
    final knownBus = {for (final b in _buList) b.toLowerCase()};
    final existingEmpCodes = {
      for (final e in existing.employees) (e['employee_code'] ?? '').toString(),
    };
    final existingMachCodes = {
      for (final m in existing.machines) (m['machine_number'] ?? '').toString().toLowerCase(),
    };
    final existingParts = {
      for (final p in existing.parts) (p['part_number'] ?? '').toString().trim(),
    };
    final validParts = {...existingParts};
    final validMachs = {...existingMachCodes};
    final validPartOps = <String>{
      for (final po in existing.partOperations)
        '${existing.partNumberById(po['part_id'] as String?)}|${existing.operationNameById(po['operation_id'] as String?).toLowerCase()}',
    };

    var newCnt = 0, updCnt = 0, unchCnt = 0, dupCnt = 0;

    List<({int rowNo, List<String> vals})> rowsOf(String sheetName) {
      var sh = workbook.sheetByName(sheetName);
      if (sh == null && sheetName == sOpsRates) {
        sh = workbook.sheetByName('Operations and Rates');
      } else if (sh == null && sheetName == sMgmtUsers) {
        sh = workbook.sheetByName('Management Users');
      } else if (sh == null && sheetName == sRejReasons) {
        sh = workbook.sheetByName('Rejection Reasons');
      }
      if (sh == null || sh.rows.length < 2) return const [];
      final out = <({int rowNo, List<String> vals})>[];
      for (var i = 1; i < sh.rows.length; i++) {
        if (sh.rows[i].any((c) => c.trim().isNotEmpty)) {
          out.add((rowNo: i + 1, vals: sh.rows[i]));
        }
      }
      return out;
    }

    String col(List<String> r, int idx) => idx < r.length ? r[idx].trim() : '';

    final outEmp = <Map<String, dynamic>>[];
    final seenEmp = <String>{};
    // Detect Employee List.xlsx format vs 7-sheet consolidated Employees format!
    final empSheet = workbook.sheetByName(sEmployees);
    final empHdrRow = (empSheet != null && empSheet.rows.isNotEmpty)
        ? empSheet.rows.first.map((h) => h.toLowerCase()).join('|')
        : '';
    final isEmpListFormat = empHdrRow.contains('employment type') &&
        empHdrRow.indexOf('employment type') < (empHdrRow.contains('business unit') ? empHdrRow.indexOf('business unit') : 999);

    for (final r in rowsOf(sEmployees)) {
      final code = col(r.vals, 0);
      final name = col(r.vals, 1);
      final String buRaw;
      final String empType;
      final String contractorName;
      final String designation;
      final String statusVal;
      if (isEmpListFormat) {
        // Employee List.xlsx: Code | Full Name | Employment Type | Contractor Code | Business Unit | Designation | Status
        empType = col(r.vals, 2).isEmpty ? 'Contract' : col(r.vals, 2);
        contractorName = col(r.vals, 3);
        buRaw = col(r.vals, 4);
        designation = col(r.vals, 5).isEmpty ? 'Operator' : col(r.vals, 5);
        statusVal = col(r.vals, 6).isEmpty ? 'Active' : col(r.vals, 6);
      } else {
        // Consolidated 7-sheet: Code | Name | Business Unit | Employment Type | Contractor | Status
        buRaw = col(r.vals, 2);
        empType = col(r.vals, 3).isEmpty ? 'Direct' : col(r.vals, 3);
        contractorName = col(r.vals, 4);
        designation = 'Operator';
        statusVal = col(r.vals, 5).isEmpty ? 'Active' : col(r.vals, 5);
      }
      if (code.isEmpty || name.isEmpty) {
        issues.add(SevenSheetIssue(
          sheet: sEmployees,
          row: r.rowNo,
          column: code.isEmpty ? 'Employee Code' : 'Employee Name',
          value: code,
          problem: 'Missing mandatory field.',
          fix: 'Enter Employee Code and Employee Name (Contractor and Business Unit are optional).',
        ));
        continue;
      }
      // Contractor is OPTIONAL even for Contract employees (blank -> NULL)!
      // Business Unit is OPTIONAL and supports comma-separated multi-BU!
      if (buRaw.isNotEmpty) {
        final buParts = buRaw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        var badBu = '';
        for (final bp in buParts) {
          if (!knownBus.contains(bp.toLowerCase())) {
            badBu = bp;
            break;
          }
        }
        if (badBu.isNotEmpty) {
          issues.add(SevenSheetIssue(
            sheet: sEmployees,
            row: r.rowNo,
            column: 'Business Unit',
            value: badBu,
            problem: 'Unknown Business Unit name.',
            fix: 'Leave blank or use comma-separated names from the 5 approved Business Units.',
          ));
          continue;
        }
      }
      if (!seenEmp.add(code)) {
        dupCnt++;
        issues.add(SevenSheetIssue(
          sheet: sEmployees,
          row: r.rowNo,
          column: 'Employee Code',
          value: code,
          problem: 'Duplicate Employee Code in Excel.',
          fix: 'Remove duplicate row.',
        ));
        continue;
      }
      if (existingEmpCodes.contains(code)) {
        updCnt++;
      } else {
        newCnt++;
      }
      outEmp.add({
        'employee_code': code,
        'employee_name': name,
        'business_unit': buRaw,
        'category': empType,
        'contractor_name': contractorName,
        'contractor_code': contractorName,
        'designation': designation,
        'status': statusVal,
      });
    }

    final outMach = <Map<String, dynamic>>[];
    final seenMach = <String>{};
    for (final r in rowsOf(sMachines)) {
      final code = col(r.vals, 0);
      final name = col(r.vals, 1);
      final bu = col(r.vals, 2);
      if (code.isEmpty || name.isEmpty || !knownBus.contains(bu.toLowerCase())) {
        issues.add(SevenSheetIssue(
          sheet: sMachines,
          row: r.rowNo,
          column: 'Machine Code / Name / BU',
          value: code,
          problem: 'Missing or invalid machine field.',
          fix: 'Provide valid Machine Code, Name, and Business Unit.',
        ));
        continue;
      }
      if (!seenMach.add(code.toLowerCase())) {
        dupCnt++;
        continue;
      }
      validMachs.add(code.toLowerCase());
      if (existingMachCodes.contains(code.toLowerCase())) {
        updCnt++;
      } else {
        newCnt++;
      }
      outMach.add({
        'machine_code': code,
        'machine_name': name,
        'business_unit': bu,
        'status': col(r.vals, 3).isEmpty ? 'Active' : col(r.vals, 3),
      });
    }

    final outParts = <Map<String, dynamic>>[];
    final seenParts = <String>{};
    for (final r in rowsOf(sParts)) {
      final cust = col(r.vals, 0);
      final pn = col(r.vals, 1);
      final pname = col(r.vals, 2);
      if (cust.isEmpty || pn.isEmpty || pname.isEmpty) {
        issues.add(SevenSheetIssue(
          sheet: sParts,
          row: r.rowNo,
          column: 'Customer / Part Number / Part Name',
          value: pn,
          problem: 'Mandatory field blank.',
          fix: 'Enter Customer Name, Part Number, and Part Name.',
        ));
        continue;
      }
      if (!seenParts.add(pn)) {
        dupCnt++;
        continue;
      }
      validParts.add(pn);
      if (existingParts.contains(pn)) {
        updCnt++;
      } else {
        newCnt++;
      }
      outParts.add({
        'customer_name': cust,
        'part_number': pn,
        'part_name': pname,
        'drawing_number': col(r.vals, 4),
        'drawing_revision': col(r.vals, 5).isEmpty ? 'R01' : col(r.vals, 5),
        'drawing_filename': col(r.vals, 6),
        'material_grade': col(r.vals, 7),
        'thickness_mm': col(r.vals, 8),
        'part_weight_kg': col(r.vals, 9),
        'status': col(r.vals, 10).isEmpty ? 'Active' : col(r.vals, 10),
      });
    }

    final outOps = <Map<String, dynamic>>[];
    for (final r in rowsOf(sOpsRates)) {
      final pn = col(r.vals, 0);
      final bu = col(r.vals, 1);
      final opName = col(r.vals, 2);
      final mach = col(r.vals, 4);
      final rate = double.tryParse(col(r.vals, 5).replaceAll(',', ''));
      if (!validParts.contains(pn)) {
        issues.add(SevenSheetIssue(
          sheet: sOpsRates,
          row: r.rowNo,
          column: 'Part Number',
          value: pn,
          problem: 'Part not found in Parts sheet or DB.',
          fix: 'Add the part in the Parts sheet first.',
        ));
        continue;
      }
      if (!knownBus.contains(bu.toLowerCase()) || opName.isEmpty || rate == null || rate <= 0) {
        issues.add(SevenSheetIssue(
          sheet: sOpsRates,
          row: r.rowNo,
          column: 'Operation / Rate',
          value: col(r.vals, 5),
          problem: 'Invalid BU, operation name, or piece rate (must be > 0).',
          fix: 'Provide valid BU, operation name, and positive INR rate.',
        ));
        continue;
      }
      // Validate comma-separated Eligible Machine Codes individually!
      if (mach.isNotEmpty) {
        final machCodes = mach.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        final badCodes = machCodes.where((mc) => !validMachs.contains(mc.toLowerCase())).toList();
        if (badCodes.isNotEmpty) {
          issues.add(SevenSheetIssue(
            sheet: sOpsRates,
            row: r.rowNo,
            column: 'Eligible Machine Codes',
            value: badCodes.join(', '),
            problem: 'Machine code(s) not found in Machines sheet or DB.',
            fix: 'Add missing machine(s) in Machines sheet or separate valid codes with commas (e.g. CNC-01,CNC-02).',
          ));
          continue;
        }
      }
      if (validPartOps.add('$pn|${opName.toLowerCase()}')) {
        newCnt++;
      } else {
        unchCnt++;
      }
      outOps.add({
        'part_number': pn,
        'business_unit': bu,
        'operation_name': opName,
        'sequence_no': col(r.vals, 3).isEmpty ? '10' : col(r.vals, 3),
        'machine_name': mach,
        'rate_per_piece': rate.toStringAsFixed(4),
        'effective_from': col(r.vals, 6),
        'status': col(r.vals, 7).isEmpty ? 'Active' : col(r.vals, 7),
      });
    }

    final outFpi = <Map<String, dynamic>>[];
    for (final r in rowsOf(sFpi)) {
      final pn = col(r.vals, 0);
      final opName = col(r.vals, 2);
      final dim = col(r.vals, 4);
      final minVal = double.tryParse(col(r.vals, 7));
      final maxVal = double.tryParse(col(r.vals, 8));
      if (!validPartOps.contains('$pn|${opName.toLowerCase()}')) {
        issues.add(SevenSheetIssue(
          sheet: sFpi,
          row: r.rowNo,
          column: 'Part / Operation',
          value: '$pn / $opName',
          problem: 'Part-Operation not mapped.',
          fix: 'Add matching row in Operations_Rates sheet.',
        ));
        continue;
      }
      if (dim.isEmpty || (minVal != null && maxVal != null && minVal > maxVal)) {
        issues.add(SevenSheetIssue(
          sheet: sFpi,
          row: r.rowNo,
          column: 'Parameter / Limits',
          value: dim,
          problem: 'Missing dimension name or Minimum > Maximum.',
          fix: 'Check parameter name and tolerance limits.',
        ));
        continue;
      }
      newCnt++;
      outFpi.add({
        'part_number': pn,
        'drawing_revision': col(r.vals, 1).isEmpty ? 'R01' : col(r.vals, 1),
        'operation_name': opName,
        'sr_no': col(r.vals, 3).isEmpty ? '$newCnt' : col(r.vals, 3),
        'dimension_name': dim,
        'inspection_type': col(r.vals, 5).isEmpty ? 'Numerical' : col(r.vals, 5),
        'nominal_value': col(r.vals, 6),
        'min_limit': col(r.vals, 7),
        'max_limit': col(r.vals, 8),
        'unit': col(r.vals, 9),
        'is_mandatory': col(r.vals, 10).toLowerCase() != 'no',
        'balloon_no': col(r.vals, 11),
      });
    }

    final outRej = <Map<String, dynamic>>[];
    for (final r in rowsOf(sRejReasons)) {
      final reasonText = col(r.vals, 0);
      final buRaw = col(r.vals, 2);
      if (reasonText.isEmpty) continue;
      if (buRaw.isNotEmpty && !knownBus.contains(buRaw.toLowerCase())) {
        issues.add(SevenSheetIssue(
          sheet: sRejReasons,
          row: r.rowNo,
          column: 'Business Unit',
          value: buRaw,
          problem: 'Unknown Business Unit.',
          fix: 'Leave blank for company-wide or pick one of the 5 approved Business Units.',
        ));
        continue;
      }
      newCnt++;
      outRej.add({
        'reason_text': reasonText,
        'category': col(r.vals, 1),
        'business_unit': buRaw,
        'status': col(r.vals, 3).isEmpty ? 'Active' : col(r.vals, 3),
      });
    }

    final totalRows = outEmp.length + outMach.length + outParts.length + outOps.length + outFpi.length + outRej.length;
    return SevenSheetValidationResult(
      newCount: newCnt,
      updatedCount: updCnt,
      unchangedCount: unchCnt,
      duplicateCount: dupCnt,
      issues: issues,
      payload: {
        'filename': filename,
        'workbook_version': '3.1-7sheet',
        'worksheets_processed': [
          sEmployees, sMachines, sParts, sOpsRates, sFpi, sMgmtUsers, sRejReasons,
        ],
        'total_rows': totalRows,
        'employees': outEmp,
        'machines': outMach,
        'parts': outParts,
        'operations_rates': outOps,
        'fpi_rows': outFpi,
        'rejection_reasons': outRej,
      },
    );
  }
}
