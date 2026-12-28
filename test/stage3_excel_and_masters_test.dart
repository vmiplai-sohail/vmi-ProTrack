import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/core/security/rbac.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';
import 'package:vmipl_protrack/features/management/dashboard_filter_bar.dart';
import 'package:vmipl_protrack/features/masters/master_data_service.dart';
import 'package:vmipl_protrack/features/masters/master_validation_engine.dart';
import 'package:vmipl_protrack/features/masters/workbook_spec.dart';
import 'package:vmipl_protrack/features/masters/xlsx_engine.dart';

Stage3MasterState _emptyMasterState() => Stage3MasterState(
      lastLoadedAt: DateTime(2026, 12, 23),
      businessUnits: [
        for (final name in kApprovedBusinessUnits)
          {
            'id': 'bu-$name',
            'name': name,
            'code': null,
            'is_active': name == 'Machining Business Unit',
            'remarks': name == 'Machining Business Unit'
                ? 'Phase 1 active business unit'
                : 'Inactive — never auto-activated by Excel',
          },
      ],
    );

void main() {
  test('Blank Master Workbook has exact 27 sheets, 5 BUs, 2 shifts, zero VBA & writes deliverable', () {
    final bytes = MasterWorkbookSpec.buildBlankWorkbook();
    expect(bytes.length, greaterThan(5000));

    // Confirm zero VBA macros in archive
    final zip = ZipDecoder().decodeBytes(bytes);
    expect(zip.files.any((f) => f.name.toLowerCase().contains('vbaproject')), isFalse);

    final parsed = XlsxEngine.parseXlsx(bytes);
    expect(parsed.sheets.length, 27);
    expect(parsed.detectedVersion, '1.0');
    expect(parsed.sheetNames.first, '00_Instructions');
    expect(parsed.sheetNames.last, '26_Field_Dictionary');

    final buSheet = parsed.sheetByName('01_Business_Units')!;
    final joinedBus = buSheet.rows.map((r) => r.join('|')).join('\n');
    for (final name in kApprovedBusinessUnits) {
      expect(joinedBus.contains(name), isTrue);
    }

    final shiftSheet = parsed.sheetByName('15_Shifts')!;
    final joinedShifts = shiftSheet.rows.map((r) => r.join('|')).join('\n');
    expect(joinedShifts.contains('DAY'), isTrue);
    expect(joinedShifts.contains('NIGHT'), isTrue);

    // Verify generated workbook writes cleanly to temp storage (keeps repo root clean)
    final tmp = Directory.systemTemp.createTempSync('vmi_s3_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    File('${tmp.path}/VMIPL_ProTrack_Master_Data.xlsx').writeAsBytesSync(bytes);
  });

  test('Sample Master Workbook validates with ZERO blocking errors & writes deliverable', () {
    final bytes = MasterWorkbookSpec.buildSampleWorkbook();
    final parsed = XlsxEngine.parseXlsx(bytes);
    expect(parsed.sheets.length, 27);

    final res = MasterValidationEngine.validate(
      workbook: parsed,
      existing: _emptyMasterState(),
      filename: 'VMIPL_ProTrack_Master_Data_Sample.xlsx',
    );
    expect(res.isSystemWorkbook, isTrue);
    expect(res.blockingErrorCount, 0,
        reason: res.issues.map((i) => '${i.sheet} R${i.row} ${i.column}: ${i.error}').join('; '));
    expect(res.canCommit, isTrue);
    expect(res.totalInserts, greaterThan(15));

    // Leading zeros preserved!
    final empSheet = parsed.sheetByName('02_Employees')!;
    expect(empSheet.rows.any((r) => r.contains('IMP-0001')), isTrue);
    final partSheet = parsed.sheetByName('06_Parts')!;
    expect(partSheet.rows.any((r) => r.contains('70008731AA')), isTrue);

    final tmp = Directory.systemTemp.createTempSync('vmi_s3_sample_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    File('${tmp.path}/VMIPL_ProTrack_Master_Data_Sample.xlsx').writeAsBytesSync(bytes);
  });

  test('Generates Stage_3_Individual_Excel_Templates.zip with all 24 individual sheets', () {
    final archive = Archive();
    for (final spec in MasterWorkbookSpec.dataSheets) {
      final bytes = MasterWorkbookSpec.buildSingleTemplate(spec.name);
      final parsed = XlsxEngine.parseXlsx(bytes);
      expect(parsed.sheets.length, 1);
      expect(parsed.sheets.first.name, spec.name);
      archive.addFile(ArchiveFile('${spec.name}_Blank.xlsx', bytes.length, bytes));
    }
    final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final tmp = Directory.systemTemp.createTempSync('vmi_s3_zip_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    File('${tmp.path}/Stage_3_Individual_Excel_Templates.zip').writeAsBytesSync(zipBytes);
    expect(zipBytes.length, greaterThan(10000));
  });

  test('Formula injection sanitization neutralizes payloads but preserves negative tolerances', () {
    expect(XlsxEngine.sanitizeForExport('=CMD|calc'), "'=CMD|calc");
    expect(XlsxEngine.sanitizeForExport('+SUM(A1)'), "'+SUM(A1)");
    expect(XlsxEngine.sanitizeForExport('@HYPERLINK'), "'@HYPERLINK");
    expect(XlsxEngine.sanitizeForExport('-0.10'), '-0.10'); // legitimate tolerance!
  });

  test('Validation catches invalid group %, missing contractor, invalid rate, min>max & inactive BU warning', () {
    final bytes = XlsxEngine.buildWorkbook([
      ExcelSheetData(
        name: '01_Business_Units',
        columns: MasterWorkbookSpec.specByName('01_Business_Units')!.columns,
        blankInputRows: 0,
        rows: [
          ['', 'Cutting Business Unit', 'Active', 'Attempt auto-activate'],
        ],
      ),
      ExcelSheetData(
        name: '02_Employees',
        columns: MasterWorkbookSpec.specByName('02_Employees')!.columns,
        blankInputRows: 0,
        rows: [
          ['0099', 'Bad Contract Emp', '', 'Contract', 'MISSING-CTR', 'Op', 'Machining Business Unit', '01/12/2026', 'Active'],
        ],
      ),
      ExcelSheetData(
        name: '13_Production_Groups',
        columns: MasterWorkbookSpec.specByName('13_Production_Groups')!.columns,
        blankInputRows: 0,
        rows: [
          ['GRP-BAD', 'Bad Sum Group', 'Machining Business Unit', '', '', '01/12/2026', '', 'Active'],
        ],
      ),
      ExcelSheetData(
        name: '14_Group_Members',
        columns: MasterWorkbookSpec.specByName('14_Group_Members')!.columns,
        blankInputRows: 0,
        rows: [
          ['GRP-BAD', '0001', '60', '01/12/2026', '', 'Active'],
          ['GRP-BAD', '0002', '30', '01/12/2026', '', 'Active'], // 90% != 100%
        ],
      ),
      ExcelSheetData(
        name: '12_Piece_Rates',
        columns: MasterWorkbookSpec.specByName('12_Piece_Rates')!.columns,
        blankInputRows: 0,
        rows: [
          ['CUST-1', 'NO-PART', 'Machining Business Unit', 'OP-1', '0', '01/12/2026', '', '1', 'Invalid'],
        ],
      ),
      ExcelSheetData(
        name: '17_FPI_Parameters',
        columns: MasterWorkbookSpec.specByName('17_FPI_Parameters')!.columns,
        blankInputRows: 0,
        rows: [
          ['T1', '1', '10', 'P-01', '1', 'Bad Tol', 'numeric', '55', '', '', '60', '50', 'mm', '2', '', 'Yes', 'Yes', '', '', '1'],
        ],
      ),
    ]);

    final existing = _emptyMasterState().copyWith(
      employees: [
        {'id': 'e1', 'employee_code': '0001', 'full_name': 'A', 'is_active': true},
        {'id': 'e2', 'employee_code': '0002', 'full_name': 'B', 'is_active': true},
      ],
    );
    final res = MasterValidationEngine.validate(
      workbook: XlsxEngine.parseXlsx(bytes),
      existing: existing,
      filename: 'bad.xlsx',
    );
    expect(res.canCommit, isFalse);
    expect(res.blockingErrorCount, greaterThanOrEqualTo(4));
    expect(res.issues.any((i) => i.sheet == '01_Business_Units' && !i.isBlocking), isTrue);
    expect(res.issues.any((i) => i.sheet == '02_Employees' && i.column == 'Contractor Code'), isTrue);
    expect(res.issues.any((i) => i.sheet == '14_Group_Members' && i.error.contains('100.00%')), isTrue);
    expect(res.issues.any((i) => i.sheet == '12_Piece_Rates' && i.isBlocking), isTrue);
    expect(res.issues.any((i) => i.sheet == '17_FPI_Parameters' && i.error.contains('Minimum limit')), isTrue);

    // Error report Excel generation works
    final errXlsx = MasterWorkbookSpec.buildErrorReport(
      res.issues.map((e) => (sheet: e.sheet, row: e.row, column: e.column, value: e.value, error: e.error, fix: e.fix)).toList(),
    );
    expect(errXlsx.length, greaterThan(1000));
  });

  test('2,000-row Excel generation, parsing & validation performance benchmark', () {
    final rows = [
      for (var i = 1; i <= 2000; i++)
        [
          'CUST-PERF',
          'PERF-${i.toString().padLeft(5, '0')}',
          'Synthetic Perf Component $i',
          'Load benchmark row',
          'DRG-${i.toString().padLeft(5, '0')}',
          'R01',
          'Active',
        ],
    ];
    final swGen = Stopwatch()..start();
    final bytes = XlsxEngine.buildWorkbook([
      ExcelSheetData(
        name: '05_Customers',
        columns: MasterWorkbookSpec.specByName('05_Customers')!.columns,
        blankInputRows: 0,
        rows: [['CUST-PERF', 'Performance Test Customer', 'Active']],
      ),
      ExcelSheetData(
        name: '06_Parts',
        columns: MasterWorkbookSpec.specByName('06_Parts')!.columns,
        blankInputRows: 0,
        rows: rows,
      ),
    ]);
    swGen.stop();

    final parsed = XlsxEngine.parseXlsx(bytes);
    final swVal = Stopwatch()..start();
    final res = MasterValidationEngine.validate(
      workbook: parsed,
      existing: _emptyMasterState(),
      filename: 'perf_2000.xlsx',
    );
    swVal.stop();

    // ignore: avoid_print
    print('PERF_2000: bytes=${bytes.length} gen_ms=${swGen.elapsedMilliseconds} parse_ms=${parsed.parseTimeMs} val_ms=${swVal.elapsedMilliseconds} rows=${res.totalRows} errors=${res.blockingErrorCount}');
    expect(res.totalRows, 2001);
    expect(res.blockingErrorCount, 0);
    expect(parsed.parseTimeMs, lessThan(5000));
  });

  test('Round-trip export & re-import creates ZERO duplicate inserts', () {
    final st = _emptyMasterState().copyWith(
      customers: [{'id': 'c1', 'code': 'CUST-01', 'name': 'Demo Cust', 'is_active': true}],
      parts: [{'id': 'p1', 'customer_id': 'c1', 'part_number': '001234', 'part_name': 'Bush', 'current_revision': 'R01', 'is_active': true}],
      employees: [{'id': 'e1', 'employee_code': '0001', 'full_name': 'Emp One', 'employment_type': 'direct', 'default_bu_id': 'bu-Machining Business Unit', 'is_active': true}],
    );
    final exported = MasterWorkbookSpec.buildExportFromState(st);
    final parsed = XlsxEngine.parseXlsx(exported);
    final res = MasterValidationEngine.validate(
      workbook: parsed,
      existing: st,
      filename: 'roundtrip.xlsx',
    );
    expect(res.blockingErrorCount, 0);
    final partSum = res.summaries.firstWhere((s) => s.sheetName == '06_Parts');
    expect(partSum.inserts, 0);
    expect(partSum.unchanged, 1);
  });

  test('RBAC blocks Sup/QC from Master sub-routes; allows Plant Head & QC drawing viewer', () {
    const ph = AuthenticatedSession(
      userId: 'u1', fullName: 'PH', designation: 'PH', emailOrCode: 'ph@x',
      role: UserRole.plantHead, buScope: BusinessUnitScope.all(),
    );
    const ps = AuthenticatedSession(
      userId: 'u2', fullName: 'PS', designation: 'PS', emailOrCode: 'ps@x',
      role: UserRole.productionSupervisor, buScope: BusinessUnitScope.assigned(buIds: {'bu1'}, label: 'Machining'),
    );
    const qc = AuthenticatedSession(
      userId: 'u3', fullName: 'QC', designation: 'QC', emailOrCode: 'qc@x',
      role: UserRole.qualitySupervisor, buScope: BusinessUnitScope.assigned(buIds: {'bu1'}, label: 'Machining'),
    );
    expect(RouteAccessGuard.canAccess(session: ph, path: '/management/masters/parts'), isTrue);
    expect(RouteAccessGuard.canAccess(session: ph, path: '/management/masters/balloon-editor/d1'), isTrue);
    expect(RouteAccessGuard.canAccess(session: ps, path: '/management/masters/parts'), isFalse);
    expect(RouteAccessGuard.canAccess(session: ps, path: '/management/masters/piece-rates'), isFalse);
    expect(RouteAccessGuard.canAccess(session: qc, path: '/management/masters/parts'), isFalse);
    expect(RouteAccessGuard.canAccess(session: qc, path: '/management/qc/drawings/view/d1'), isTrue);
  });

  test('Machine status sort priority: Hold(1) -> Pending FPI(2) -> Active(3) -> Idle(4)', () {
    ProductionJob makeJob(JobStatus st, FpiStatus fpi) => ProductionJob(
          id: 'j', jobCode: 'JC', batchId: 'b', displayBatchNumber: 'B-1',
          buId: 'bu', machineId: 'm', machineNumber: 'CNC-01',
          partId: 'p', partNumber: 'P1', partName: 'Part', customerName: 'C1',
          drawingNumber: 'D1', drawingRevision: 'R01', operationId: 'o', operationName: 'Op',
          employeeId: 'e', employeeCode: '0001', employeeName: 'Emp',
          ratePaiseSnapshot: 450, rateRevisionNo: 1, setupCode: 'SU-1',
          isNewSetup: true, shiftType: ShiftType.day,
          shiftDate: DateTime(2026, 12, 23), startedAt: DateTime(2026, 12, 23, 9),
          isGroup: false, status: st, fpiStatus: fpi,
        );
    expect(machineStatusSortPriority(makeJob(JobStatus.onHold, FpiStatus.qualityHold), false), 1);
    expect(machineStatusSortPriority(makeJob(JobStatus.active, FpiStatus.pendingQualityApproval), false), 2);
    expect(machineStatusSortPriority(makeJob(JobStatus.active, FpiStatus.approved), false), 3);
    expect(machineStatusSortPriority(null, false), 4);
  });
}
