import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/tasks/data/models/process_task_model.dart';
import 'package:unity/features/tasks/data/repositories/task_repository.dart';

final taskRepositoryProvider = Provider<TaskRepository>((ref) {
  final firestore = ref.watch(firestoreProvider);
  return TaskRepository(firestore: firestore);
});

/// Stream of all organization tasks.
final tasksStreamProvider = StreamProvider<List<ProcessTask>>((ref) {
  final authState = ref.watch(authStateProvider);
  final orgId = authState.user?.organizationId;

  if (orgId == null || orgId.isEmpty) {
    return Stream.value([]);
  }

  final repository = ref.watch(taskRepositoryProvider);
  return repository.getTasksStream(orgId);
});

bool _isTaskAssignedToUser(ProcessTask t, String? uid, String? fullName) {
  final uidMatch = uid != null && t.assignedToUid.trim().isNotEmpty && t.assignedToUid.trim() == uid.trim();
  final nameMatch = fullName != null &&
      t.assignedToName.trim().isNotEmpty &&
      t.assignedToName.trim().toLowerCase() == fullName.trim().toLowerCase();
  final isUnassigned = t.assignedToUid.trim().isEmpty || t.assignedToName.trim().toLowerCase() == 'shop-floor team';
  return uidMatch || nameMatch || isUnassigned;
}

/// Active tasks currently assigned to or worked on by this worker.
final myAssignedTasksProvider = Provider<List<ProcessTask>>((ref) {
  final tasksAsync = ref.watch(tasksStreamProvider);
  final user = ref.watch(authStateProvider).user;

  return tasksAsync.maybeWhen(
    data: (tasks) => tasks.where((t) {
      return _isTaskAssignedToUser(t, user?.uid, user?.fullName) &&
          (t.isInProgress || t.isPending || t.isPaused);
    }).toList(),
    orElse: () => [],
  );
});

/// Completed floor tasks assigned to or worked on by this worker.
final myCompletedTasksProvider = Provider<List<ProcessTask>>((ref) {
  final tasksAsync = ref.watch(tasksStreamProvider);
  final user = ref.watch(authStateProvider).user;

  return tasksAsync.maybeWhen(
    data: (tasks) => tasks.where((t) {
      return _isTaskAssignedToUser(t, user?.uid, user?.fullName) && t.isCompleted;
    }).toList(),
    orElse: () => [],
  );
});

/// Tasks scheduled for today or active.
final todaysScheduleTasksProvider = Provider<List<ProcessTask>>((ref) {
  final tasksAsync = ref.watch(tasksStreamProvider);

  return tasksAsync.maybeWhen(
    data: (tasks) => tasks.where((t) => !t.isCompleted).toList(),
    orElse: () => [],
  );
});

/// Pending or Paused tasks needing resumption or attention.
final pendingOrPausedTasksProvider = Provider<List<ProcessTask>>((ref) {
  final tasksAsync = ref.watch(tasksStreamProvider);

  return tasksAsync.maybeWhen(
    data: (tasks) => tasks.where((t) => t.isPending || t.isPaused).toList(),
    orElse: () => [],
  );
});
