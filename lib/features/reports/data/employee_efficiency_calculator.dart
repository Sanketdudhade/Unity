import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';

/// Stage-level execution record with resolved parent order metadata and timing metrics.
class StageEfficiencyEntry {
  final OrderProcessModel stage;
  final String orderNumber;
  final String productName;
  final String productionType; // 'CUTTING' or 'NON_CUTTING'
  final Duration? duration;
  final int expectedHours;
  final double? efficiencyPercent;
  final bool? isOnTime;

  const StageEfficiencyEntry({
    required this.stage,
    required this.orderNumber,
    required this.productName,
    required this.productionType,
    this.duration,
    this.expectedHours = 0,
    this.efficiencyPercent,
    this.isOnTime,
  });
}

/// Aggregated performance for a single stage type (e.g. VMC, M&G) to identify an employee's strengths.
class StageStrengthStat {
  final String stageName;
  final int completedCount;
  final int timedCount;
  final Duration averageDuration;
  final int expectedHours;
  final double? efficiencyPercent;
  final int onTimeCount;

  const StageStrengthStat({
    required this.stageName,
    required this.completedCount,
    required this.timedCount,
    required this.averageDuration,
    this.expectedHours = 0,
    this.efficiencyPercent,
    this.onTimeCount = 0,
  });

  double get strengthScore {
    final effFactor = (efficiencyPercent ?? 100.0) / 100.0;
    return completedCount * effFactor;
  }
}

/// Aggregated efficiency and stage strength evaluation for a single employee.
class EmployeeEfficiencySummary {
  final AppUserModel employee;
  final int completedStagesCount;
  final int cuttingCompletedCount;
  final int nonCuttingCompletedCount;
  final int inProgressCount;
  final int reworkCount;
  final int timedStagesCount;
  final Duration totalWorkDuration;
  final Duration? averageStageDuration;
  final double? overallEfficiencyPercent;
  final double? onTimeRatePercent;
  final List<StageStrengthStat> strengths;
  final List<StageEfficiencyEntry> stageLogs;

  const EmployeeEfficiencySummary({
    required this.employee,
    required this.completedStagesCount,
    required this.cuttingCompletedCount,
    required this.nonCuttingCompletedCount,
    required this.inProgressCount,
    required this.reworkCount,
    required this.timedStagesCount,
    required this.totalWorkDuration,
    this.averageStageDuration,
    this.overallEfficiencyPercent,
    this.onTimeRatePercent,
    this.strengths = const [],
    this.stageLogs = const [],
  });

  StageStrengthStat? get topStrength => strengths.isNotEmpty ? strengths.first : null;
}

/// Pure calculator computing employee stage efficiency and strengths from snapshotted stages.
class EmployeeEfficiencyCalculator {
  EmployeeEfficiencyCalculator._();

  static List<EmployeeEfficiencySummary> evaluate({
    required List<AppUserModel> employees,
    required List<OrderProcessModel> stages,
    required List<ProductionOrder> orders,
    String workflowFilter = 'ALL',
  }) {
    final orderById = <String, ProductionOrder>{};
    final orderByNum = <String, ProductionOrder>{};
    for (final order in orders) {
      if (order.id.isNotEmpty) orderById[order.id] = order;
      if (order.orderNumber.isNotEmpty) orderByNum[order.orderNumber] = order;
    }

    final normalizedFilter = workflowFilter.toUpperCase();
    final byUid = <String, List<StageEfficiencyEntry>>{};
    final byNameLower = <String, List<StageEfficiencyEntry>>{};

    for (final stage in stages) {
      final order = orderById[stage.orderId] ?? orderByNum[stage.orderId];
      final prodType = (order?.productionType ??
              (stage.templateStepId.startsWith('ncut_')
                  ? ProductionWorkflows.nonCutting
                  : ProductionWorkflows.cutting))
          .toUpperCase();

      if (normalizedFilter != 'ALL' && prodType != normalizedFilter) {
        continue;
      }

      final duration = stage.workDuration;
      final expectedHours = stage.resolvedExpectedDurationHours;
      double? effPct;
      bool? onTime;

      if (duration != null && expectedHours > 0) {
        final expectedSeconds = expectedHours * 3600;
        if (duration.inSeconds < 60) {
          effPct = 200.0;
        } else {
          effPct = ((expectedSeconds / duration.inSeconds) * 100.0).clamp(1.0, 200.0);
        }
        onTime = duration.inSeconds <= expectedSeconds;
      }

      final entry = StageEfficiencyEntry(
        stage: stage,
        orderNumber: order?.orderNumber ?? (stage.orderId.isNotEmpty ? stage.orderId : 'WO'),
        productName: order?.productName ?? '',
        productionType: prodType,
        duration: duration,
        expectedHours: expectedHours,
        efficiencyPercent: effPct,
        isOnTime: onTime,
      );

      final uid = stage.accountableWorkerUid;
      final nameLower = stage.accountableWorkerName.toLowerCase();

      if (uid.isNotEmpty) {
        byUid.putIfAbsent(uid, () => []).add(entry);
      } else if (nameLower.isNotEmpty && nameLower != 'unassigned') {
        byNameLower.putIfAbsent(nameLower, () => []).add(entry);
      }
    }

    return employees.map((emp) {
      final entries = <StageEfficiencyEntry>[
        ...?byUid[emp.uid.trim()],
        ...?byNameLower[emp.fullName.trim().toLowerCase()],
      ];

      entries.sort((a, b) {
        final bTime = b.stage.effectiveCompletedAt ?? b.stage.startedAt ?? b.stage.updatedAt;
        final aTime = a.stage.effectiveCompletedAt ?? a.stage.startedAt ?? a.stage.updatedAt;
        if (bTime == null && aTime == null) return 0;
        if (bTime == null) return -1;
        if (aTime == null) return 1;
        return bTime.compareTo(aTime);
      });

      return _summarizeEmployee(emp, entries);
    }).toList();
  }

