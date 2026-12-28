# VMIPL ProTrack — Master Workbook Field Dictionary (Workbook v1.0)

**Company:** Vijaya Manohar Industries Pvt. Ltd.  
**Workbook Filename:** `VMIPL_ProTrack_Master_Data.xlsx`  
**Sample Filename:** `VMIPL_ProTrack_Master_Data_Sample.xlsx`  
**Workbook Version:** `1.0` (aligned with Migration `012`)  
**Timezone:** `Asia/Kolkata` | **Currency:** `INR` (₹) | **Date Format:** `DD/MM/YYYY` | **Time Format:** `12-hour AM/PM`

> **Security Policy:** This workbook contains **zero** database UUIDs, primary keys, employee PINs, management passwords, session tokens, API keys, service-role keys, device secrets, or audit timestamps. All relationships are resolved automatically from company-level identifiers (codes/names). Macros (VBA) are never used or executed.

## Worksheet Index (27 Worksheets)

| # | Worksheet Name | Purpose | Pre-populated in Blank |
|---|----------------|---------|------------------------|
| 00 | `00_Instructions` | Index, legend (Navy/Yellow/White/Grey), format rules, clickable sheet links | Yes |
| 01 | `01_Business_Units` | Exact 5 company Business Units (never auto-activated via Excel) | 5 approved BUs |
| 02 | `02_Employees` | Employee master (TEXT leading-zero codes, zero PINs) | Blank |
| 03 | `03_Employee_BU_Mapping` | Multi-BU effective-dated employee authorizations | Blank |
| 04 | `04_Contractors` | Contractor master | Blank |
| 05 | `05_Customers` | Customer master | Blank |
| 06 | `06_Parts` | Component master with drawing no & revision | Blank |
| 07 | `07_Operations` | Operation definitions per Business Unit | Blank |
| 08 | `08_Machines` | Machine definitions per Business Unit | Blank |
| 09 | `09_Machine_Operations` | Eligible operations per machine | Blank |
| 10 | `10_Part_Operations` | Part-wise routing & operation sequence | Blank |
| 11 | `11_Part_Machine_Mapping` | Part-operation eligible machine restriction | Blank |
| 12 | `12_Piece_Rates` | Effective-dated `PER NOS` rates (exact INR decimals) | Blank |
| 13 | `13_Production_Groups` | Group headers | Blank |
| 14 | `14_Group_Members` | Member shares totaling exactly `100.00%` | Blank |
| 15 | `15_Shifts` | Shift schedule (`DAY` 08:00 AM–08:00 PM, `NIGHT` 08:00 PM–08:00 AM) | 2 shifts |
| 16 | `16_FPI_Templates` | First Piece Inspection template headers | Blank |
| 17 | `17_FPI_Parameters` | Dimensional/attribute parameters, tolerances, balloons, CTQ | Blank |
| 18 | `18_Measuring_Instruments` | Measuring gauges/instruments & calibration due dates | Blank |
| 19 | `19_Rejection_Reasons` | Scrap/rejection reason codes | Blank |
| 20 | `20_Rework_Reasons` | Zero-rate rework reason codes | Blank |
| 21 | `21_Drawings` | Engineering drawing metadata (companion ZIP holds files) | Blank |
| 22 | `22_SOP_Documents` | SOP PDF metadata (companion ZIP holds files) | Blank |
| 23 | `23_Management_Users` | Proposed management accounts (staged for Plant Head review) | Blank |
| 24 | `24_Supervisor_Mapping` | Proposed BU supervisor assignments (staged for review) | Blank |
| 25 | `25_Validation_Lists` | Dropdown source lists (Active/Inactive, Direct/Contract, Yes/No, Units, etc.) | Yes |
| 26 | `26_Field_Dictionary` | Full embedded machine-readable dictionary of every field | Yes |

## Detailed Field Specification

### `01_Business_Units`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| BU Code | O | Text | `MACH` | — | Optional; never invented permanently |
| BU Name | M | Text | `Machining Business Unit` | — | Must match exact approved BU name |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Import never auto-activates inactive BUs |
| Remarks | O | Text | `Phase 1 active unit` | — | Free text |

### `02_Employees`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Employee Code | M | Text (`@`) | `0001` | — | Unique; preserves leading zeros |
| Employee Name | M | Text | `Ramesh Kulkarni` | — | Non-empty |
| Employment Category | O | Text | `Skilled` | — | Free text |
| Direct or Contract | M | Dropdown | `Direct` / `Contract` | `25_Validation_Lists` | Required |
| Contractor Code | C | Text | `CTR-01` | `04_Contractors` | Mandatory if Contract; blank if Direct |
| Designation | O | Text | `CNC Operator` | — | Free text |
| Default BU | M | Dropdown | `Machining Business Unit` | `01_Business_Units` | Must exist |
| Joining Date | O | Date `DD/MM/YYYY` | `15/06/2024` | — | Valid date if provided |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | New employees enter PIN Setup Pending |

