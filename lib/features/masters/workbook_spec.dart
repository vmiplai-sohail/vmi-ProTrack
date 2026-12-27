/// Versioned 27-worksheet Central Master Workbook specification (v1.0).
///
/// Generates:
///  - `VMIPL_ProTrack_Master_Data.xlsx` (blank w/ 5 BUs & 2 shifts prepopulated)
///  - `VMIPL_ProTrack_Master_Data_Sample.xlsx` (complete consistent synthetic example)
///  - Current Master Data Export (round-trip safe from live DB snapshot!)
///  - Individual Master Blank Templates
///  - Annotated Excel Error Report
library;

import 'dart:typed_data';

import 'master_data_service.dart';
import 'xlsx_engine.dart';

const String kMasterWorkbookVersion = '1.0';

const List<String> kApprovedBusinessUnits = [
  'Cutting Business Unit',
  'Fabrication Business Unit',
  'Bending Business Unit',
  'Powder Business Unit',
  'Machining Business Unit',
];

class MasterSheetSpec {
  const MasterSheetSpec({
    required this.name,
    required this.title,
    required this.subtitle,
    required this.columns,
    this.purpose = '',
  });

  final String name;
  final String title;
  final String subtitle;
  final List<ExcelColumnSpec> columns;
  final String purpose;
}

class MasterWorkbookSpec {
  const MasterWorkbookSpec._();

  static const _status = ['Active', 'Inactive'];
  static const _yesNo = ['Yes', 'No'];
  static const _empType = ['Direct', 'Contract'];
  static const _inspType = ['numeric', 'ok_ng', 'yes_no', 'visual', 'text'];
  static const _units = ['mm', 'cm', 'deg', 'Ra', 'HRC', 'Nos', 'Visual'];
  static const _tmplStatus = ['Draft', 'Published'];