  static EmployeeEfficiencySummary evaluateSingle({
    required AppUserModel employee,
    required List<OrderProcessModel> stages,
    required List<ProductionOrder> orders,
    String workflowFilter = 'ALL',
  }) {
    return evaluate(
      employees: [employee],
      stages: stages,
      orders: orders,
      workflowFilter: workflowFilter,
    ).first;
  }

  static EmployeeEfficiencySummary _summarizeEmployee(
    AppUserModel emp,
    List<StageEfficiencyEntry> entries,
  ) {
    int completedCount = 0;
    int cuttingCompleted = 0;
    int nonCuttingCompleted = 0;
    int inProgress = 0;
    int rework = 0;
    int timedCount = 0;
    int totalDurationSec = 0;
    int totalExpectedSecForTimed = 0;
    int totalActualSecForExpected = 0;
    int onTimeEligibleCount = 0;
    int onTimeCount = 0;

    final Map<String, List<StageEfficiencyEntry>> completedByStageName = {};

    for (final e in entries) {
      final s = e.stage;
      final isDoneByEmployee = s.isCompleted || s.isPendingApproval || s.effectiveCompletedAt != null;

      if (isDoneByEmployee) {
        completedCount++;
        if (e.productionType == ProductionWorkflows.nonCutting) {
          nonCuttingCompleted++;
        } else {
          cuttingCompleted++;
        }
        completedByStageName.putIfAbsent(s.name, () => []).add(e);

        if (e.duration != null) {
          timedCount++;
          totalDurationSec += e.duration!.inSeconds;
          if (e.expectedHours > 0) {
            totalExpectedSecForTimed += e.expectedHours * 3600;
            totalActualSecForExpected += e.duration!.inSeconds;
            onTimeEligibleCount++;
            if (e.isOnTime == true) onTimeCount++;
          }
        }
      } else if (s.isInProgress) {
        inProgress++;
      }

      if (s.isReworkRequired) {
        rework++;
      }
    }

    final totalDuration = Duration(seconds: totalDurationSec);
    final avgDuration = timedCount > 0
        ? Duration(seconds: totalDurationSec ~/ timedCount)
        : null;

    double? overallEfficiency;
    if (totalExpectedSecForTimed > 0) {
      if (totalActualSecForExpected < 60) {
        overallEfficiency = 200.0;
      } else {
        overallEfficiency = ((totalExpectedSecForTimed / totalActualSecForExpected) * 100.0)
            .clamp(1.0, 200.0);
      }
    }

    final double? onTimeRate = onTimeEligibleCount > 0
        ? (onTimeCount / onTimeEligibleCount) * 100.0
        : null;

    final strengths = completedByStageName.entries.map((group) {
      int groupTimed = 0;
      int groupDurationSec = 0;
      int groupExpectedSec = 0;
      int groupActualForExpected = 0;
      int groupOnTime = 0;
      int expectedHoursSample = 0;

      for (final item in group.value) {
        if (expectedHoursSample == 0 && item.expectedHours > 0) {
          expectedHoursSample = item.expectedHours;
        }
        if (item.duration != null) {
          groupTimed++;
          groupDurationSec += item.duration!.inSeconds;
          if (item.expectedHours > 0) {
            groupExpectedSec += item.expectedHours * 3600;
            groupActualForExpected += item.duration!.inSeconds;
            if (item.isOnTime == true) groupOnTime++;
          }
        }
      }

      double? stageEff;
      if (groupExpectedSec > 0) {
        if (groupActualForExpected < 60) {
          stageEff = 200.0;
        } else {
          stageEff = ((groupExpectedSec / groupActualForExpected) * 100.0).clamp(1.0, 200.0);
        }
      }

      return StageStrengthStat(
        stageName: group.key,
        completedCount: group.value.length,
        timedCount: groupTimed,
        averageDuration: groupTimed > 0
            ? Duration(seconds: groupDurationSec ~/ groupTimed)
            : Duration.zero,
        expectedHours: expectedHoursSample,
        efficiencyPercent: stageEff,
        onTimeCount: groupOnTime,
      );
    }).toList()
      ..sort((a, b) {
        final scoreCmp = b.strengthScore.compareTo(a.strengthScore);
        if (scoreCmp != 0) return scoreCmp;
        return b.completedCount.compareTo(a.completedCount);
      });

    return EmployeeEfficiencySummary(
      employee: emp,
      completedStagesCount: completedCount,
      cuttingCompletedCount: cuttingCompleted,
      nonCuttingCompletedCount: nonCuttingCompleted,
      inProgressCount: inProgress,
      reworkCount: rework,
      timedStagesCount: timedCount,
      totalWorkDuration: totalDuration,
      averageStageDuration: avgDuration,
      overallEfficiencyPercent: overallEfficiency,
      onTimeRatePercent: onTimeRate,
      strengths: strengths,
      stageLogs: entries,
    );
  }
}