### `03_Employee_BU_Mapping`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Employee Code | M | Text | `0001` | `02_Employees` | Must exist |
| Business Unit | M | Dropdown | `Machining Business Unit` | `01_Business_Units` | Must exist |
| Effective From | O | Date `DD/MM/YYYY` | `01/01/2026` | — | Defaults to today IST |
| Effective Until | O | Date `DD/MM/YYYY` | — | — | `>= Effective From` if set |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Active/Inactive |

### `04_Contractors`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Contractor Code | M | Text | `CTR-01` | — | Unique |
| Contractor Name | M | Text | `Om Sai Engineering Services` | — | Non-empty |
| Contact Person | O | Text | `S. Deshmukh` | — | Optional |
| Contact Number | O | Text | `9800012345` | — | Text |
| Email | O | Text | `ops@example.invalid` | — | Optional |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Required |

### `05_Customers`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Customer Code | M | Text | `CUST-01` | — | Unique |
| Customer Name | M | Text | `Bharat Precision Systems` | — | Non-empty; warns on near-duplicate names |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Required |

### `06_Parts`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Customer Code | M | Text | `CUST-01` | `05_Customers` | Must exist |
| Part Number | M | Text (`@`) | `70008731AA` | — | Unique; leading zeros preserved |
| Part Name | M | Text | `Spindle Housing Flange` | — | Non-empty |
| Description | O | Text | `Forged EN24 flange` | — | Optional |
| Drawing Number | O | Text | `DRG-70008731` | — | Optional |
| Drawing Revision | O | Text | `R01` | — | Defaults to `R01` |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Required |

### `07_Operations`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| BU | M | Dropdown | `Machining Business Unit` | `01_Business_Units` | Must exist |
| Operation Code | M | Text | `OP-10` | — | Unique per BU |
| Operation Name | M | Text | `CNC Rough Turning` | — | Non-empty |
| Description | O | Text | `OD & face roughing` | — | Optional |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Required |

### `08_Machines`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| BU | M | Dropdown | `Machining Business Unit` | `01_Business_Units` | Must exist |
| Machine Code | M | Text | `CNC-01` | — | Unique |
| Machine Name | M | Text | `CNC Lathe 01` | — | Non-empty |
| Machine Type | O | Text | `CNC Turning Center` | — | Optional |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Required |

### `09_Machine_Operations`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Machine Code | M | Text | `CNC-01` | `08_Machines` | Must exist |
| Operation Code | M | Text | `OP-10` | `07_Operations` | Must exist in BU |
| BU | M | Dropdown | `Machining Business Unit` | `01_Business_Units` | Must match machine/op BU |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Required |

### `10_Part_Operations`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Customer Code | M | Text | `CUST-01` | `05_Customers` | Must exist |
| Part Number | M | Text | `70008731AA` | `06_Parts` | Must exist |
| BU | M | Dropdown | `Machining Business Unit` | `01_Business_Units` | Must exist |
| Operation Code | M | Text | `OP-10` | `07_Operations` | Must exist in BU |
| Operation Sequence | M | Integer | `10` | — | `> 0` |
| Effective From | O | Date `DD/MM/YYYY` | `01/12/2026` | — | Optional |
| Effective Until | O | Date `DD/MM/YYYY` | — | — | `>= Effective From` |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Required |

### `11_Part_Machine_Mapping`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Customer Code | M | Text | `CUST-01` | `05_Customers` | Must exist |
| Part Number | M | Text | `70008731AA` | `06_Parts` | Must exist |
| BU | M | Dropdown | `Machining Business Unit` | `01_Business_Units` | Must exist |
| Operation Code | M | Text | `OP-10` | `07_Operations` | Part-Op must exist |
| Machine Code | M | Text | `CNC-01` | `08_Machines` | Must exist |
| Status | M | Dropdown | `Active` / `Inactive` | `25_Validation_Lists` | Required |

