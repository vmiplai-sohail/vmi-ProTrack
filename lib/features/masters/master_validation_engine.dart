/// Complete worksheet-by-worksheet validation & automatic relationship resolver
/// for the VMIPL ProTrack 27-sheet Central Master Workbook.
library;

import 'master_data_service.dart';
import 'workbook_spec.dart';
import 'xlsx_engine.dart';

class ImportIssue {
  const ImportIssue({
    required this.sheet,
    required this.row,
    required this.column,
    required this.value,
    required this.error,
    required this.fix,
    this.isBlocking = true,
  });

  final String sheet;
  final int row;
  final String column;
  final String value;
  final String error;
  final String fix;
  final bool isBlocking;
}

class SheetSummary {
  const SheetSummary({
    required this.sheetName,
    required this.totalRows,
    required this.inserts,
    required this.updates,
    required this.unchanged,
    required this.errors,
    required this.warnings,
  });

  final String sheetName;
  final int totalRows;
  final int inserts;
  final int updates;
  final int unchanged;
  final int errors;
  final int warnings;
}

class WorkbookValidationResult {
  const WorkbookValidationResult({
    required this.isSystemWorkbook,
    required this.detectedVersion,
    required this.parseTimeMs,
    required this.summaries,
    required this.issues,
    required this.commitPayload,
    required this.worksheetsProcessed,
    required this.totalRows,
  });

  final bool isSystemWorkbook;
  final String? detectedVersion;
  final int parseTimeMs;
  final List<SheetSummary> summaries;
  final List<ImportIssue> issues;
  final Map<String, dynamic> commitPayload;
  final List<String> worksheetsProcessed;
  final int totalRows;

  int get blockingErrorCount => issues.where((i) => i.isBlocking).length;
  int get warningCount => issues.where((i) => !i.isBlocking).length;
  bool get canCommit => blockingErrorCount == 0 && totalRows > 0;
  int get totalInserts => summaries.fold(0, (s, e) => s + e.inserts);
  int get totalUpdates => summaries.fold(0, (s, e) => s + e.updates);
  int get totalUnchanged => summaries.fold(0, (s, e) => s + e.unchanged);
}

class MasterValidationEngine {
  const MasterValidationEngine._();

  static String _cleanHeader(String h) =>
      h.replaceAll('*', '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String _normDateIso(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    // DD/MM/YYYY -> YYYY-MM-DD
    final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(s);
    if (m != null) {
      final d = m.group(1)!.padLeft(2, '0');
      final mo = m.group(2)!.padLeft(2, '0');
      final y = m.group(3)!;
      return '$y-$mo-$d';
    }
    // Already YYYY-MM-DD
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return s;
    return 'INVALID';
  }

  static bool _isValidDate(String raw) {
    if (raw.trim().isEmpty) return true;
    final iso = _normDateIso(raw);
    if (iso == 'INVALID') return false;
    final dt = DateTime.tryParse(iso);
    if (dt == null) return false;
    final parts = iso.split('-');
    return dt.year == int.parse(parts[0]) &&
        dt.month == int.parse(parts[1]) &&
        dt.day == int.parse(parts[2]);
  }

  /// Extract non-empty data rows keyed by [ExcelColumnSpec.key] from a parsed sheet.
  static List<({int rowNo, Map<String, String> values})> extractSheetRows(
    ParsedSheet sheet,
    MasterSheetSpec spec,
    List<ImportIssue> issues,
  ) {
    // Locate header row (Row 1 or Row 3 if banner present)
    var headerRowIdx = -1;
    final expectedHeaders = {
      for (final c in spec.columns) _cleanHeader(c.header): c.key,
    };
    for (var i = 0; i < sheet.rows.length && i < 6; i++) {
      final row = sheet.rows[i];
      var hits = 0;
      for (final cell in row) {
        if (expectedHeaders.containsKey(_cleanHeader(cell))) hits++;
      }
      if (hits >= 2 || (spec.columns.length <= 3 && hits >= 1)) {
        headerRowIdx = i;
        break;
      }
    }
    if (headerRowIdx < 0) return const [];

    // Reject formula-only cells (never execute untrusted formulas!)
    for (final fc in sheet.formulaCells) {
      if (fc.row > headerRowIdx + 1) {
        issues.add(ImportIssue(
          sheet: spec.name,
          row: fc.row,
          column: 'Col ${fc.col}',
          value: '=${fc.formula}',
          error: 'Formula detected — formulas are never executed during import.',
          fix: 'Paste explicit values only (Copy → Paste Values) and re-upload.',
        ));
      }
    }

    final headerMap = <int, String>{};
    final hdrRow = sheet.rows[headerRowIdx];
    for (var c = 0; c < hdrRow.length; c++) {
      final key = expectedHeaders[_cleanHeader(hdrRow[c])];
      if (key != null) headerMap[c] = key;
    }

    final result = <({int rowNo, Map<String, String> values})>[];
    for (var i = headerRowIdx + 1; i < sheet.rows.length; i++) {
      final r = sheet.rows[i];
      final map = <String, String>{};
      var hasAny = false;
      for (final e in headerMap.entries) {
        final v = e.key < r.length ? r[e.key].trim() : '';
        map[e.value] = v;
        if (v.isNotEmpty) hasAny = true;
      }
      if (hasAny) {
        result.add((rowNo: i + 1, values: map));
      }
    }
    return result;
  }