  static final List<MasterSheetSpec> dataSheets = [
    MasterSheetSpec(
      name: '01_Business_Units',
      title: 'VMI ProTrack — Business Units',
      subtitle: 'Exact 5 approved BU names. Excel import never auto-activates inactive units.',
      purpose: 'Company business units & optional codes',
      columns: const [
        ExcelColumnSpec(header: 'BU Code', key: 'code', width: 14, description: 'Optional company code (blank allowed)', example: 'MACH'),
        ExcelColumnSpec(header: 'BU Name', key: 'name', kind: ExcelColKind.mandatory, width: 28, description: 'Exact approved BU display name', example: 'Machining Business Unit', validation: 'Must match one of the 5 approved BUs'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _status, description: 'Active or Inactive', example: 'Active', refSheet: '25_Validation_Lists'),
        ExcelColumnSpec(header: 'Remarks', key: 'remarks', width: 32, description: 'Optional remarks', example: 'Phase 1 active unit'),
      ],
    ),
    MasterSheetSpec(
      name: '02_Employees',
      title: 'VMI ProTrack — Employees (ZERO PINs Stored)',
      subtitle: 'Employee Code is TEXT (leading zeros preserved e.g. 0001). PINs are initialized securely inside the app.',
      purpose: 'Direct & contract employee master',
      columns: const [
        ExcelColumnSpec(header: 'Employee Code', key: 'employee_code', kind: ExcelColKind.mandatory, width: 16, description: 'Unique text code; leading zeros preserved', example: '0001', validation: 'Unique text'),
        ExcelColumnSpec(header: 'Employee Name', key: 'full_name', kind: ExcelColKind.mandatory, width: 26, description: 'Full name', example: 'Ramesh Kulkarni'),
        ExcelColumnSpec(header: 'Employment Category', key: 'category', width: 18, description: 'Skill/trade category', example: 'Skilled'),
        ExcelColumnSpec(header: 'Direct or Contract', key: 'employment_type', kind: ExcelColKind.mandatory, width: 18, dropdownValues: _empType, description: 'Direct or Contract', example: 'Direct', refSheet: '25_Validation_Lists'),
        ExcelColumnSpec(header: 'Contractor Code', key: 'contractor_code', kind: ExcelColKind.conditional, width: 16, description: 'Mandatory when Contract; blank when Direct', example: 'CTR-01', refSheet: '04_Contractors'),
        ExcelColumnSpec(header: 'Designation', key: 'designation', width: 22, description: 'Shop-floor designation', example: 'CNC Operator'),
        ExcelColumnSpec(header: 'Default BU', key: 'default_bu', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, description: 'Primary Business Unit', example: 'Machining Business Unit', refSheet: '01_Business_Units'),
        ExcelColumnSpec(header: 'Joining Date', key: 'joining_date', width: 16, format: 'DD/MM/YYYY', description: 'Optional joining date', example: '15/06/2024'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active', refSheet: '25_Validation_Lists'),
      ],
    ),
    MasterSheetSpec(
      name: '03_Employee_BU_Mapping',
      title: 'VMI ProTrack — Employee Business Unit Authorization',
      subtitle: 'Map employees authorized across multiple Business Units.',
      purpose: 'Multi-BU employee authorizations',
      columns: const [
        ExcelColumnSpec(header: 'Employee Code', key: 'employee_code', kind: ExcelColKind.mandatory, width: 16, example: '0001', refSheet: '02_Employees'),
        ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit', refSheet: '01_Business_Units'),
        ExcelColumnSpec(header: 'Effective From', key: 'effective_from', width: 16, format: 'DD/MM/YYYY', example: '01/12/2026'),
        ExcelColumnSpec(header: 'Effective Until', key: 'effective_until', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '04_Contractors',
      title: 'VMI ProTrack — Contractors',
      subtitle: 'Contract labour agencies (attendance & service charges stay outside Phase 1).',
      purpose: 'Contractor master',
      columns: const [
        ExcelColumnSpec(header: 'Contractor Code', key: 'code', kind: ExcelColKind.mandatory, width: 16, example: 'CTR-01'),
        ExcelColumnSpec(header: 'Contractor Name', key: 'name', kind: ExcelColKind.mandatory, width: 28, example: 'Om Sai Engineering Services'),
        ExcelColumnSpec(header: 'Contact Person', key: 'contact_person', width: 22, example: 'S. Deshmukh'),
        ExcelColumnSpec(header: 'Contact Number', key: 'phone', width: 18, example: '9800012345'),
        ExcelColumnSpec(header: 'Email', key: 'email', width: 24, example: 'ops@example.invalid'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '05_Customers',
      title: 'VMI ProTrack — Customers',
      subtitle: 'Unique Customer Code required; app warns on near-duplicate customer names.',
      purpose: 'Customer master',
      columns: const [
        ExcelColumnSpec(header: 'Customer Code', key: 'code', kind: ExcelColKind.mandatory, width: 16, example: 'CUST-01'),
        ExcelColumnSpec(header: 'Customer Name', key: 'name', kind: ExcelColKind.mandatory, width: 32, example: 'Bharat Precision Systems'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '06_Parts',
      title: 'VMI ProTrack — Parts / Components',
      subtitle: 'Part Number preserved as TEXT (leading zeros intact). Drawings uploaded separately via ZIP or Part Master.',
      purpose: 'Component master',
      columns: const [
        ExcelColumnSpec(header: 'Customer Code', key: 'customer_code', kind: ExcelColKind.mandatory, width: 16, example: 'CUST-01', refSheet: '05_Customers'),
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20, example: '70008731AA'),
        ExcelColumnSpec(header: 'Part Name', key: 'part_name', kind: ExcelColKind.mandatory, width: 30, example: 'Spindle Housing Flange'),
        ExcelColumnSpec(header: 'Description', key: 'description', width: 28, example: 'Forged EN24 flange'),
        ExcelColumnSpec(header: 'Drawing Number', key: 'drawing_number', width: 20, example: 'DRG-70008731'),
        ExcelColumnSpec(header: 'Drawing Revision', key: 'drawing_revision', width: 16, example: 'R01'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '07_Operations',
      title: 'VMI ProTrack — Operations',
      subtitle: 'Unique Operation Code per Business Unit.',
      purpose: 'Manufacturing operations',
      columns: const [
        ExcelColumnSpec(header: 'BU', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit', refSheet: '01_Business_Units'),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', kind: ExcelColKind.mandatory, width: 16, example: 'OP-10'),
        ExcelColumnSpec(header: 'Operation Name', key: 'operation_name', kind: ExcelColKind.mandatory, width: 28, example: 'CNC Rough Turning'),
        ExcelColumnSpec(header: 'Description', key: 'description', width: 28, example: 'OD & face roughing'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '08_Machines',
      title: 'VMI ProTrack — Machines',
      subtitle: 'Only active BU machines appear on active shop-floor dashboards.',
      purpose: 'Plant machine master',
      columns: const [
        ExcelColumnSpec(header: 'BU', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit', refSheet: '01_Business_Units'),
        ExcelColumnSpec(header: 'Machine Code', key: 'machine_code', kind: ExcelColKind.mandatory, width: 16, example: 'CNC-01'),
        ExcelColumnSpec(header: 'Machine Name', key: 'machine_name', kind: ExcelColKind.mandatory, width: 26, example: 'CNC Lathe 01'),
        ExcelColumnSpec(header: 'Machine Type', key: 'machine_type', width: 22, example: 'CNC Turning Center'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '09_Machine_Operations',
      title: 'VMI ProTrack — Machine to Operation Mapping',
      subtitle: 'Defines which operations each machine can perform.',
      purpose: 'Machine capability matrix',
      columns: const [
        ExcelColumnSpec(header: 'Machine Code', key: 'machine_code', kind: ExcelColKind.mandatory, width: 16, example: 'CNC-01', refSheet: '08_Machines'),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', kind: ExcelColKind.mandatory, width: 16, example: 'OP-10', refSheet: '07_Operations'),
        ExcelColumnSpec(header: 'BU', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit', refSheet: '01_Business_Units'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '10_Part_Operations',
      title: 'VMI ProTrack — Part Operation Routing',
      subtitle: 'Ordered manufacturing sequence per component.',
      purpose: 'Part-wise operation routing',
      columns: const [
        ExcelColumnSpec(header: 'Customer Code', key: 'customer_code', kind: ExcelColKind.mandatory, width: 16, example: 'CUST-01', refSheet: '05_Customers'),
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20, example: '70008731AA', refSheet: '06_Parts'),
        ExcelColumnSpec(header: 'BU', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit'),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', kind: ExcelColKind.mandatory, width: 16, example: 'OP-10', refSheet: '07_Operations'),
        ExcelColumnSpec(header: 'Operation Sequence', key: 'sequence_no', kind: ExcelColKind.mandatory, width: 16, isNumeric: true, example: '10'),
        ExcelColumnSpec(header: 'Effective From', key: 'effective_from', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Effective Until', key: 'effective_until', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '11_Part_Machine_Mapping',
      title: 'VMI ProTrack — Part Operation Eligible Machines',
      subtitle: 'Restricts employee machine selector to eligible machines per part-operation.',
      purpose: 'Part-op machine eligibility',
      columns: const [
        ExcelColumnSpec(header: 'Customer Code', key: 'customer_code', kind: ExcelColKind.mandatory, width: 16, example: 'CUST-01'),
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20, example: '70008731AA', refSheet: '06_Parts'),
        ExcelColumnSpec(header: 'BU', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit'),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', kind: ExcelColKind.mandatory, width: 16, example: 'OP-10', refSheet: '07_Operations'),
        ExcelColumnSpec(header: 'Machine Code', key: 'machine_code', kind: ExcelColKind.mandatory, width: 16, example: 'CNC-01', refSheet: '08_Machines'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '12_Piece_Rates',
      title: 'VMI ProTrack — Piece Rates (PER NOS, INR)',
      subtitle: 'Exact positive rates only. Changing rates never recalculates past approved earnings. Overlapping dates rejected.',
      purpose: 'Effective-dated piece rates',
      columns: const [
        ExcelColumnSpec(header: 'Customer Code', key: 'customer_code', kind: ExcelColKind.mandatory, width: 16, example: 'CUST-01'),
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20, example: '70008731AA', refSheet: '06_Parts'),
        ExcelColumnSpec(header: 'BU', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit'),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', kind: ExcelColKind.mandatory, width: 16, example: 'OP-10', refSheet: '07_Operations'),
        ExcelColumnSpec(header: 'Rate Per Nos', key: 'rate_per_piece', kind: ExcelColKind.mandatory, width: 16, isNumeric: true, format: '#,##0.0000', example: '4.50', validation: '> 0 INR'),
        ExcelColumnSpec(header: 'Effective From', key: 'effective_from', kind: ExcelColKind.mandatory, width: 16, format: 'DD/MM/YYYY', example: '01/12/2026'),
        ExcelColumnSpec(header: 'Effective Until', key: 'effective_until', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Revision', key: 'revision_no', width: 10, isNumeric: true, example: '1'),
        ExcelColumnSpec(header: 'Revision Reason', key: 'reason', kind: ExcelColKind.mandatory, width: 28, example: 'Approved master rate'),
      ],
    ),
    MasterSheetSpec(
      name: '13_Production_Groups',
      title: 'VMI ProTrack — Production Groups',
      subtitle: 'Group headers; member percentages defined in 14_Group_Members (must equal exactly 100%).',
      purpose: 'Group production headers',
      columns: const [
        ExcelColumnSpec(header: 'Group Code', key: 'group_code', kind: ExcelColKind.mandatory, width: 16, example: 'GRP-01'),
        ExcelColumnSpec(header: 'Group Name', key: 'group_name', kind: ExcelColKind.mandatory, width: 28, example: 'CNC Turning Team A'),
        ExcelColumnSpec(header: 'BU', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit'),
        ExcelColumnSpec(header: 'Applicable Part', key: 'part_number', width: 18),
        ExcelColumnSpec(header: 'Applicable Operation', key: 'operation_code', width: 18),
        ExcelColumnSpec(header: 'Effective From', key: 'effective_from', width: 16, format: 'DD/MM/YYYY', example: '01/12/2026'),
        ExcelColumnSpec(header: 'Effective Until', key: 'effective_until', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '14_Group_Members',
      title: 'VMI ProTrack — Group Member Distribution (Exact 100%)',
      subtitle: 'Enter 50 for 50% (NOT 0.50). Each group must sum to EXACTLY 100.00%. Zero duplicate members.',
      purpose: 'Group percentage allocations',
      columns: const [
        ExcelColumnSpec(header: 'Group Code', key: 'group_code', kind: ExcelColKind.mandatory, width: 16, example: 'GRP-01', refSheet: '13_Production_Groups'),
        ExcelColumnSpec(header: 'Employee Code', key: 'employee_code', kind: ExcelColKind.mandatory, width: 16, example: '0001', refSheet: '02_Employees'),
        ExcelColumnSpec(header: 'Percentage', key: 'percentage', kind: ExcelColKind.mandatory, width: 14, isNumeric: true, example: '50', validation: 'Sum per group = 100'),
        ExcelColumnSpec(header: 'Effective From', key: 'effective_from', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Effective Until', key: 'effective_until', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '15_Shifts',
      title: 'VMI ProTrack — Shifts (Asia/Kolkata)',
      subtitle: 'Approved 12-hour shifts: Day (08:00 AM–08:00 PM), Night (08:00 PM–08:00 AM).',
      purpose: 'Operational shifts',
      columns: const [
        ExcelColumnSpec(header: 'Shift Code', key: 'code', kind: ExcelColKind.mandatory, width: 14, example: 'DAY'),
        ExcelColumnSpec(header: 'Shift Name', key: 'name', kind: ExcelColKind.mandatory, width: 22, example: 'Day Shift'),
        ExcelColumnSpec(header: 'Start Time', key: 'start_time', kind: ExcelColKind.mandatory, width: 16, example: '08:00 AM'),
        ExcelColumnSpec(header: 'End Time', key: 'end_time', kind: ExcelColKind.mandatory, width: 16, example: '08:00 PM'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '16_FPI_Templates',
      title: 'VMI ProTrack — First Piece Inspection Templates',
      subtitle: 'Versioned FPI templates linked to Part-Operation and Drawing Revision.',
      purpose: 'FPI template headers',
      columns: const [
        ExcelColumnSpec(header: 'Template Code', key: 'template_code', kind: ExcelColKind.mandatory, width: 18, example: 'FPI-70008731-OP10'),
        ExcelColumnSpec(header: 'Template Name', key: 'template_name', kind: ExcelColKind.mandatory, width: 30, example: 'Spindle Flange Turning FPI'),
        ExcelColumnSpec(header: 'Revision', key: 'revision', kind: ExcelColKind.mandatory, width: 10, isNumeric: true, example: '1'),
        ExcelColumnSpec(header: 'Customer Code', key: 'customer_code', kind: ExcelColKind.mandatory, width: 16, example: 'CUST-01'),
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20, example: '70008731AA'),
        ExcelColumnSpec(header: 'BU', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits, example: 'Machining Business Unit'),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', kind: ExcelColKind.mandatory, width: 16, example: 'OP-10'),
        ExcelColumnSpec(header: 'Drawing Number', key: 'drawing_number', width: 18, example: 'DRG-70008731'),
        ExcelColumnSpec(header: 'Drawing Revision', key: 'drawing_revision', width: 14, example: 'R01'),
        ExcelColumnSpec(header: 'Effective Date', key: 'effective_date', width: 16, format: 'DD/MM/YYYY', example: '01/12/2026'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 14, dropdownValues: _tmplStatus, example: 'Published'),
      ],
    ),
    MasterSheetSpec(
      name: '17_FPI_Parameters',
      title: 'VMI ProTrack — FPI Parameters & Tolerances',
      subtitle: 'Supports bilateral/unilateral tolerances, min/max direct limits, OK/NG, Go/No-Go, and balloon references.',
      purpose: 'Inspection parameters',
      columns: const [
        ExcelColumnSpec(header: 'Template Code', key: 'template_code', kind: ExcelColKind.mandatory, width: 18, refSheet: '16_FPI_Templates'),
        ExcelColumnSpec(header: 'Template Revision', key: 'template_revision', kind: ExcelColKind.mandatory, width: 14, isNumeric: true, example: '1'),
        ExcelColumnSpec(header: 'Parameter Sequence', key: 'sequence_no', kind: ExcelColKind.mandatory, width: 14, isNumeric: true, example: '10'),
        ExcelColumnSpec(header: 'Parameter Code', key: 'param_code', kind: ExcelColKind.mandatory, width: 14, example: 'P-01'),
        ExcelColumnSpec(header: 'Balloon Number', key: 'balloon_no', width: 14, example: '1'),
        ExcelColumnSpec(header: 'Parameter Name', key: 'param_name', kind: ExcelColKind.mandatory, width: 26, example: 'Bore Diameter'),
        ExcelColumnSpec(header: 'Inspection Type', key: 'inspection_type', kind: ExcelColKind.mandatory, width: 16, dropdownValues: _inspType, example: 'numeric'),
        ExcelColumnSpec(header: 'Nominal Dimension', key: 'nominal_value', kind: ExcelColKind.conditional, width: 16, isNumeric: true, example: '55.10'),
        ExcelColumnSpec(header: 'Lower Tolerance', key: 'lower_tolerance', kind: ExcelColKind.conditional, width: 14, isNumeric: true, example: '-0.10'),
        ExcelColumnSpec(header: 'Upper Tolerance', key: 'upper_tolerance', kind: ExcelColKind.conditional, width: 14, isNumeric: true, example: '0.10'),
        ExcelColumnSpec(header: 'Minimum Limit', key: 'min_limit', width: 14, isNumeric: true, example: '55.00'),
        ExcelColumnSpec(header: 'Maximum Limit', key: 'max_limit', width: 14, isNumeric: true, example: '55.20'),
        ExcelColumnSpec(header: 'Unit', key: 'unit', width: 10, dropdownValues: _units, example: 'mm'),
        ExcelColumnSpec(header: 'Decimal Precision', key: 'decimal_precision', width: 14, isNumeric: true, example: '2'),
        ExcelColumnSpec(header: 'Instrument Code', key: 'instrument_code', width: 16, example: 'INST-03', refSheet: '18_Measuring_Instruments'),
        ExcelColumnSpec(header: 'CTQ', key: 'ctq', kind: ExcelColKind.mandatory, width: 9, dropdownValues: _yesNo, example: 'Yes'),
        ExcelColumnSpec(header: 'Mandatory', key: 'mandatory', kind: ExcelColKind.mandatory, width: 11, dropdownValues: _yesNo, example: 'Yes'),
        ExcelColumnSpec(header: 'Inspection Instructions', key: 'instructions', width: 28, example: 'Check at 3 positions'),
        ExcelColumnSpec(header: 'Drawing Filename', key: 'drawing_filename', width: 24, example: '70008731AA_R01.png'),
        ExcelColumnSpec(header: 'Drawing Page', key: 'drawing_page', width: 12, isNumeric: true, example: '1'),
      ],
    ),
    MasterSheetSpec(
      name: '18_Measuring_Instruments',
      title: 'VMI ProTrack — Measuring Instruments',
      subtitle: 'Calibration tracking & instrument master.',
      purpose: 'Inspection gauges & instruments',
      columns: const [
        ExcelColumnSpec(header: 'Instrument Code', key: 'code', kind: ExcelColKind.mandatory, width: 16, example: 'INST-01'),
        ExcelColumnSpec(header: 'Instrument Name', key: 'name', kind: ExcelColKind.mandatory, width: 28, example: 'Digital Vernier Caliper'),
        ExcelColumnSpec(header: 'Instrument Type', key: 'instrument_type', width: 18, example: 'Dimensional'),
        ExcelColumnSpec(header: 'Measuring Range', key: 'measuring_range', width: 18, example: '0-150 mm'),
        ExcelColumnSpec(header: 'Least Count', key: 'least_count', width: 14, example: '0.01 mm'),
        ExcelColumnSpec(header: 'Unit', key: 'unit', width: 10, dropdownValues: _units, example: 'mm'),
        ExcelColumnSpec(header: 'Calibration Due Date', key: 'calibration_due_date', width: 18, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '19_Rejection_Reasons',
      title: 'VMI ProTrack — Rejection Reasons',
      subtitle: 'Scrap reason codes used during production submission.',
      purpose: 'Rejection codes',
      columns: const [
        ExcelColumnSpec(header: 'Reason Code', key: 'code', kind: ExcelColKind.mandatory, width: 14, example: 'REJ-01'),
        ExcelColumnSpec(header: 'Reason Description', key: 'reason_text', kind: ExcelColKind.mandatory, width: 32, example: 'Oversize Bore / OD'),
        ExcelColumnSpec(header: 'BU', key: 'business_unit', width: 26, dropdownValues: kApprovedBusinessUnits),
        ExcelColumnSpec(header: 'Applicable Operation', key: 'operation_code', width: 18),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '20_Rework_Reasons',
      title: 'VMI ProTrack — Rework Reasons (Zero Additional Pay)',
      subtitle: 'Rework always carries ZERO additional piece-rate earnings.',
      purpose: 'Rework codes',
      columns: const [
        ExcelColumnSpec(header: 'Reason Code', key: 'code', kind: ExcelColKind.mandatory, width: 14, example: 'RW-01'),
        ExcelColumnSpec(header: 'Reason Description', key: 'reason_text', kind: ExcelColKind.mandatory, width: 32, example: 'Re-deburring Required'),
        ExcelColumnSpec(header: 'BU', key: 'business_unit', width: 26, dropdownValues: kApprovedBusinessUnits),
        ExcelColumnSpec(header: 'Applicable Operation', key: 'operation_code', width: 18),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '21_Drawings',
      title: 'VMI ProTrack — Engineering Drawing References',
      subtitle: 'Reference filenames only (PNG/JPG/JPEG/WebP/PDF). Upload actual files via Companion ZIP or Part Master.',
      purpose: 'Drawing metadata & filenames',
      columns: const [
        ExcelColumnSpec(header: 'Customer Code', key: 'customer_code', kind: ExcelColKind.mandatory, width: 16, example: 'CUST-01'),
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20, example: '70008731AA'),
        ExcelColumnSpec(header: 'Drawing Number', key: 'drawing_number', kind: ExcelColKind.mandatory, width: 20, example: 'DRG-70008731'),
        ExcelColumnSpec(header: 'Drawing Revision', key: 'drawing_revision', kind: ExcelColKind.mandatory, width: 14, example: 'R01'),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', width: 16),
        ExcelColumnSpec(header: 'Drawing Filename', key: 'drawing_filename', kind: ExcelColKind.mandatory, width: 28, example: '70008731AA_R01.png'),
        ExcelColumnSpec(header: 'Sheet Number', key: 'sheet_number', width: 12, isNumeric: true, example: '1'),
        ExcelColumnSpec(header: 'Effective Date', key: 'effective_date', width: 16, format: 'DD/MM/YYYY', example: '01/12/2026'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '22_SOP_Documents',
      title: 'VMI ProTrack — SOP Document References (PDF)',
      subtitle: 'Standard Operating Procedures only. No employee/component/inspection photography.',
      purpose: 'SOP PDF metadata',
      columns: const [
        ExcelColumnSpec(header: 'Document Code', key: 'doc_code', kind: ExcelColKind.mandatory, width: 16, example: 'SOP-001'),
        ExcelColumnSpec(header: 'Document Name', key: 'doc_name', kind: ExcelColKind.mandatory, width: 30, example: 'CNC Turning Setup SOP'),
        ExcelColumnSpec(header: 'Customer Code', key: 'customer_code', width: 16),
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', width: 18),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', width: 16),
        ExcelColumnSpec(header: 'Revision', key: 'revision', kind: ExcelColKind.mandatory, width: 10, example: 'R01'),
        ExcelColumnSpec(header: 'Filename', key: 'filename', kind: ExcelColKind.mandatory, width: 28, example: 'SOP-001_R01.pdf'),
        ExcelColumnSpec(header: 'Effective Date', key: 'effective_date', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '23_Management_Users',
      title: 'VMI ProTrack — Proposed Management Users (Review Required)',
      subtitle: 'Staged for explicit Plant Head approval. Passwords & auth tokens are NEVER imported.',
      purpose: 'Proposed management account staging',
      columns: const [
        ExcelColumnSpec(header: 'Name', key: 'name', kind: ExcelColKind.mandatory, width: 26),
        ExcelColumnSpec(header: 'Email', key: 'email', kind: ExcelColKind.mandatory, width: 30),
        ExcelColumnSpec(header: 'Designation', key: 'designation', kind: ExcelColKind.mandatory, width: 24),
        ExcelColumnSpec(header: 'Proposed Role', key: 'proposed_role', kind: ExcelColKind.mandatory, width: 22),
        ExcelColumnSpec(header: 'Proposed Business Unit', key: 'proposed_bu', width: 26, dropdownValues: kApprovedBusinessUnits),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
    MasterSheetSpec(
      name: '24_Supervisor_Mapping',
      title: 'VMI ProTrack — Proposed Supervisor Mapping (Review Required)',
      subtitle: 'Staged for Plant Head review. Zero silent privilege escalation.',
      purpose: 'Proposed BU supervisor mapping',
      columns: const [
        ExcelColumnSpec(header: 'Management Email', key: 'email', kind: ExcelColKind.mandatory, width: 30),
        ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits),
        ExcelColumnSpec(header: 'Supervisor Role', key: 'supervisor_role', kind: ExcelColKind.mandatory, width: 24),
        ExcelColumnSpec(header: 'Effective From', key: 'effective_from', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Effective Until', key: 'effective_until', width: 16, format: 'DD/MM/YYYY'),
        ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.mandatory, width: 13, dropdownValues: _status, example: 'Active'),
      ],
    ),
  ];

  static MasterSheetSpec? specByName(String name) {
    for (final s in dataSheets) {
      if (s.name.toLowerCase() == name.toLowerCase()) return s;
    }
    return null;
  }

  /// Build `00_Instructions`, all 24 data sheets, `25_Validation_Lists`, `26_Field_Dictionary` (total: **27 sheets**!).
  static Uint8List buildBlankWorkbook() {
    final buRows = kApprovedBusinessUnits
        .map((n) => [
              '',
              n,
              n == 'Machining Business Unit' ? 'Active' : 'Inactive',
              n == 'Machining Business Unit'
                  ? 'Phase 1 active business unit'
                  : 'Inactive — never auto-activated by Excel',
            ])
        .toList();
    final shiftRows = [
      ['DAY', 'Day Shift', '08:00 AM', '08:00 PM', 'Active'],
      ['NIGHT', 'Night Shift', '08:00 PM', '08:00 AM', 'Active'],
    ];
    return _assemble27Sheets(
      overrides: {
        '01_Business_Units': buRows,
        '15_Shifts': shiftRows,
      },
      blankInputRows: 30,
    );
  }

  /// Complete internally consistent synthetic Sample Workbook (`VMIPL_ProTrack_Master_Data_Sample.xlsx`).
  static Uint8List buildSampleWorkbook() {
    return _assemble27Sheets(
      overrides: {
        '01_Business_Units': [
          ['', 'Cutting Business Unit', 'Inactive', 'Future phase'],
          ['', 'Fabrication Business Unit', 'Inactive', 'Future phase'],
          ['', 'Bending Business Unit', 'Inactive', 'Future phase'],
          ['', 'Powder Business Unit', 'Inactive', 'Future phase'],
          ['', 'Machining Business Unit', 'Active', 'Phase 1 active unit'],
        ],
        '02_Employees': [
          ['IMP-0001', 'Sanjay Sample Kulkarni', 'Skilled', 'Direct', '', 'CNC Operator', 'Machining Business Unit', '01/04/2025', 'Active'],
          ['IMP-0002', 'Mahesh Sample Patil', 'Skilled', 'Contract', 'CTR-IMP-01', 'VMC Operator', 'Machining Business Unit', '10/06/2025', 'Active'],
          ['IMP-0003', 'Ganesh Sample Jadhav', 'Semi-Skilled', 'Direct', '', 'Machining Operator', 'Machining Business Unit', '15/08/2025', 'Active'],
        ],
        '03_Employee_BU_Mapping': [
          ['IMP-0001', 'Machining Business Unit', '01/12/2026', '', 'Active'],
          ['IMP-0001', 'Bending Business Unit', '01/12/2026', '', 'Active'],
          ['IMP-0002', 'Machining Business Unit', '01/12/2026', '', 'Active'],
          ['IMP-0003', 'Machining Business Unit', '01/12/2026', '', 'Active'],
        ],
        '04_Contractors': [
          ['CTR-IMP-01', 'Sahyadri Sample Workforce', 'V. Pawar', '9800001122', 'sahyadri@example.invalid', 'Active'],
        ],
        '05_Customers': [
          ['CUST-IMP-01', 'Deccan Sample Mobility Ltd.', 'Active'],
        ],
        '06_Parts': [
          ['CUST-IMP-01', '70008731AA', 'Spindle Housing Flange', 'EN24 forged flange', 'DRG-70008731', 'R01', 'Active'],
        ],
        '07_Operations': [
          ['Machining Business Unit', 'OP-IMP-10', 'CNC Turning', 'OD & bore rough/finish', 'Active'],
          ['Machining Business Unit', 'OP-IMP-20', 'VMC Drilling', 'PCD hole drilling', 'Active'],
        ],
        '08_Machines': [
          ['Machining Business Unit', 'CNC-IMP-01', 'CNC Turning Center S1', 'CNC Lathe', 'Active'],
          ['Machining Business Unit', 'VMC-IMP-01', 'VMC Machining Center S1', 'VMC', 'Active'],
        ],
        '09_Machine_Operations': [
          ['CNC-IMP-01', 'OP-IMP-10', 'Machining Business Unit', 'Active'],
          ['VMC-IMP-01', 'OP-IMP-20', 'Machining Business Unit', 'Active'],
        ],
        '10_Part_Operations': [
          ['CUST-IMP-01', '70008731AA', 'Machining Business Unit', 'OP-IMP-10', '10', '01/12/2026', '', 'Active'],
          ['CUST-IMP-01', '70008731AA', 'Machining Business Unit', 'OP-IMP-20', '20', '01/12/2026', '', 'Active'],
        ],
        '11_Part_Machine_Mapping': [
          ['CUST-IMP-01', '70008731AA', 'Machining Business Unit', 'OP-IMP-10', 'CNC-IMP-01', 'Active'],
          ['CUST-IMP-01', '70008731AA', 'Machining Business Unit', 'OP-IMP-20', 'VMC-IMP-01', 'Active'],
        ],
        '12_Piece_Rates': [
          ['CUST-IMP-01', '70008731AA', 'Machining Business Unit', 'OP-IMP-10', '4.50', '01/12/2026', '', '1', 'Sample initial rate'],
          ['CUST-IMP-01', '70008731AA', 'Machining Business Unit', 'OP-IMP-20', '6.25', '01/12/2026', '', '1', 'Sample drilling rate'],
        ],
        '13_Production_Groups': [
          ['GRP-IMP-01', 'Sample Machining Team A', 'Machining Business Unit', '70008731AA', 'OP-IMP-10', '01/12/2026', '', 'Active'],
        ],
        '14_Group_Members': [
          ['GRP-IMP-01', 'IMP-0001', '50', '01/12/2026', '', 'Active'],
          ['GRP-IMP-01', 'IMP-0002', '30', '01/12/2026', '', 'Active'],
          ['GRP-IMP-01', 'IMP-0003', '20', '01/12/2026', '', 'Active'],
        ],
        '15_Shifts': [
          ['DAY', 'Day Shift', '08:00 AM', '08:00 PM', 'Active'],
          ['NIGHT', 'Night Shift', '08:00 PM', '08:00 AM', 'Active'],
        ],
        '16_FPI_Templates': [
          ['FPI-IMP-01', 'Spindle Flange Turning FPI', '1', 'CUST-IMP-01', '70008731AA', 'Machining Business Unit', 'OP-IMP-10', 'DRG-70008731', 'R01', '01/12/2026', 'Published'],
        ],
        '17_FPI_Parameters': [
          ['FPI-IMP-01', '1', '10', 'P-01', '1', 'Bore Diameter', 'numeric', '55.10', '-0.10', '0.10', '55.00', '55.20', 'mm', '2', 'INST-IMP-01', 'Yes', 'Yes', 'Check bore at 3 positions', '70008731AA_R01.png', '1'],
          ['FPI-IMP-01', '1', '20', 'P-02', '2', 'Surface Finish', 'ok_ng', '', '', '', '', '', 'Visual', '0', '', 'No', 'Yes', 'No burr or chatter marks', '70008731AA_R01.png', '1'],
        ],
        '18_Measuring_Instruments': [
          ['INST-IMP-01', 'Bore Gauge 50-100', 'Dimensional', '50-100 mm', '0.01 mm', 'mm', '31/12/2027', 'Active'],
        ],
        '19_Rejection_Reasons': [
          ['REJ-IMP-01', 'Oversize Bore (Sample)', 'Machining Business Unit', 'OP-IMP-10', 'Active'],
        ],
        '20_Rework_Reasons': [
          ['RW-IMP-01', 'Deburring Needed (Sample)', 'Machining Business Unit', 'OP-IMP-10', 'Active'],
        ],
        '21_Drawings': [
          ['CUST-IMP-01', '70008731AA', 'DRG-70008731', 'R01', 'OP-IMP-10', '70008731AA_R01.png', '1', '01/12/2026', 'Active'],
        ],
        '22_SOP_Documents': [
          ['SOP-IMP-01', 'CNC Turning Setup SOP', 'CUST-IMP-01', '70008731AA', 'OP-IMP-10', 'R01', 'SOP-IMP-01_R01.pdf', '01/12/2026', 'Active'],
        ],
        '24_Supervisor_Mapping': [
          ['mach.supervisor.dev@vmipl-demo.invalid', 'Machining Business Unit', 'Production Supervisor', '01/12/2026', '', 'Active'],
        ],
      },
      blankInputRows: 10,
    );
  }

  /// Export CURRENT live database master snapshot in the exact same 27-sheet format (round-trip safe!).
  static Uint8List buildExportFromState(Stage3MasterState s) {
    String fmtDate(dynamic raw) {
      if (raw == null) return '';
      final str = raw.toString();
      if (str.length >= 10 && str[4] == '-' && str[7] == '-') {
        return '${str.substring(8, 10)}/${str.substring(5, 7)}/${str.substring(0, 4)}';
      }
      return str;
    }

    String statusOf(dynamic active) => (active == false) ? 'Inactive' : 'Active';

    final buRows = s.businessUnits
        .map((b) => [
              (b['code'] ?? '').toString(),
              (b['name'] ?? '').toString(),
              statusOf(b['is_active']),
              (b['remarks'] ?? '').toString(),
            ])
        .toList();

    final empRows = s.employees
        .map((e) => [
              (e['employee_code'] ?? '').toString(),
              (e['full_name'] ?? '').toString(),
              (e['category'] ?? '').toString(),
              (e['employment_type'] ?? 'direct').toString().toLowerCase() == 'contract'
                  ? 'Contract'
                  : 'Direct',
              s.contractorCodeById(e['contractor_id'] as String?),
              (e['designation'] ?? '').toString(),
              s.buNameById(e['default_bu_id'] as String?),
              fmtDate(e['joining_date']),
              statusOf(e['is_active']),
            ])
        .toList();

    final empBuRows = s.employeeBuMappings
        .map((m) => [
              s.employeeCodeById(m['employee_id'] as String?),
              s.buNameById(m['business_unit_id'] as String?),
              fmtDate(m['effective_from']),
              fmtDate(m['effective_until']),
              statusOf(m['is_active']),
            ])
        .toList();

    final contractorRows = s.contractors
        .map((c) => [
              (c['code'] ?? '').toString(),
              (c['name'] ?? '').toString(),
              (c['contact_person'] ?? '').toString(),
              (c['phone'] ?? '').toString(),
              (c['email'] ?? '').toString(),
              statusOf(c['is_active']),
            ])
        .toList();

    final customerRows = s.customers
        .map((c) => [
              (c['code'] ?? '').toString(),
              (c['name'] ?? '').toString(),
              statusOf(c['is_active']),
            ])
        .toList();

    final partRows = s.parts
        .map((p) => [
              s.customerCodeById(p['customer_id'] as String?),
              (p['part_number'] ?? '').toString(),
              (p['part_name'] ?? '').toString(),
              (p['description'] ?? '').toString(),
              (p['drawing_number'] ?? '').toString(),
              (p['current_revision'] ?? 'R01').toString(),
              statusOf(p['is_active']),
            ])
        .toList();

    final opRows = s.operations
        .map((o) => [
              s.buNameById(o['business_unit_id'] as String?),
              (o['operation_code'] ?? '').toString(),
              (o['operation_name'] ?? '').toString(),
              (o['description'] ?? '').toString(),
              statusOf(o['is_active']),
            ])
        .toList();

    final machRows = s.machines
        .map((m) => [
              s.buNameById(m['business_unit_id'] as String?),
              (m['machine_number'] ?? '').toString(),
              (m['machine_name'] ?? '').toString(),
              (m['machine_type'] ?? '').toString(),
              statusOf(m['is_active']),
            ])
        .toList();

    final opById = {for (final o in s.operations) o['id']: o};
    final partById = {for (final p in s.parts) p['id']: p};
    final poById = {for (final po in s.partOperations) po['id']: po};

    final machOpRows = s.machineOperations.map((mo) {
      final op = opById[mo['operation_id']];
      return [
        s.machineNumberById(mo['machine_id'] as String?),
        (op?['operation_code'] ?? '').toString(),
        s.buNameById(op?['business_unit_id'] as String?),
        statusOf(mo['is_active']),
      ];
    }).toList();

    final poRows = s.partOperations.map((po) {
      final p = partById[po['part_id']];
      return [
        s.customerCodeById(p?['customer_id'] as String?),
        (p?['part_number'] ?? '').toString(),
        s.buNameById(po['business_unit_id'] as String?),
        s.operationCodeById(po['operation_id'] as String?),
        (po['sequence_no'] ?? 10).toString(),
        fmtDate(po['effective_from']),
        fmtDate(po['effective_until']),
        statusOf(po['is_active']),
      ];
    }).toList();

    final pomRows = s.partOperationMachines.map((pom) {
      final po = poById[pom['part_operation_id']];
      final p = po != null ? partById[po['part_id']] : null;
      return [
        s.customerCodeById(p?['customer_id'] as String?),
        (p?['part_number'] ?? '').toString(),
        s.buNameById(po?['business_unit_id'] as String?),
        s.operationCodeById(po?['operation_id'] as String?),
        s.machineNumberById(pom['machine_id'] as String?),
        statusOf(pom['is_active']),
      ];
    }).toList();

    final rateRows = s.pieceRates.map((r) {
      final po = poById[r['part_operation_id']];
      final p = po != null ? partById[po['part_id']] : null;
      return [
        s.customerCodeById(p?['customer_id'] as String?),
        (p?['part_number'] ?? '').toString(),
        s.buNameById(po?['business_unit_id'] as String?),
        s.operationCodeById(po?['operation_id'] as String?),
        (r['rate_per_piece'] ?? '').toString(),
        fmtDate(r['effective_from']),
        fmtDate(r['effective_until']),
        (r['revision_no'] ?? 1).toString(),
        (r['reason'] ?? '').toString(),
      ];
    }).toList();

    final grpRows = s.productionGroups.map((g) {
      final po = g['part_operation_id'] != null ? poById[g['part_operation_id']] : null;
      return [
        (g['group_code'] ?? '').toString(),
        (g['group_name'] ?? '').toString(),
        s.buNameById(g['business_unit_id'] as String?),
        po != null ? s.partNumberById(po['part_id'] as String?) : '',
        po != null ? s.operationCodeById(po['operation_id'] as String?) : '',
        '',
        '',
        statusOf(g['is_active']),
      ];
    }).toList();

    final grpMemRows = <List<String>>[];
    for (final g in s.productionGroups) {
      final revs = s.groupRevisions
          .where((r) => r['group_id'] == g['id'] && r['is_active'] == true)
          .toList()
        ..sort((a, b) => ((b['revision_no'] as num?) ?? 0)
            .compareTo((a['revision_no'] as num?) ?? 0));
      if (revs.isEmpty) continue;
      final mems = (revs.first['members'] as List?) ?? const [];
      for (final m in mems) {
        if (m is Map) {
          final bps = (m['percentage_bps'] as num?) ?? 0;
          grpMemRows.add([
            (g['group_code'] ?? '').toString(),
            (m['employee_code'] ?? '').toString(),
            (bps / 100.0).toStringAsFixed(bps % 100 == 0 ? 0 : 2),
            fmtDate(revs.first['effective_from']),
            fmtDate(revs.first['effective_until']),
            'Active',
          ]);
        }
      }
    }

    final shiftRows = s.shifts
        .map((sh) => [
              (sh['code'] ?? '').toString(),
              (sh['name'] ?? '').toString(),
              sh['code'] == 'NIGHT' ? '08:00 PM' : '08:00 AM',
              sh['code'] == 'NIGHT' ? '08:00 AM' : '08:00 PM',
              statusOf(sh['is_active']),
            ])
        .toList();

    final instRows = s.measuringInstruments
        .map((i) => [
              (i['code'] ?? '').toString(),
              (i['name'] ?? '').toString(),
              (i['instrument_type'] ?? '').toString(),
              (i['measuring_range'] ?? '').toString(),
              (i['least_count'] ?? '').toString(),
              (i['unit'] ?? '').toString(),
              fmtDate(i['calibration_due_date']),
              statusOf(i['is_active']),
            ])
        .toList();

    final rejRows = s.rejectionReasons
        .map((r) => [
              (r['code'] ?? '').toString(),
              (r['reason_text'] ?? '').toString(),
              s.buNameById(r['business_unit_id'] as String?),
              s.operationCodeById(r['operation_id'] as String?),
              statusOf(r['is_active']),
            ])
        .toList();

    final rwRows = s.reworkReasons
        .map((r) => [
              (r['code'] ?? '').toString(),
              (r['reason_text'] ?? '').toString(),
              s.buNameById(r['business_unit_id'] as String?),
              s.operationCodeById(r['operation_id'] as String?),
              statusOf(r['is_active']),
            ])
        .toList();

    final drgRows = s.engineeringDocuments
        .where((d) => d['doc_type'] == 'drawing')
        .map((d) => [
              s.customerCodeById(d['customer_id'] as String?),
              s.partNumberById(d['part_id'] as String?),
              (d['drawing_number'] ?? '').toString(),
              (d['revision_code'] ?? 'R01').toString(),
              s.operationCodeById(d['operation_id'] as String?),
              (d['original_filename'] ?? d['storage_path'] ?? '').toString(),
              (d['sheet_number'] ?? 1).toString(),
              fmtDate(d['effective_from']),
              statusOf(d['is_active']),
            ])
        .toList();

    final sopRows = s.engineeringDocuments
        .where((d) => d['doc_type'] == 'sop')
        .map((d) => [
              (d['doc_code'] ?? '').toString(),
              (d['title'] ?? '').toString(),
              s.customerCodeById(d['customer_id'] as String?),
              s.partNumberById(d['part_id'] as String?),
              s.operationCodeById(d['operation_id'] as String?),
              (d['revision_code'] ?? 'R01').toString(),
              (d['original_filename'] ?? d['storage_path'] ?? '').toString(),
              fmtDate(d['effective_from']),
              statusOf(d['is_active']),
            ])
        .toList();

    final revById = {for (final r in s.inspectionTemplateRevisions) r['id']: r};
    final tmplById = {for (final t in s.inspectionTemplates) t['id']: t};
    final tmplRows = s.inspectionTemplates.map((t) {
      final po = poById[t['part_operation_id']];
      final p = po != null ? partById[po['part_id']] : null;
      final rev = s.inspectionTemplateRevisions
          .where((r) => r['template_id'] == t['id'])
          .firstOrNull;
      return [
        (t['template_code'] ?? '').toString(),
        (t['title'] ?? '').toString(),
        (rev?['revision_no'] ?? 1).toString(),
        s.customerCodeById(p?['customer_id'] as String?),
        (p?['part_number'] ?? '').toString(),
        s.buNameById(po?['business_unit_id'] as String?),
        po != null ? s.operationCodeById(po['operation_id'] as String?) : '',
        (p?['drawing_number'] ?? '').toString(),
        (rev?['drawing_revision'] ?? p?['current_revision'] ?? 'R01').toString(),
        fmtDate(rev?['effective_from']),
        (rev?['status'] ?? 'published').toString() == 'draft' ? 'Draft' : 'Published',
      ];
    }).toList();

    final paramRows = s.inspectionParameters.map((pm) {
      final rev = revById[pm['template_revision_id']];
      final t = rev != null ? tmplById[rev['template_id']] : null;
      return [
        (t?['template_code'] ?? '').toString(),
        (rev?['revision_no'] ?? 1).toString(),
        (pm['sequence_no'] ?? 10).toString(),
        (pm['param_no'] ?? '').toString(),
        (pm['balloon_no'] ?? '').toString(),
        (pm['param_name'] ?? '').toString(),
        (pm['observation_type'] ?? 'numeric').toString(),
        (pm['nominal_value'] ?? '').toString(),
        (pm['lower_tolerance'] ?? '').toString(),
        (pm['upper_tolerance'] ?? '').toString(),
        (pm['min_limit'] ?? '').toString(),
        (pm['max_limit'] ?? '').toString(),
        (pm['unit'] ?? '').toString(),
        (pm['decimal_precision'] ?? 2).toString(),
        s.instrumentCodeById(pm['instrument_id'] as String?),
        pm['is_ctq'] == true ? 'Yes' : 'No',
        pm['is_mandatory'] == false ? 'No' : 'Yes',
        (pm['inspection_method'] ?? '').toString(),
        (pm['drawing_filename'] ?? '').toString(),
        (pm['drawing_page'] ?? 1).toString(),
      ];
    }).toList();

    return _assemble27Sheets(
      overrides: {
        '01_Business_Units': buRows,
        '02_Employees': empRows,
        '03_Employee_BU_Mapping': empBuRows,
        '04_Contractors': contractorRows,
        '05_Customers': customerRows,
        '06_Parts': partRows,
        '07_Operations': opRows,
        '08_Machines': machRows,
        '09_Machine_Operations': machOpRows,
        '10_Part_Operations': poRows,
        '11_Part_Machine_Mapping': pomRows,
        '12_Piece_Rates': rateRows,
        '13_Production_Groups': grpRows,
        '14_Group_Members': grpMemRows,
        '15_Shifts': shiftRows,
        '16_FPI_Templates': tmplRows,
        '17_FPI_Parameters': paramRows,
        '18_Measuring_Instruments': instRows,
        '19_Rejection_Reasons': rejRows,
        '20_Rework_Reasons': rwRows,
        '21_Drawings': drgRows,
        '22_SOP_Documents': sopRows,
      },
      blankInputRows: 10,
    );
  }

  /// Build an individual blank template for a single master worksheet.
  static Uint8List buildSingleTemplate(String sheetName) {
    final spec = specByName(sheetName);
    if (spec == null) return buildBlankWorkbook();
    return XlsxEngine.buildWorkbook([
      ExcelSheetData(
        name: spec.name,
        columns: spec.columns,
        bannerTitle: spec.title,
        bannerSubtitle: '${spec.subtitle} (Workbook Version $kMasterWorkbookVersion)',
        blankInputRows: 40,
      ),
    ]);
  }

  /// Build annotated downloadable Excel Error Report.
  static Uint8List buildErrorReport(
    List<({String sheet, int row, String column, String value, String error, String fix})> errors,
  ) {
    return XlsxEngine.buildWorkbook([
      ExcelSheetData(
        name: 'Validation_Errors',
        bannerTitle: 'VMI ProTrack — Master Workbook Validation Error Report',
        bannerSubtitle: '${errors.length} issue(s) found. Correct the listed cells and re-upload.',
        blankInputRows: 0,
        columns: const [
          ExcelColumnSpec(header: 'Worksheet', key: 'sheet', width: 24),
          ExcelColumnSpec(header: 'Excel Row', key: 'row', width: 12, isNumeric: true),
          ExcelColumnSpec(header: 'Column', key: 'column', width: 22),
          ExcelColumnSpec(header: 'Submitted Value', key: 'value', width: 24),
          ExcelColumnSpec(header: 'Error Description', key: 'error', width: 42),
          ExcelColumnSpec(header: 'Recommended Correction', key: 'fix', width: 40),
        ],
        rows: errors
            .map((e) => [e.sheet, e.row.toString(), e.column, e.value, e.error, e.fix])
            .toList(),
      ),
    ]);
  }

  static Uint8List _assemble27Sheets({
    required Map<String, List<List<String>>> overrides,
    required int blankInputRows,
  }) {
    final sheets = <ExcelSheetData>[];

    // 00_Instructions (with clickable sheet hyperlinks!)
    final instrRows = <List<String>>[
      ['Workbook Version', 'Version $kMasterWorkbookVersion', 'Aligned with VMI ProTrack Stage 3 (Migration 012)'],
      ['Company', 'Vijaya Manohar Industries Pvt. Ltd.', 'Currency: INR | Timezone: Asia/Kolkata | Date: DD/MM/YYYY'],
      ['Colour Legend', 'YELLOW Cell = Mandatory Input', 'WHITE = Optional | GREY = Reference / System | NAVY = Header'],
      ['Security Rule', 'NO PINs / Passwords / UUIDs', 'Employee PINs are initialized securely inside the app after import'],
      ['Group Rule', 'Enter 50 for 50% (NOT 0.50)', 'Every Production Group must total EXACTLY 100.00%'],
      ['BU Safety', 'Excel never auto-activates BUs', 'Only Plant Head can activate inactive units in Business Unit Settings'],
      ['---', 'WORKSHEET INDEX (Click to Jump)', '---'],
      for (final s in dataSheets) [s.name, 'Open ${s.name}', s.purpose],
      ['25_Validation_Lists', 'Open 25_Validation_Lists', 'Dropdown reference values'],
      ['26_Field_Dictionary', 'Open 26_Field_Dictionary', 'Complete field dictionary'],
    ];
    final links = <String, String>{};
    for (var i = 0; i < dataSheets.length; i++) {
      links['B${11 + i}'] = dataSheets[i].name;
    }
    links['B${11 + dataSheets.length}'] = '25_Validation_Lists';
    links['B${12 + dataSheets.length}'] = '26_Field_Dictionary';

    sheets.add(
      ExcelSheetData(
        name: '00_Instructions',
        bannerTitle: 'Vijaya Manohar Industries Pvt. Ltd. — VMI ProTrack',
        bannerSubtitle: 'Centralized Master Data Configuration Workbook • Version $kMasterWorkbookVersion • ZERO Macros',
        blankInputRows: 0,
        hyperlinksByCell: links,
        columns: const [
          ExcelColumnSpec(header: 'Item / Worksheet', key: 'item', kind: ExcelColKind.systemRef, width: 28),
          ExcelColumnSpec(header: 'Link / Value', key: 'val', width: 32),
          ExcelColumnSpec(header: 'Notes / Purpose', key: 'notes', kind: ExcelColKind.systemRef, width: 56),
        ],
        rows: instrRows,
      ),
    );

    // 01..24 Data Worksheets
    for (final spec in dataSheets) {
      sheets.add(
        ExcelSheetData(
          name: spec.name,
          bannerTitle: spec.title,
          bannerSubtitle: spec.subtitle,
          columns: spec.columns,
          rows: overrides[spec.name] ?? const [],
          blankInputRows: blankInputRows,
        ),
      );
    }

    // 25_Validation_Lists
    sheets.add(
      const ExcelSheetData(
        name: '25_Validation_Lists',
        bannerTitle: 'Dropdown Validation Reference Lists',
        bannerSubtitle: 'System reference sheet — do not remove.',
        blankInputRows: 0,
        columns: [
          ExcelColumnSpec(header: 'Status', key: 'status', kind: ExcelColKind.systemRef, width: 16),
          ExcelColumnSpec(header: 'Employment', key: 'emp', kind: ExcelColKind.systemRef, width: 16),
          ExcelColumnSpec(header: 'Yes / No', key: 'yn', kind: ExcelColKind.systemRef, width: 14),
          ExcelColumnSpec(header: 'Inspection Type', key: 'it', kind: ExcelColKind.systemRef, width: 18),
          ExcelColumnSpec(header: 'Units', key: 'u', kind: ExcelColKind.systemRef, width: 14),
          ExcelColumnSpec(header: 'Business Units', key: 'bu', kind: ExcelColKind.systemRef, width: 28),
        ],
        rows: [
          ['Active', 'Direct', 'Yes', 'numeric', 'mm', 'Cutting Business Unit'],
          ['Inactive', 'Contract', 'No', 'ok_ng', 'cm', 'Fabrication Business Unit'],
          ['', '', '', 'yes_no', 'deg', 'Bending Business Unit'],
          ['', '', '', 'visual', 'Ra', 'Powder Business Unit'],
          ['', '', '', 'text', 'HRC', 'Machining Business Unit'],
        ],
      ),
    );

    // 26_Field_Dictionary
    final dictRows = <List<String>>[
      for (final s in dataSheets)
        for (final c in s.columns)
          [
            s.name,
            c.header,
            c.description.isNotEmpty ? c.description : s.purpose,
            switch (c.kind) {
              ExcelColKind.mandatory => 'Mandatory',
              ExcelColKind.conditional => 'Conditional',
              ExcelColKind.systemRef => 'Reference',
              ExcelColKind.optional => 'Optional',
            },
            c.format,
            c.example,
            c.refSheet,
            c.validation,
          ],
    ];
    sheets.add(
      ExcelSheetData(
        name: '26_Field_Dictionary',
        bannerTitle: 'VMI ProTrack — Complete Field Dictionary (v$kMasterWorkbookVersion)',
        bannerSubtitle: 'Total ${dictRows.length} configured fields across ${dataSheets.length} data worksheets.',
        blankInputRows: 0,
        columns: const [
          ExcelColumnSpec(header: 'Worksheet', key: 'sheet', kind: ExcelColKind.systemRef, width: 24),
          ExcelColumnSpec(header: 'Column Name', key: 'col', kind: ExcelColKind.systemRef, width: 24),
          ExcelColumnSpec(header: 'Description', key: 'desc', kind: ExcelColKind.systemRef, width: 34),
          ExcelColumnSpec(header: 'Required', key: 'req', kind: ExcelColKind.systemRef, width: 14),
          ExcelColumnSpec(header: 'Format', key: 'fmt', kind: ExcelColKind.systemRef, width: 16),
          ExcelColumnSpec(header: 'Example', key: 'ex', kind: ExcelColKind.systemRef, width: 22),
          ExcelColumnSpec(header: 'Ref Sheet', key: 'ref', kind: ExcelColKind.systemRef, width: 22),
          ExcelColumnSpec(header: 'Validation', key: 'val', kind: ExcelColKind.systemRef, width: 28),
        ],
        rows: dictRows,
      ),
    );

    return XlsxEngine.buildWorkbook(sheets);
  }
}
