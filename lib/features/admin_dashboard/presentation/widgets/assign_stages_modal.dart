import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/screens/production_details_screen.dart';
import 'status_chip.dart';

/// Modal dialog for assigning manufacturing stages of a work order to operators.
class AssignStagesModal {
  AssignStagesModal._();

  static void show(BuildContext context, WidgetRef ref, ProductionOrder order) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;
      final tokens = context.adminTokens;
      final orgId = ref.read(authStateProvider).user?.organizationId ?? '';

      final screenWidth = MediaQuery.sizeOf(context).width;
      final screenHeight = MediaQuery.sizeOf(context).height;

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: theme.colorScheme.outline),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          actionsPadding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: tokens.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.assignment_ind_rounded,
                  color: theme.colorScheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Assign Stages to Employees',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      '${order.orderNumber} • ${order.productName}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: min(580.0, screenWidth - 32),
            ),
            child: SizedBox(
              width: double.maxFinite,
              child: Consumer(
                builder: (context, ref, _) {
                  final processesAsync =
                      ref.watch(orderProcessesStreamProvider(order.id));
                  final employeesAsync = ref.watch(employeesStreamProvider);

                  if (processesAsync.isLoading || employeesAsync.isLoading) {
                    return const SizedBox(
                      height: 200,
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  }

                  if (processesAsync.hasError) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Error loading stages: ${processesAsync.error}',
                        style: TextStyle(color: tokens.danger, fontSize: 13),
                      ),
                    );
                  }

                  final processes = processesAsync.value ?? [];
                  final employees = employeesAsync.value ?? [];
                  final activeEmployees =
                      employees.where((e) => e.isActive).toList();

                  final uniqueEmployees = <String, AppUserModel>{};
                  for (final emp in activeEmployees) {
                    if (emp.uid.isNotEmpty) {
                      uniqueEmployees[emp.uid] = emp;
                    }
                  }

                  if (processes.isEmpty) {
                    return Container(
                      padding: const EdgeInsets.all(24),
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.layers_clear_outlined,
                            size: 36,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'No stages snapshotted for this work order yet.',
                            style: TextStyle(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton.icon(
                            onPressed: () async {
                              try {
                                await ref
                                    .read(productionRepositoryProvider)
                                    .initializeStagesForOrder(
                                      orgId: orgId,
                                      orderId: order.id,
                                    );
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: const Text(
                                      'Initialized default 17 manufacturing stages for order.',
                                    ),
                                    backgroundColor: tokens.success,
                                  ),
                                );
                              } catch (e) {
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text('Failed to initialize: $e'),
                                    backgroundColor: tokens.danger,
                                  ),
                                );
                              }
                            },
                            icon: const Icon(
                              Icons.playlist_add_check_rounded,
                              size: 16,
                            ),
                            label: const Text('Initialize 17 Stages Now'),
                          ),
                        ],
                      ),
                    );
                  }

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: tokens.primarySoft
                              .withValues(alpha: isDark ? 0.55 : 0.8),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Assign shop-floor technicians to each stage. Once assigned, employees can view the stage on their dashboard and update working status.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Sequential Stages (${processes.length})',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: min(380.0, screenHeight * 0.45),
                        child: ListView.separated(
                          itemCount: processes.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final proc = processes[index];
                            final hasAssigned =
                                proc.assignedEmployeeUid.isNotEmpty;
                            final selectedUid = hasAssigned &&
                                    uniqueEmployees
                                        .containsKey(proc.assignedEmployeeUid)
                                ? proc.assignedEmployeeUid
                                : null;

                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF131D31)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: hasAssigned
                                      ? theme.colorScheme.primary
                                          .withValues(alpha: 0.4)
                                      : theme.colorScheme.outline,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: theme.colorScheme.primary,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          'Step ${proc.sequence}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: theme.colorScheme.onPrimary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          proc.name,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: theme.colorScheme.onSurface,
                                          ),
                                        ),
                                      ),
                                      StatusChip.fromStatus(proc.status),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  DropdownButtonFormField<String?>(
                                    key: ValueKey(
                                      'assign_${proc.id}_$selectedUid',
                                    ),
                                    initialValue: selectedUid,
                                    isDense: true,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: 'Assigned Operator',
                                      prefixIcon: const Icon(
                                        Icons.person_outline,
                                        size: 16,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                    ),
                                    hint: const Text(
                                      'Unassigned (Shop-Floor Team)',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                    items: [
                                      const DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text(
                                          'Unassigned (Shop-Floor Team)',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      ...uniqueEmployees.values.map(
                                        (emp) => DropdownMenuItem<String?>(
                                          value: emp.uid,
                                          child: Text(
                                            '${emp.fullName} (${emp.role.value})',
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                      ),
                                    ],
                                    onChanged: (newSelectedUid) async {
                                      final emp = newSelectedUid != null
                                          ? uniqueEmployees[newSelectedUid]
                                          : null;
                                      final newUid = newSelectedUid ?? '';
                                      final newName =
                                          emp?.fullName ?? 'Unassigned';

                                      try {
                                        await ref
                                            .read(productionRepositoryProvider)
                                            .assignEmployeeToProcess(
                                              orgId: orgId,
                                              orderId: order.id,
                                              processId: proc.id,
                                              employeeUid: newUid,
                                              employeeName: newName,
                                            );
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              newUid.isNotEmpty
                                                  ? 'Step ${proc.sequence} (${proc.name}) assigned to $newName'
                                                  : 'Step ${proc.sequence} marked Unassigned',
                                            ),
                                            backgroundColor: tokens.success,
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      } catch (e) {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content:
                                                Text('Failed to assign: $e'),
                                            backgroundColor: tokens.danger,
                                          ),
                                        );
                                      }
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => ProductionDetailsScreen(order: order),
                  ),
                );
              },
              icon: const Icon(Icons.arrow_forward_rounded, size: 14),
              label: const Text('Open 17 Stages Details'),
            ),
          ],
        ),
      );
    });
  }
}