  static WorkbookValidationResult validate({
    required ParsedWorkbook workbook,
    required Stage3MasterState existing,
    required String filename,
    String importMode = 'insert_and_update',
    Set<String>? selectedSheets,
  }) {
    final issues = <ImportIssue>[];
    final summaries = <SheetSummary>[];
    final payload = <String, dynamic>{
      'filename': filename,
      'workbook_version': workbook.detectedVersion ?? kMasterWorkbookVersion,
      'import_mode': importMode,
    };
    final processedSheets = <String>[];
    var totalRows = 0;

    final recognizedCount = workbook.sheets
        .where((s) => MasterWorkbookSpec.specByName(s.name) != null)
        .length;
    final isSystem = recognizedCount >= 1 &&
        (workbook.sheetByName('00_Instructions') != null || recognizedCount >= 3);

    // Existing lookup sets
    final knownBUs = {
      for (final b in existing.businessUnits) (b['name'] ?? '').toString().toLowerCase(),
      for (final b in existing.businessUnits)
        if ((b['code'] ?? '').toString().isNotEmpty)
          (b['code'] ?? '').toString().toLowerCase(),
    };
    final buNamesExisting = {
      for (final b in existing.businessUnits) (b['name'] ?? '').toString().toLowerCase(),
    };
    final existingContractors = {
      for (final c in existing.contractors) (c['code'] ?? '').toString().trim(),
    };
    final existingEmployees = {
      for (final e in existing.employees) (e['employee_code'] ?? '').toString().trim(),
    };
    final existingCustomers = {
      for (final c in existing.customers) (c['code'] ?? '').toString().trim(),
    };
    final existingCustomerNames = {
      for (final c in existing.customers) (c['name'] ?? '').toString().toLowerCase().trim(),
    };
    final existingParts = {
      for (final p in existing.parts) (p['part_number'] ?? '').toString().trim(),
    };
    final existingOps = {
      for (final o in existing.operations) (o['operation_code'] ?? '').toString().trim(),
    };
    final existingMachines = {
      for (final m in existing.machines) (m['machine_number'] ?? '').toString().trim(),
    };
    final existingInstruments = {
      for (final i in existing.measuringInstruments) (i['code'] ?? '').toString().trim(),
    };
    final existingGroups = {
      for (final g in existing.productionGroups) (g['group_code'] ?? '').toString().trim(),
    };

    // Working sets combining existing + newly added inside THIS SAME workbook!
    final validContractors = {...existingContractors};
    final validEmployees = {...existingEmployees};
    final validCustomers = {...existingCustomers};
    final validParts = {...existingParts};
    final validOps = {...existingOps};
    final validMachines = {...existingMachines};
    final validGroups = {...existingGroups};
    final validInstruments = {...existingInstruments};
    final validPartOps = <String>{
      for (final po in existing.partOperations)
        '${existing.partNumberById(po['part_id'] as String?)}|${existing.operationCodeById(po['operation_id'] as String?)}',
    };

    List<({int rowNo, Map<String, String> values})> read(String name) {
      if (selectedSheets != null && !selectedSheets.contains(name)) return const [];
      final sh = workbook.sheetByName(name);
      final spec = MasterWorkbookSpec.specByName(name);
      if (sh == null || spec == null) return const [];
      final rows = extractSheetRows(sh, spec, issues);
      if (rows.isNotEmpty) processedSheets.add(name);
      return rows;
    }

    void addSum(String name, int tot, int ins, int upd, int unch, int errBefore, int warnBefore) {
      if (tot == 0) return;
      totalRows += tot;
      final errs = issues.skip(errBefore).where((i) => i.isBlocking).length;
      final warns = issues.skip(warnBefore).where((i) => !i.isBlocking).length;
      summaries.add(SheetSummary(
        sheetName: name,
        totalRows: tot,
        inserts: ins,
        updates: upd,
        unchanged: unch,
        errors: errs,
        warnings: warns,
      ));
    }

    // 1. Business Units (NEVER auto-activate inactive!)
    {
      final rows = read('01_Business_Units');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      var upd = 0, unch = 0;
      for (final r in rows) {
        final name = r.values['name'] ?? '';
        if (name.isEmpty || !buNamesExisting.contains(name.toLowerCase())) {
          issues.add(ImportIssue(
            sheet: '01_Business_Units',
            row: r.rowNo,
            column: 'BU Name',
            value: name,
            error: 'Unknown Business Unit name. Exact 5 approved names required.',
            fix: 'Use one of: ${kApprovedBusinessUnits.join(', ')}',
          ));
          continue;
        }
        final existingBu = existing.businessUnits.firstWhere(
          (b) => (b['name'] ?? '').toString().toLowerCase() == name.toLowerCase(),
        );
        final sheetStatus = (r.values['status'] ?? '').toLowerCase();
        if (existingBu['is_active'] == false && sheetStatus == 'active') {
          issues.add(ImportIssue(
            sheet: '01_Business_Units',
            row: r.rowNo,
            column: 'Status',
            value: r.values['status'] ?? '',
            error: 'Inactive BU will NOT be auto-activated via Excel import.',
            fix: 'Activate inside Business Unit Settings after readiness review.',
            isBlocking: false,
          ));
        }
        final code = r.values['code'] ?? '';
        final remarks = r.values['remarks'] ?? '';
        if (code == (existingBu['code'] ?? '').toString() &&
            remarks == (existingBu['remarks'] ?? '').toString()) {
          unch++;
        } else {
          upd++;
        }
        out.add({'name': name, 'code': code, 'remarks': remarks});
      }
      payload['business_units'] = out;
      addSum('01_Business_Units', rows.length, 0, upd, unch, e0, e0);
    }

    // 2. Contractors
    {
      final rows = read('04_Contractors');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      final seen = <String>{};
      var ins = 0, upd = 0, unch = 0;
      for (final r in rows) {
        final code = r.values['code'] ?? '';
        final name = r.values['name'] ?? '';
        if (code.isEmpty || name.isEmpty) {
          issues.add(ImportIssue(
            sheet: '04_Contractors',
            row: r.rowNo,
            column: code.isEmpty ? 'Contractor Code' : 'Contractor Name',
            value: '',
            error: 'Mandatory field is blank.',
            fix: 'Supply a unique Contractor Code and Name.',
          ));
          continue;
        }
        if (!seen.add(code)) {
          issues.add(ImportIssue(
            sheet: '04_Contractors',
            row: r.rowNo,
            column: 'Contractor Code',
            value: code,
            error: 'Duplicate Contractor Code inside workbook.',
            fix: 'Keep only one row per Contractor Code.',
          ));
          continue;
        }
        validContractors.add(code);
        if (existingContractors.contains(code)) {
          final ex = existing.contractors.firstWhere((c) => c['code'] == code);
          if ((ex['name'] ?? '') == name &&
              (ex['contact_person'] ?? '') == (r.values['contact_person'] ?? '') &&
              (ex['phone'] ?? '') == (r.values['phone'] ?? '')) {
            unch++;
          } else {
            upd++;
          }
        } else {
          ins++;
        }
        out.add(r.values);
      }
      payload['contractors'] = out;
      addSum('04_Contractors', rows.length, ins, upd, unch, e0, e0);
    }

    // 3. Employees
    {
      final rows = read('02_Employees');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      final seen = <String>{};
      var ins = 0, upd = 0, unch = 0;
      for (final r in rows) {
        final code = r.values['employee_code'] ?? '';
        final name = r.values['full_name'] ?? '';
        final type = (r.values['employment_type'] ?? 'Direct').toLowerCase();
        final ctr = r.values['contractor_code'] ?? '';
        final bu = r.values['default_bu'] ?? '';
        final jDate = r.values['joining_date'] ?? '';

        if (code.isEmpty || name.isEmpty) {
          issues.add(ImportIssue(
            sheet: '02_Employees',
            row: r.rowNo,
            column: code.isEmpty ? 'Employee Code' : 'Employee Name',
            value: '',
            error: 'Mandatory employee identifier or name is missing.',
            fix: 'Enter both Employee Code (text) and Employee Name.',
          ));
          continue;
        }
        if (!seen.add(code)) {
          issues.add(ImportIssue(
            sheet: '02_Employees',
            row: r.rowNo,
            column: 'Employee Code',
            value: code,
            error: 'Duplicate Employee Code in workbook.',
            fix: 'Remove or rename duplicate row.',
          ));
          continue;
        }
        if (!knownBUs.contains(bu.toLowerCase())) {
          issues.add(ImportIssue(
            sheet: '02_Employees',
            row: r.rowNo,
            column: 'Default BU',
            value: bu,
            error: 'Unknown Default Business Unit.',
            fix: 'Select one of the 5 approved Business Units.',
          ));
          continue;
        }
        if (type == 'contract' && (ctr.isEmpty || !validContractors.contains(ctr))) {
          issues.add(ImportIssue(
            sheet: '02_Employees',
            row: r.rowNo,
            column: 'Contractor Code',
            value: ctr,
            error: 'Contract employee requires a valid Contractor Code.',
            fix: 'Add the contractor in 04_Contractors or correct the code.',
          ));
          continue;
        }
        if (!_isValidDate(jDate)) {
          issues.add(ImportIssue(
            sheet: '02_Employees',
            row: r.rowNo,
            column: 'Joining Date',
            value: jDate,
            error: 'Invalid date format.',
            fix: 'Use DD/MM/YYYY format.',
          ));
          continue;
        }
        validEmployees.add(code);
        if (existingEmployees.contains(code)) {
          final ex = existing.employees.firstWhere((e) => e['employee_code'] == code);
          if ((ex['full_name'] ?? '') == name &&
              (ex['designation'] ?? '') == (r.values['designation'] ?? '')) {
            unch++;
          } else {
            upd++;
          }
        } else {
          ins++;
        }
        out.add({
          ...r.values,
          'joining_date': _normDateIso(jDate),
          'employment_type': type == 'contract' ? 'contract' : 'direct',
        });
      }
      payload['employees'] = out;
      addSum('02_Employees', rows.length, ins, upd, unch, e0, e0);
    }

    // 4. Employee BU Mapping
    {
      final rows = read('03_Employee_BU_Mapping');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      var ins = 0;
      for (final r in rows) {
        final emp = r.values['employee_code'] ?? '';
        final bu = r.values['business_unit'] ?? '';
        if (!validEmployees.contains(emp)) {
          issues.add(ImportIssue(
            sheet: '03_Employee_BU_Mapping',
            row: r.rowNo,
            column: 'Employee Code',
            value: emp,
            error: 'Employee Code does not exist in DB or 02_Employees.',
            fix: 'Add employee in 02_Employees first.',
          ));
          continue;
        }
        if (!knownBUs.contains(bu.toLowerCase())) {
          issues.add(ImportIssue(
            sheet: '03_Employee_BU_Mapping',
            row: r.rowNo,
            column: 'Business Unit',
            value: bu,
            error: 'Unknown Business Unit.',
            fix: 'Select exact approved Business Unit name.',
          ));
          continue;
        }
        ins++;
        out.add({
          ...r.values,
          'effective_from': _normDateIso(r.values['effective_from'] ?? ''),
          'effective_until': _normDateIso(r.values['effective_until'] ?? ''),
        });
      }
      payload['employee_bu_mappings'] = out;
      addSum('03_Employee_BU_Mapping', rows.length, ins, 0, 0, e0, e0);
    }

    // 5. Customers
    {
      final rows = read('05_Customers');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      final seen = <String>{};
      var ins = 0, upd = 0, unch = 0;
      for (final r in rows) {
        final code = r.values['code'] ?? '';
        final name = r.values['name'] ?? '';
        if (code.isEmpty || name.isEmpty) {
          issues.add(ImportIssue(
            sheet: '05_Customers',
            row: r.rowNo,
            column: code.isEmpty ? 'Customer Code' : 'Customer Name',
            value: '',
            error: 'Mandatory customer field is blank.',
            fix: 'Provide unique Customer Code and Customer Name.',
          ));
          continue;
        }
        if (!seen.add(code)) {
          issues.add(ImportIssue(
            sheet: '05_Customers',
            row: r.rowNo,
            column: 'Customer Code',
            value: code,
            error: 'Duplicate Customer Code in workbook.',
            fix: 'Keep only one row per Customer Code.',
          ));
          continue;
        }
        if (!existingCustomers.contains(code) &&
            existingCustomerNames.contains(name.toLowerCase().trim())) {
          issues.add(ImportIssue(
            sheet: '05_Customers',
            row: r.rowNo,
            column: 'Customer Name',
            value: name,
            error: 'Possible duplicate Customer Name already exists in DB.',
            fix: 'Verify whether this should update the existing customer code.',
            isBlocking: false,
          ));
        }
        validCustomers.add(code);
        if (existingCustomers.contains(code)) {
          final ex = existing.customers.firstWhere((c) => c['code'] == code);
          if ((ex['name'] ?? '') == name) {
            unch++;
          } else {
            upd++;
          }
        } else {
          ins++;
        }
        out.add(r.values);
      }
      payload['customers'] = out;
      addSum('05_Customers', rows.length, ins, upd, unch, e0, e0);
    }

    // 6. Parts
    {
      final rows = read('06_Parts');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      final seen = <String>{};
      var ins = 0, upd = 0, unch = 0;
      for (final r in rows) {
        final cust = r.values['customer_code'] ?? '';
        final pn = r.values['part_number'] ?? '';
        final pname = r.values['part_name'] ?? '';
        if (cust.isEmpty || !validCustomers.contains(cust)) {
          issues.add(ImportIssue(
            sheet: '06_Parts',
            row: r.rowNo,
            column: 'Customer Code',
            value: cust,
            error: 'Unknown Customer Code.',
            fix: 'Add customer in 05_Customers or correct the code.',
          ));
          continue;
        }
        if (pn.isEmpty || pname.isEmpty) {
          issues.add(ImportIssue(
            sheet: '06_Parts',
            row: r.rowNo,
            column: pn.isEmpty ? 'Part Number' : 'Part Name',
            value: '',
            error: 'Mandatory part field is blank.',
            fix: 'Provide Part Number and Part Name.',
          ));
          continue;
        }
        if (!seen.add(pn)) {
          issues.add(ImportIssue(
            sheet: '06_Parts',
            row: r.rowNo,
            column: 'Part Number',
            value: pn,
            error: 'Duplicate Part Number inside workbook.',
            fix: 'Keep only one row per Part Number.',
          ));
          continue;
        }
        validParts.add(pn);
        if (existingParts.contains(pn)) {
          final ex = existing.parts.firstWhere((p) => p['part_number'] == pn);
          if ((ex['part_name'] ?? '') == pname &&
              (ex['current_revision'] ?? 'R01') ==
                  (r.values['drawing_revision'] ?? 'R01')) {
            unch++;
          } else {
            upd++;
          }
        } else {
          ins++;
        }
        out.add(r.values);
      }
      payload['parts'] = out;
      addSum('06_Parts', rows.length, ins, upd, unch, e0, e0);
    }

    // 7. Operations
    {
      final rows = read('07_Operations');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      var ins = 0, upd = 0, unch = 0;
      for (final r in rows) {
        final bu = r.values['business_unit'] ?? '';
        final code = r.values['operation_code'] ?? '';
        final name = r.values['operation_name'] ?? '';
        if (!knownBUs.contains(bu.toLowerCase())) {
          issues.add(ImportIssue(
            sheet: '07_Operations',
            row: r.rowNo,
            column: 'BU',
            value: bu,
            error: 'Unknown Business Unit.',
            fix: 'Select one of the 5 approved BUs.',
          ));
          continue;
        }
        if (code.isEmpty || name.isEmpty) {
          issues.add(ImportIssue(
            sheet: '07_Operations',
            row: r.rowNo,
            column: code.isEmpty ? 'Operation Code' : 'Operation Name',
            value: '',
            error: 'Mandatory operation field is blank.',
            fix: 'Enter Operation Code and Operation Name.',
          ));
          continue;
        }
        validOps.add(code);
        if (existingOps.contains(code)) {
          final ex = existing.operations.firstWhere((o) => o['operation_code'] == code);
          if ((ex['operation_name'] ?? '') == name) {
            unch++;
          } else {
            upd++;
          }
        } else {
          ins++;
        }
        out.add(r.values);
      }
      payload['operations'] = out;
      addSum('07_Operations', rows.length, ins, upd, unch, e0, e0);
    }

    // 8. Machines
    {
      final rows = read('08_Machines');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      var ins = 0, upd = 0, unch = 0;
      for (final r in rows) {
        final bu = r.values['business_unit'] ?? '';
        final code = r.values['machine_code'] ?? '';
        final name = r.values['machine_name'] ?? '';
        if (!knownBUs.contains(bu.toLowerCase())) {
          issues.add(ImportIssue(
            sheet: '08_Machines',
            row: r.rowNo,
            column: 'BU',
            value: bu,
            error: 'Unknown Business Unit.',
            fix: 'Select one of the 5 approved BUs.',
          ));
          continue;
        }
        if (code.isEmpty || name.isEmpty) {
          issues.add(ImportIssue(
            sheet: '08_Machines',
            row: r.rowNo,
            column: code.isEmpty ? 'Machine Code' : 'Machine Name',
            value: '',
            error: 'Mandatory machine field is blank.',
            fix: 'Provide unique Machine Code and Name.',
          ));
          continue;
        }
        validMachines.add(code);
        if (existingMachines.contains(code)) {
          final ex = existing.machines.firstWhere((m) => m['machine_number'] == code);
          if ((ex['machine_name'] ?? '') == name) {
            unch++;
          } else {
            upd++;
          }
        } else {
          ins++;
        }
        out.add(r.values);
      }
      payload['machines'] = out;
      addSum('08_Machines', rows.length, ins, upd, unch, e0, e0);
    }

    // 9. Machine Operations
    {
      final rows = read('09_Machine_Operations');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      var ins = 0;
      for (final r in rows) {
        final m = r.values['machine_code'] ?? '';
        final op = r.values['operation_code'] ?? '';
        if (!validMachines.contains(m) || !validOps.contains(op)) {
          issues.add(ImportIssue(
            sheet: '09_Machine_Operations',
            row: r.rowNo,
            column: !validMachines.contains(m) ? 'Machine Code' : 'Operation Code',
            value: !validMachines.contains(m) ? m : op,
            error: 'Referenced machine or operation does not exist.',
            fix: 'Ensure both exist in DB or sheets 07/08.',
          ));
          continue;
        }
        ins++;
        out.add(r.values);
      }
      payload['machine_operations'] = out;
      addSum('09_Machine_Operations', rows.length, ins, 0, 0, e0, e0);
    }

    // 10. Part Operations
    {
      final rows = read('10_Part_Operations');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      var ins = 0;
      for (final r in rows) {
        final pn = r.values['part_number'] ?? '';
        final op = r.values['operation_code'] ?? '';
        final seq = int.tryParse(r.values['sequence_no'] ?? '') ?? 0;
        if (!validParts.contains(pn)) {
          issues.add(ImportIssue(
            sheet: '10_Part_Operations',
            row: r.rowNo,
            column: 'Part Number',
            value: pn,
            error: 'Unknown Part Number.',
            fix: 'Add part in 06_Parts or fix spelling.',
          ));
          continue;
        }
        if (!validOps.contains(op)) {
          issues.add(ImportIssue(
            sheet: '10_Part_Operations',
            row: r.rowNo,
            column: 'Operation Code',
            value: op,
            error: 'Unknown Operation Code.',
            fix: 'Add operation in 07_Operations first.',
          ));
          continue;
        }
        if (seq <= 0) {
          issues.add(ImportIssue(
            sheet: '10_Part_Operations',
            row: r.rowNo,
            column: 'Operation Sequence',
            value: r.values['sequence_no'] ?? '',
            error: 'Sequence must be a positive integer.',
            fix: 'Enter 10, 20, 30, etc.',
          ));
          continue;
        }
        validPartOps.add('$pn|$op');
        ins++;
        out.add({
          ...r.values,
          'effective_from': _normDateIso(r.values['effective_from'] ?? ''),
          'effective_until': _normDateIso(r.values['effective_until'] ?? ''),
        });
      }
      payload['part_operations'] = out;
      addSum('10_Part_Operations', rows.length, ins, 0, 0, e0, e0);
    }

    // 11. Part Machine Mapping
    {
      final rows = read('11_Part_Machine_Mapping');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      var ins = 0;
      for (final r in rows) {
        final pn = r.values['part_number'] ?? '';
        final op = r.values['operation_code'] ?? '';
        final m = r.values['machine_code'] ?? '';
        if (!validPartOps.contains('$pn|$op')) {
          issues.add(ImportIssue(
            sheet: '11_Part_Machine_Mapping',
            row: r.rowNo,
            column: 'Part / Operation',
            value: '$pn / $op',
            error: 'Part-Operation mapping does not exist.',
            fix: 'Add routing row in 10_Part_Operations first.',
          ));
          continue;
        }
        if (!validMachines.contains(m)) {
          issues.add(ImportIssue(
            sheet: '11_Part_Machine_Mapping',
            row: r.rowNo,
            column: 'Machine Code',
            value: m,
            error: 'Unknown Machine Code.',
            fix: 'Add machine in 08_Machines first.',
          ));
          continue;
        }
        ins++;
        out.add(r.values);
      }
      payload['part_machine_mappings'] = out;
      addSum('11_Part_Machine_Mapping', rows.length, ins, 0, 0, e0, e0);
    }

    // 12. Piece Rates
    {
      final rows = read('12_Piece_Rates');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      var ins = 0;
      for (final r in rows) {
        final pn = r.values['part_number'] ?? '';
        final op = r.values['operation_code'] ?? '';
        final rate = double.tryParse((r.values['rate_per_piece'] ?? '').replaceAll(',', ''));
        final effFrom = r.values['effective_from'] ?? '';
        if (!validPartOps.contains('$pn|$op')) {
          issues.add(ImportIssue(
            sheet: '12_Piece_Rates',
            row: r.rowNo,
            column: 'Part / Operation',
            value: '$pn / $op',
            error: 'Part-Operation mapping not found.',
            fix: 'Map this part and operation in 10_Part_Operations first.',
          ));
          continue;
        }
        if (rate == null || rate <= 0) {
          issues.add(ImportIssue(
            sheet: '12_Piece_Rates',
            row: r.rowNo,
            column: 'Rate Per Nos',
            value: r.values['rate_per_piece'] ?? '',
            error: 'Piece rate must be strictly greater than 0 INR.',
            fix: 'Enter a valid positive decimal rate (e.g. 4.50).',
          ));
          continue;
        }
        if (effFrom.isEmpty || !_isValidDate(effFrom)) {
          issues.add(ImportIssue(
            sheet: '12_Piece_Rates',
            row: r.rowNo,
            column: 'Effective From',
            value: effFrom,
            error: 'Valid Effective From date is required.',
            fix: 'Use DD/MM/YYYY format.',
          ));
          continue;
        }
        ins++;
        out.add({
          ...r.values,
          'rate_per_piece': rate.toStringAsFixed(4),
          'effective_from': _normDateIso(effFrom),
          'effective_until': _normDateIso(r.values['effective_until'] ?? ''),
        });
      }
      payload['piece_rates'] = out;
      addSum('12_Piece_Rates', rows.length, ins, 0, 0, e0, e0);
    }

    // 13 & 14. Production Groups + Members (MUST total EXACTLY 100.00%!)
    {
      final grpRows = read('13_Production_Groups');
      final memRows = read('14_Group_Members');
      final e0 = issues.length;
      final memByGrp = <String, List<Map<String, dynamic>>>{};
      final seenEmpInGrp = <String>{};

      for (final m in memRows) {
        final gc = m.values['group_code'] ?? '';
        final ec = m.values['employee_code'] ?? '';
        final pct = double.tryParse(m.values['percentage'] ?? '');
        if (!validEmployees.contains(ec)) {
          issues.add(ImportIssue(
            sheet: '14_Group_Members',
            row: m.rowNo,
            column: 'Employee Code',
            value: ec,
            error: 'Unknown Employee Code in group member row.',
            fix: 'Add employee in 02_Employees first.',
          ));
          continue;
        }
        if (!seenEmpInGrp.add('$gc|$ec')) {
          issues.add(ImportIssue(
            sheet: '14_Group_Members',
            row: m.rowNo,
            column: 'Employee Code',
            value: ec,
            error: 'Duplicate employee in group $gc.',
            fix: 'Each employee may appear only once per group.',
          ));
          continue;
        }
        if (pct == null || pct <= 0 || pct > 100) {
          issues.add(ImportIssue(
            sheet: '14_Group_Members',
            row: m.rowNo,
            column: 'Percentage',
            value: m.values['percentage'] ?? '',
            error: 'Enter percentage as 0.01 to 100 (e.g., 50 for 50%).',
            fix: 'Correct percentage value.',
          ));
          continue;
        }
        memByGrp.putIfAbsent(gc, () => []).add({
          'employee_code': ec,
          'percentage_bps': (pct * 100).round(),
        });
      }

      final outGroups = <Map<String, dynamic>>[];
      for (final g in grpRows) {
        final gc = g.values['group_code'] ?? '';
        validGroups.add(gc);
        final mems = memByGrp[gc] ?? const [];
        final sumBps = mems.fold<int>(0, (s, m) => s + ((m['percentage_bps'] as int?) ?? 0));
        if (mems.isEmpty || sumBps != 10000) {
          issues.add(ImportIssue(
            sheet: '14_Group_Members',
            row: g.rowNo,
            column: 'Percentage',
            value: '${(sumBps / 100.0).toStringAsFixed(2)}%',
            error: 'Group $gc percentages must total EXACTLY 100.00%.',
            fix: 'Adjust member rows in 14_Group_Members to total 100%.',
          ));
          continue;
        }
        outGroups.add({
          ...g.values,
          'effective_from': _normDateIso(g.values['effective_from'] ?? ''),
          'effective_until': _normDateIso(g.values['effective_until'] ?? ''),
          'members': mems,
        });
      }
      payload['production_groups'] = outGroups;
      addSum('13_Production_Groups', grpRows.length, outGroups.length, 0, 0, e0, e0);
      if (memRows.isNotEmpty) {
        totalRows += memRows.length;
        summaries.add(SheetSummary(
          sheetName: '14_Group_Members',
          totalRows: memRows.length,
          inserts: memRows.length,
          updates: 0,
          unchanged: 0,
          errors: issues.where((i) => i.sheet == '14_Group_Members' && i.isBlocking).length,
          warnings: 0,
        ));
      }
    }

    // 18. Measuring Instruments
    {
      final rows = read('18_Measuring_Instruments');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      for (final r in rows) {
        final code = r.values['code'] ?? '';
        final name = r.values['name'] ?? '';
        if (code.isEmpty || name.isEmpty) continue;
        validInstruments.add(code);
        out.add({
          ...r.values,
          'calibration_due_date': _normDateIso(r.values['calibration_due_date'] ?? ''),
        });
      }
      payload['measuring_instruments'] = out;
      addSum('18_Measuring_Instruments', rows.length, out.length, 0, 0, e0, e0);
    }

    // 19 & 20. Rejection & Rework Reasons
    for (final cfg in [
      ('19_Rejection_Reasons', 'rejection_reasons'),
      ('20_Rework_Reasons', 'rework_reasons'),
    ]) {
      final rows = read(cfg.$1);
      final e0 = issues.length;
      final out = rows.where((r) => (r.values['code'] ?? '').isNotEmpty).map((r) => r.values).toList();
      payload[cfg.$2] = out;
      addSum(cfg.$1, rows.length, out.length, 0, 0, e0, e0);
    }

    // 16 & 17. FPI Templates & Parameters (with tolerance math check!)
    {
      final tRows = read('16_FPI_Templates');
      final pRows = read('17_FPI_Parameters');
      final e0 = issues.length;
      final paramsByTmpl = <String, List<Map<String, dynamic>>>{};

      for (final p in pRows) {
        final key = '${p.values['template_code']}|${p.values['template_revision']}';
        final type = (p.values['inspection_type'] ?? 'numeric').toLowerCase();
        var nom = double.tryParse(p.values['nominal_value'] ?? '');
        final lt = double.tryParse(p.values['lower_tolerance'] ?? '');
        final ut = double.tryParse(p.values['upper_tolerance'] ?? '');
        var mn = double.tryParse(p.values['min_limit'] ?? '');
        var mx = double.tryParse(p.values['max_limit'] ?? '');

        if (type == 'numeric') {
          if (nom != null && lt != null && mn == null) mn = nom + lt;
          if (nom != null && ut != null && mx == null) mx = nom + ut;
          if (mn != null && mx != null && mn > mx) {
            issues.add(ImportIssue(
              sheet: '17_FPI_Parameters',
              row: p.rowNo,
              column: 'Min / Max Limit',
              value: '$mn > $mx',
              error: 'Minimum limit exceeds Maximum limit.',
              fix: 'Verify Lower/Upper tolerances or Min/Max limits.',
            ));
            continue;
          }
        }
        final instCode = p.values['instrument_code'] ?? '';
        if (instCode.isNotEmpty && !validInstruments.contains(instCode)) {
          issues.add(ImportIssue(
            sheet: '17_FPI_Parameters',
            row: p.rowNo,
            column: 'Instrument Code',
            value: instCode,
            error: 'Instrument Code not yet configured.',
            fix: 'Add instrument in 18_Measuring_Instruments.',
            isBlocking: false,
          ));
        }
        paramsByTmpl.putIfAbsent(key, () => []).add({
          ...p.values,
          'min_limit': mn?.toStringAsFixed(4) ?? '',
          'max_limit': mx?.toStringAsFixed(4) ?? '',
        });
      }

      final outTmpls = <Map<String, dynamic>>[];
      for (final t in tRows) {
        final pn = t.values['part_number'] ?? '';
        final op = t.values['operation_code'] ?? '';
        if (!validPartOps.contains('$pn|$op')) {
          issues.add(ImportIssue(
            sheet: '16_FPI_Templates',
            row: t.rowNo,
            column: 'Part / Operation',
            value: '$pn / $op',
            error: 'FPI Template references unmapped Part-Operation.',
            fix: 'Add mapping in 10_Part_Operations first.',
          ));
          continue;
        }
        final key = '${t.values['template_code']}|${t.values['revision']}';
        outTmpls.add({
          ...t.values,
          'effective_date': _normDateIso(t.values['effective_date'] ?? ''),
          'parameters': paramsByTmpl[key] ?? const [],
        });
      }
      payload['fpi_templates'] = outTmpls;
      addSum('16_FPI_Templates', tRows.length, outTmpls.length, 0, 0, e0, e0);
      if (pRows.isNotEmpty) {
        totalRows += pRows.length;
        summaries.add(SheetSummary(
          sheetName: '17_FPI_Parameters',
          totalRows: pRows.length,
          inserts: pRows.length,
          updates: 0,
          unchanged: 0,
          errors: issues.where((i) => i.sheet == '17_FPI_Parameters' && i.isBlocking).length,
          warnings: issues.where((i) => i.sheet == '17_FPI_Parameters' && !i.isBlocking).length,
        ));
      }
    }

    // 21. Drawings & 22. SOP Documents
    {
      final dRows = read('21_Drawings');
      final e0 = issues.length;
      final out = <Map<String, dynamic>>[];
      for (final r in dRows) {
        final fn = r.values['drawing_filename'] ?? '';
        final ext = fn.split('.').last.toLowerCase();
        if (!['png', 'jpg', 'jpeg', 'webp', 'pdf'].contains(ext)) {
          issues.add(ImportIssue(
            sheet: '21_Drawings',
            row: r.rowNo,
            column: 'Drawing Filename',
            value: fn,
            error: 'Unsupported drawing file format.',
            fix: 'Allowed formats: PNG, JPG, JPEG, WebP, PDF.',
          ));
          continue;
        }
        out.add({
          ...r.values,
          'effective_date': _normDateIso(r.values['effective_date'] ?? ''),
        });
      }
      payload['drawings'] = out;
      addSum('21_Drawings', dRows.length, out.length, 0, 0, e0, e0);

      final sRows = read('22_SOP_Documents');
      payload['sop_documents'] = sRows
          .map((r) => {
                ...r.values,
                'effective_date': _normDateIso(r.values['effective_date'] ?? ''),
              })
          .toList();
      addSum('22_SOP_Documents', sRows.length, sRows.length, 0, 0, issues.length, issues.length);
    }

    // 23 & 24. Proposed Management Users & Supervisor Mapping (STAGED ONLY!)
    {
      final uRows = read('23_Management_Users');
      final sRows = read('24_Supervisor_Mapping');
      payload['management_users'] = uRows.map((r) => r.values).toList();
      payload['supervisor_mappings'] = sRows
          .map((r) => {
                ...r.values,
                'effective_from': _normDateIso(r.values['effective_from'] ?? ''),
                'effective_until': _normDateIso(r.values['effective_until'] ?? ''),
              })
          .toList();
      addSum('23_Management_Users', uRows.length, uRows.length, 0, 0, issues.length, issues.length);
      addSum('24_Supervisor_Mapping', sRows.length, sRows.length, 0, 0, issues.length, issues.length);
    }

    payload['worksheets_processed'] = processedSheets;
    payload['total_rows'] = totalRows;

    return WorkbookValidationResult(
      isSystemWorkbook: isSystem,
      detectedVersion: workbook.detectedVersion,
      parseTimeMs: workbook.parseTimeMs,
      summaries: summaries,
      issues: issues,
      commitPayload: payload,
      worksheetsProcessed: processedSheets,
      totalRows: totalRows,
    );
  }
}
