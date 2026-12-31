import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/data/demo/demo_seed.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';
import 'package:vmipl_protrack/domain/rules/business_rules.dart';

void main() {
  group('Piece-Rate Earnings Rules', () {
    test('TEST 01: 100 pieces x INR 5 = INR 500', () {
      final paise = BusinessRules.calculatePieceRateEarningsPaise(
        totalOriginalQty: 100,
        ratePerPiecePaise: 500,
      );
      expect(paise, 50000);
    });

    test('TEST 02: 100 pieces incl. 10 rejected x INR 5 = INR 500', () {
      final accepted = BusinessRules.calculateAcceptedQty(
        totalQty: 100,
        rejectedQty: 10,
        reworkQty: 0,
      );
      final paise = BusinessRules.calculatePieceRateEarningsPaise(
        totalOriginalQty: 100,
        ratePerPiecePaise: 500,
      );
      expect(accepted, 90);
      expect(paise, 50000);
    });

    test('TEST 03: 100 original x INR 5 + 20 rework = INR 500 total', () {
      final paise = BusinessRules.calculatePieceRateEarningsPaise(
        totalOriginalQty: 100,
        ratePerPiecePaise: 500,
        reworkQty: 20,
      );
      expect(paise, 50000);
    });

    test('TEST 36: rejection + rework cannot exceed total production', () {
      final err = BusinessRules.validateQuantities(
        totalQty: 100,
        rejectedQty: 70,
        reworkQty: 40,
      );
      expect(err, isNotNull);
    });

    test('Zero part count submission is allowed with 0 rej/rework', () {
      expect(
        BusinessRules.validateQuantities(
          totalQty: 0,
          rejectedQty: 0,
          reworkQty: 0,
        ),
        isNull,
      );
      expect(
        BusinessRules.calculateAcceptedQty(
          totalQty: 0,
          rejectedQty: 0,
          reworkQty: 0,
        ),
        0,
      );
      expect(
        BusinessRules.calculatePieceRateEarningsPaise(
          totalOriginalQty: 0,
          ratePerPiecePaise: 500,
        ),
        0,
      );
      expect(
        BusinessRules.validateQuantities(
          totalQty: 0,
          rejectedQty: 1,
          reworkQty: 0,
        ),
        isNotNull,
      );
    });
  });

  group('Group Production Distribution Rules', () {
    test('TEST 04: 500 x INR 12 = 6000 (50/30/20% -> 3000/1800/1200)', () {
      final totalPaise = BusinessRules.calculatePieceRateEarningsPaise(
        totalOriginalQty: 500,
        ratePerPiecePaise: 1200,
      );
      final members = const [
        GroupMemberAllocation(
            employeeId: 'a',
            employeeCode: '00101',
            employeeName: 'A',
            percentageBps: 5000),
        GroupMemberAllocation(
            employeeId: 'b',
            employeeCode: '00102',
            employeeName: 'B',
            percentageBps: 3000),
        GroupMemberAllocation(
            employeeId: 'c',
            employeeCode: '00103',
            employeeName: 'C',
            percentageBps: 2000),
      ];
      final shares = BusinessRules.distributeGroupEarningsPaise(
        totalEarningsPaise: totalPaise,
        members: members,
      );
      expect(shares['a'], 300000);
      expect(shares['b'], 180000);
      expect(shares['c'], 120000);
    });

    test('TEST 05: reject group distribution totalling 95%', () {
      final members = const [
        GroupMemberAllocation(
            employeeId: 'a',
            employeeCode: '00101',
            employeeName: 'A',
            percentageBps: 5000),
        GroupMemberAllocation(
            employeeId: 'b',
            employeeCode: '00102',
            employeeName: 'B',
            percentageBps: 4500),
      ];
      expect(BusinessRules.validateGroupDistribution(members), isNotNull);
    });

    test('TEST 06: reject group distribution totalling 105%', () {
      final members = const [
        GroupMemberAllocation(
            employeeId: 'a',
            employeeCode: '00101',
            employeeName: 'A',
            percentageBps: 6000),
        GroupMemberAllocation(
            employeeId: 'b',
            employeeCode: '00102',
            employeeName: 'B',
            percentageBps: 4500),
      ];
      expect(BusinessRules.validateGroupDistribution(members), isNotNull);
    });

    test('TEST 07: fractional paise rounding reconciles exactly to total', () {
      final members = const [
        GroupMemberAllocation(
            employeeId: 'a',
            employeeCode: '00101',
            employeeName: 'A',
            percentageBps: 3334),
        GroupMemberAllocation(
            employeeId: 'b',
            employeeCode: '00102',
            employeeName: 'B',
            percentageBps: 3333),
        GroupMemberAllocation(
            employeeId: 'c',
            employeeCode: '00103',
            employeeName: 'C',
            percentageBps: 3333),
      ];
      const total = 10001; // ₹100.01
      final shares = BusinessRules.distributeGroupEarningsPaise(
        totalEarningsPaise: total,
        members: members,
      );
      expect(shares.values.reduce((a, b) => a + b), total);
    });

    test('TEST 37: group members do not multiply physical production total', () {
      final now = DateTime(2026, 12, 22, 14, 0);
      final jobs = DemoSeed.jobs(now, DateTime(2026, 12, 22));
      final sum = jobs.fold<int>(0, (s, j) => s + j.totalQty);
      expect(BusinessRules.aggregatePhysicalProduction(jobs), sum);
    });
  });

  group('Tolerance, Shift, BU & Approval Gate Rules', () {
    test('TEST 11: exact lower tolerance boundary passes', () {
      expect(
        BusinessRules.evaluateNumericTolerance(
          nominal: 55.10,
          lowerTolerance: -0.10,
          upperTolerance: 0.10,
          actual: 55.00,
        ),
        isTrue,
      );
    });

    test('TEST 12: exact upper tolerance boundary passes', () {
      expect(
        BusinessRules.evaluateNumericTolerance(
          nominal: 55.10,
          lowerTolerance: -0.10,
          upperTolerance: 0.10,
          actual: 55.20,
        ),
        isTrue,
      );
    });

    test('TEST 13: out-of-tolerance observation returns NG', () {
      expect(
        BusinessRules.evaluateNumericTolerance(
          nominal: 55.10,
          lowerTolerance: -0.10,
          upperTolerance: 0.10,
          actual: 55.26,
        ),
        isFalse,
      );
    });

    test('TEST 17 & 18: both supervisor and quality approval required', () {
      expect(
        BusinessRules.canFinalizeEarnings(
          supervisorApproved: true,
          qualityCleared: false,
          hasQualityHold: false,
          hasValidRate: true,
          hasValidGroup: true,
          hasSyncConflict: false,
          isPeriodOpen: true,
        ),
        isFalse,
      );
      expect(
        BusinessRules.canFinalizeEarnings(
          supervisorApproved: false,
          qualityCleared: true,
          hasQualityHold: false,
          hasValidRate: true,
          hasValidGroup: true,
          hasSyncConflict: false,
          isPeriodOpen: true,
        ),
        isFalse,
      );
      expect(
        BusinessRules.canFinalizeEarnings(
          supervisorApproved: true,
          qualityCleared: true,
          hasQualityHold: false,
          hasValidRate: true,
          hasValidGroup: true,
          hasSyncConflict: false,
          isPeriodOpen: true,
        ),
        isTrue,
      );
    });

    test('TEST 25: night shift crossing midnight retains shift-start date', () {
      // 23 Dec 2026 02:15 AM IST == 22 Dec 2026 20:45 UTC
      final instant = DateTime.utc(2026, 12, 22, 20, 45);
      final res = BusinessRules.resolveIstShift(instant);
      expect(res.shift, ShiftType.night);
      expect(res.operationalDate, DateTime(2026, 12, 22));
    });

    test('TEST 26: inactive business unit cannot start a new job', () {
      final bus = DemoSeed.businessUnits();
      final cutting = bus.firstWhere((b) => b.name == 'Cutting Business Unit');
      final machining =
          bus.firstWhere((b) => b.name == 'Machining Business Unit');
      expect(BusinessRules.canStartJobOnBusinessUnit(cutting), isFalse);
      expect(BusinessRules.canStartJobOnBusinessUnit(machining), isTrue);
    });
  });
}