### `12_Piece_Rates`
| Column | M/O | Format | Example | Ref Sheet | Validation |
|---|---|---|---|---|---|
| Customer Code | M | Text | `CUST-01` | `05_Customers` | Must exist |
| Part Number | M | Text | `70008731AA` | `06_Parts` | Must exist |
| BU | M | Dropdown | `Machining Business Unit` | `01_Business_Units` | Must exist |
| Operation Code | M | Text | `OP-10` | `07_Operations` | Part-Op must exist |
| Rate Per Nos | M | Decimal `#,##0.0000` | `4.50` | — | Strictly `> 0`; `PER NOS` only |
| Effective From | M | Date `DD/MM/YYYY` | `01/12/2026` | — | No overlapping date ranges |
| Effective Until | O | Date `DD/MM/YYYY` | — | — | `>= Effective From` |
| Revision | O | Integer | `1` | — | Auto-incremented if omitted |
| Revision Reason | M | Text | `Initial approved rate` | — | Required for audit |

### `13_Production_Groups` & `14_Group_Members`
- `13_Production_Groups`: `Group Code` (M, unique), `Group Name` (M), `BU` (M), `Applicable Part` (O), `Applicable Operation` (O), `Effective From` (O), `Effective Until` (O), `Status` (M).
- `14_Group_Members`: `Group Code` (M, ref `13`), `Employee Code` (M, ref `02`), `Percentage` (M, decimal `0.01..100.00` — **enter `50` for 50%**, total per group must equal **exactly `100`**!), `Effective From` (O), `Effective Until` (O), `Status` (M).

### `15_Shifts`
- `Shift Code` (`DAY`/`NIGHT`), `Shift Name`, `Start Time` (`08:00 AM` / `08:00 PM`), `End Time` (`08:00 PM` / `08:00 AM`), `Status`.

### `16_FPI_Templates` & `17_FPI_Parameters`
- `16_FPI_Templates`: `Template Code` (M), `Template Name` (M), `Revision` (M), `Customer Code` (M), `Part Number` (M), `BU` (M), `Operation Code` (M), `Drawing Number` (O), `Drawing Revision` (O), `Effective Date` (O), `Status` (`Draft`/`Published`).
- `17_FPI_Parameters`: `Template Code` (M), `Template Revision` (M), `Parameter Sequence` (M), `Parameter Code` (M), `Balloon Number` (O), `Parameter Name` (M), `Inspection Type` (`numeric`/`ok_ng`/`yes_no`/`visual`/`text`), `Nominal Dimension` (C), `Lower Tolerance` (C), `Upper Tolerance` (C), `Minimum Limit` (C), `Maximum Limit` (C), `Unit` (O), `Decimal Precision` (O, 0–4), `Instrument Code` (O), `CTQ` (`Yes`/`No`), `Mandatory` (`Yes`/`No`), `Inspection Instructions` (O), `Drawing Filename` (O), `Drawing Page` (O, default `1`).

### `18_Measuring_Instruments`, `19_Rejection_Reasons`, `20_Rework_Reasons`
- `18_Measuring_Instruments`: `Instrument Code` (M, unique), `Instrument Name` (M), `Instrument Type` (O), `Measuring Range` (O), `Least Count` (O), `Unit` (O), `Calibration Due Date` (O), `Status` (M).
- `19_Rejection_Reasons` & `20_Rework_Reasons`: `Reason Code` (M, unique), `Reason Description` (M), `BU` (O), `Applicable Operation` (O), `Status` (M).

### `21_Drawings` & `22_SOP_Documents`
- `21_Drawings`: `Customer Code` (M), `Part Number` (M), `Drawing Number` (M), `Drawing Revision` (M), `Operation Code` (O), `Drawing Filename` (M — e.g. `70008731AA_R01.png`, matched by ZIP upload), `Sheet Number` (O, default `1`), `Effective Date` (O), `Status` (M).
- `22_SOP_Documents`: `Document Code` (M), `Document Name` (M), `Customer Code` (O), `Part Number` (O), `Operation Code` (O), `Revision` (M), `Filename` (M — PDF), `Effective Date` (O), `Status` (M).

### `23_Management_Users` & `24_Supervisor_Mapping` (Staged Review Only — Zero Auto Privilege Escalation)
- `23_Management_Users`: `Name` (M), `Email` (M), `Designation` (M), `Proposed Role` (M), `Proposed Business Unit` (O), `Status` (M).
- `24_Supervisor_Mapping`: `Management Email` (M), `Business Unit` (M), `Supervisor Role` (M), `Effective From` (O), `Effective Until` (O), `Status` (M).

## Formula & Security Protections
- Formula-leading cells (`=`, `+`, `-`, `@`, tab, CR) are sanitized with a leading apostrophe (`'`) on **export** to prevent spreadsheet formula injection.
- On **import**, Excel formulas and VBA macros are never executed; formula-only cells without explicit values trigger a validation error.
- Leading-zero identifiers (`0001`, `0070`, `70008731AA`) are explicitly stored as Excel string/text (`t="inlineStr"` / `numFmt="@"`).
