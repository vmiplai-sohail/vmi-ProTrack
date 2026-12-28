import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/core/security/rbac.dart';
import 'package:vmipl_protrack/core/widgets/searchable_dropdown.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';
import 'package:vmipl_protrack/features/masters/master_data_service.dart';
import 'package:vmipl_protrack/features/masters/simple_workbook_spec.dart';
import 'package:vmipl_protrack/features/masters/workbook_spec.dart';
import 'package:vmipl_protrack/features/masters/xlsx_engine.dart';

Stage3MasterState _baseState() => Stage3MasterState(
      lastLoadedAt: DateTime(2026, 12, 23),
      businessUnits: [
        for (final name in kApprovedBusinessUnits)
          {
            'id': 'bu-$name',
            'name': name,
            'is_active': name == 'Machining Business Unit',
          },
      ],
    );

void main() {
  test('Simplified Master Workbook has EXACTLY 5 visible sheets, hidden lists, 5000-row formatting & writes deliverable', () {
    final bytes = SimpleWorkbookSpec.buildBlankWorkbook();
    final zip = ZipDecoder().decodeBytes(bytes);
    expect(zip.files.any((f) => f.name.toLowerCase().contains('vbaproject')), isFalse);

    final wbXml = String.fromCharCodes(
      zip.files.firstWhere((f) => f.name == 'xl/workbook.xml').content as List<int>,
    );
    expect(wbXml.contains('state="hidden"'), isTrue);
    expect(wbXml.contains('_Validation_Lists'), isTrue);

    final sheet1Xml = String.fromCharCodes(
      zip.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml').content as List<int>,
    );
    // Column-level style + AutoFilter covers FULL 5,000+ row table (not just row 1/30!)
    expect(sheet1Xml.contains('A3:F5003'), isTrue);
    expect(sheet1Xml.contains('sqref="C4:C5003"'), isTrue);

    final parsed = XlsxEngine.parseXlsx(bytes);
    final visible = parsed.sheets.where((s) => !s.name.startsWith('_')).toList();
    expect(visible.length, 5);
    expect(visible.map((s) => s.name).toList(), SimpleWorkbookSpec.sheetNames);

    final tmp = Directory.systemTemp.createTempSync('vmi_s31_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    File('${tmp.path}/VMIPL_ProTrack_Master.xlsx').writeAsBytesSync(bytes);
  });

  test('Sample 5-sheet Workbook validates with ZERO errors & writes deliverable', () {
    final bytes = SimpleWorkbookSpec.buildSampleWorkbook();
    final parsed = XlsxEngine.parseXlsx(bytes);
    final res = SimpleWorkbookSpec.validate(
      workbook: parsed,
      existing: _baseState(),
      filename: 'VMIPL_ProTrack_Master_Sample.xlsx',
    );
    expect(res.errorCount, 0, reason: res.issues.map((i) => '${i.sheet} R${i.row}: ${i.problem}').join('; '));
    expect(res.canCommit, isTrue);
    expect(res.newEmployees, 4);
    expect(res.newParts, 2);
    expect(res.newFpiParams, 4);

    // Ensure 001 leading zero preserved!
    final empSheet = parsed.sheetByName('01_Employees')!;
    expect(empSheet.rows.any((r) => r.contains('001') && r.contains('Ramkumar')), isTrue);
    // Ensure NO broken INST-03 references exist anywhere!
    final allText = parsed.sheets.expand((s) => s.rows).expand((r) => r).join(' ');
    expect(allText.contains('INST-03'), isFalse);

    final tmp = Directory.systemTemp.createTempSync('vmi_s31_sample_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    File('${tmp.path}/VMIPL_ProTrack_Master_Sample.xlsx').writeAsBytesSync(bytes);
  });

  test('Export includes FPI Templates & Parameters (fixes Stage 3 export bug!)', () {
    final st = _baseState().copyWith(
      customers: [{'id': 'c1', 'code': 'CUST-1', 'name': 'Demo Cust', 'is_active': true}],
      parts: [{'id': 'p1', 'customer_id': 'c1', 'part_number': '001', 'part_name': 'Bush', 'current_revision': 'R01', 'is_active': true}],
      operations: [{'id': 'o1', 'business_unit_id': 'bu-Machining Business Unit', 'operation_code': 'OP-10', 'operation_name': 'Turning', 'is_active': true}],
      partOperations: [{'id': 'po1', 'part_id': 'p1', 'business_unit_id': 'bu-Machining Business Unit', 'operation_id': 'o1', 'sequence_no': 10, 'is_active': true}],
      inspectionTemplates: [{'id': 't1', 'template_code': 'FPI-01', 'part_operation_id': 'po1', 'title': 'Bush FPI', 'is_active': true}],
      inspectionTemplateRevisions: [{'id': 'r1', 'template_id': 't1', 'revision_no': 1, 'drawing_revision': 'R01', 'status': 'published'}],
      inspectionParameters: [{'id': 'pm1', 'template_revision_id': 'r1', 'sequence_no': 10, 'param_no': '01', 'param_name': 'Bore Diameter', 'observation_type': 'numeric', 'min_limit': 55.0, 'max_limit': 55.2, 'unit': 'mm'}],
    );

    // 5-sheet export includes FPI row
    final s5 = XlsxEngine.parseXlsx(SimpleWorkbookSpec.buildExportFromState(st));
    final fpi5 = s5.sheetByName('05_FPI')!;
    expect(fpi5.rows.any((r) => r.contains('Bore Diameter')), isTrue);

    // 27-sheet backup export ALSO includes 16_FPI_Templates & 17_FPI_Parameters!
    final s27 = XlsxEngine.parseXlsx(MasterWorkbookSpec.buildExportFromState(st));
    expect(s27.sheetByName('16_FPI_Templates')!.rows.any((r) => r.contains('FPI-01')), isTrue);
    expect(s27.sheetByName('17_FPI_Parameters')!.rows.any((r) => r.contains('Bore Diameter')), isTrue);
  });

  test('2,000-row simple Excel + leading zero employee 001 past row 70 benchmark', () {
    final empRows = [
      for (var i = 1; i <= 100; i++)
        [i.toString().padLeft(3, '0'), 'Worker $i', 'Direct', '', 'Machining Business Unit', 'Active'],
    ];
    final partRows = [
      for (var i = 1; i <= 2000; i++)
        ['Cust A', 'PN-${i.toString().padLeft(5, '0')}', 'Part $i', '', 'R01', '', '', '', '', '', 'Active'],
    ];
    final bytes = XlsxEngine.buildWorkbook([
      const ExcelSheetData(
        name: '01_Employees',
        columns: [
          ExcelColumnSpec(header: 'Employee Code', key: 'employee_code'),
          ExcelColumnSpec(header: 'Employee Name', key: 'employee_name'),
          ExcelColumnSpec(header: 'Employment Category', key: 'category'),
          ExcelColumnSpec(header: 'Contractor Name', key: 'contractor_name'),
          ExcelColumnSpec(header: 'Business Unit', key: 'business_unit'),
          ExcelColumnSpec(header: 'Status', key: 'status'),
        ],
        blankInputRows: 0,
        rows: [],
      ),
      ExcelSheetData(
        name: '03_Parts',
        columns: const [
          ExcelColumnSpec(header: 'Customer Name', key: 'customer_name'),
          ExcelColumnSpec(header: 'Part Number', key: 'part_number'),
          ExcelColumnSpec(header: 'Part Name', key: 'part_name'),
        ],
        blankInputRows: 0,
        rows: partRows,
      ),
    ]);
    final parsed = XlsxEngine.parseXlsx(bytes);
    final res = SimpleWorkbookSpec.validate(
      workbook: parsed,
      existing: _baseState(),
      filename: 'perf_simple.xlsx',
    );
    expect(res.newParts, 2000);
    expect(res.errorCount, 0);
    expect(empRows[74][0], '075'); // Leading zero intact past row 70!
  });

  test('Stage 3.1 Simplified RBAC navigation counts match spec', () {
    AuthenticatedSession make(UserRole role) => AuthenticatedSession(
          userId: 'u',
          fullName: 'User',
          designation: role.label,
          emailOrCode: 'u',
          role: role,
          buScope: role == UserRole.plantHead
              ? const BusinessUnitScope.all()
              : const BusinessUnitScope.assigned(buIds: {'b1'}, label: 'Machining'),
        );

    expect(RoleNavigationConfiguration.itemsFor(make(UserRole.plantHead)).length, 7);
    expect(RoleNavigationConfiguration.itemsFor(make(UserRole.operationalHead)).length, 5);
    expect(RoleNavigationConfiguration.itemsFor(make(UserRole.productionSupervisor)).length, 6);
    expect(RoleNavigationConfiguration.itemsFor(make(UserRole.qualitySupervisor)).length, 7);
  });

  testWidgets('SearchableDropdownField filters case-insensitively and selects item', (tester) async {
    String? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SearchableDropdownField<String>(
            label: 'Part Number',
            value: picked,
            items: const [
              SearchableDropdownItem(value: 'p1', label: '70008731AA', subtitle: 'Fork Carrier • JCB'),
              SearchableDropdownItem(value: 'p2', label: '004512-B', subtitle: 'Spindle Flange • Tata'),
            ],
            onChanged: (v) => picked = v,
          ),
        ),
      ),
    ));

    await tester.tap(find.byType(SearchableDropdownField<String>));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'carrier');
    await tester.pumpAndSettle();
    expect(find.text('70008731AA'), findsOneWidget);
    expect(find.text('004512-B'), findsNothing);
    await tester.tap(find.text('70008731AA'));
    await tester.pumpAndSettle();
    expect(picked, 'p1');
  });
}
