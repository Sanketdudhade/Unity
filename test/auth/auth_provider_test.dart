import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/core/errors/app_exceptions.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/data/repositories/auth_repository.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockFirebaseUser extends Mock implements User {}

void main() {
  late MockAuthRepository mockRepository;
  late StreamController<dynamic> authStateController;

  final testAdminUser = AppUserModel(
    uid: 'admin_1',
    fullName: 'Admin User',
    email: 'admin@unity.com',
    role: UserRole.admin,
    organizationId: 'org_001',
    isActive: true,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  setUp(() {
    mockRepository = MockAuthRepository();
    authStateController = StreamController<dynamic>.broadcast();
    when(() => mockRepository.authStateChanges)
        .thenAnswer((_) => authStateController.stream.cast());
    when(() => mockRepository.signOut()).thenAnswer((_) async {});
  });

  tearDown(() {
    authStateController.close();
  });

  ProviderContainer createContainer() {
    return ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(mockRepository)],
    );
  }

  group('AuthNotifier State Lifecycle', () {
    test('initializes with AuthStatus.initial', () {
      final container = createContainer();
      addTearDown(container.dispose);

      expect(container.read(authStateProvider).status, AuthStatus.initial);
    });

    test(
      'transitions to unauthenticated when authStateChanges emits null',
      () async {
        final container = createContainer();
        addTearDown(container.dispose);

        // Trigger initialization by reading provider
        container.read(authStateProvider);

        authStateController.add(null);
        await Future<void>.delayed(Duration.zero);

        expect(
          container.read(authStateProvider).status,
          AuthStatus.unauthenticated,
        );
        expect(container.read(authStateProvider).user, isNull);
      },
    );

    test(
      'rejects login with invalid email immediately without calling repository',
      () async {
        final container = createContainer();
        addTearDown(container.dispose);

        final notifier = container.read(authStateProvider.notifier);
        final result = await notifier.login(
          email: 'invalid-email',
          password: 'password123',
        );

        expect(result, isFalse);
        expect(container.read(authStateProvider).status, AuthStatus.error);
        expect(
          container.read(authStateProvider).errorMessage,
          contains('valid email'),
        );
        verifyNever(
          () => mockRepository.signInWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        );
      },
    );

    test('successful login transitions to authenticated state', () async {
      when(
        () => mockRepository.signInWithEmailAndPassword(
          email: 'admin@unity.com',
          password: 'validPassword123',
        ),
      ).thenAnswer((_) async {});
      when(() => mockRepository.getAuthenticatedUserProfile(forceRefresh: true))
          .thenAnswer((_) async => testAdminUser);

      final container = createContainer();
      addTearDown(container.dispose);

      final notifier = container.read(authStateProvider.notifier);
      final result = await notifier.login(
        email: 'admin@unity.com',
        password: 'validPassword123',
      );

      expect(result, isTrue);
      expect(
        container.read(authStateProvider).status,
        AuthStatus.authenticated,
      );
      expect(container.read(authStateProvider).user, testAdminUser);
      expect(container.read(authStateProvider).isAdmin, isTrue);
      expect(container.read(authStateProvider).isEmployee, isFalse);
    });

    test(
      'login with inactive account sets inactive state and signs out',
      () async {
        when(
          () => mockRepository.signInWithEmailAndPassword(
            email: 'admin@unity.com',
            password: 'validPassword123',
          ),
        ).thenAnswer((_) async {});
        when(
          () => mockRepository.getAuthenticatedUserProfile(forceRefresh: true),
        ).thenThrow(const AccountInactiveException());

        final container = createContainer();
        addTearDown(container.dispose);

        final notifier = container.read(authStateProvider.notifier);
        final result = await notifier.login(
          email: 'admin@unity.com',
          password: 'validPassword123',
        );

        expect(result, isFalse);
        expect(container.read(authStateProvider).status, AuthStatus.inactive);
        verify(() => mockRepository.signOut()).called(1);
      },
    );

    test('logout clears user state to unauthenticated', () async {
      final container = createContainer();
      addTearDown(container.dispose);

      final notifier = container.read(authStateProvider.notifier);
      await notifier.logout();

      expect(
        container.read(authStateProvider).status,
        AuthStatus.unauthenticated,
      );
      expect(container.read(authStateProvider).user, isNull);
      verify(() => mockRepository.signOut()).called(1);
    });

    test(
      'ignores authStateChanges while login is in flight so restoreSession cannot race or signOut',
      () async {
        final mockUser = MockFirebaseUser();
        when(
          () => mockRepository.signInWithEmailAndPassword(
            email: 'admin@unity.com',
            password: 'validPassword123',
          ),
        ).thenAnswer((_) async {
          authStateController.add(mockUser);
          await Future<void>.delayed(Duration.zero);
        });
        when(() => mockRepository.getAuthenticatedUserProfile(forceRefresh: true))
            .thenAnswer((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return testAdminUser;
        });

        final container = createContainer();
        addTearDown(container.dispose);
        // Ensure authStateChanges subscription is active before login.
        container.read(authStateProvider);

        final result = await container.read(authStateProvider.notifier).login(
              email: 'admin@unity.com',
              password: 'validPassword123',
            );

        expect(result, isTrue);
        expect(container.read(authStateProvider).status, AuthStatus.authenticated);
        verify(() => mockRepository.getAuthenticatedUserProfile(forceRefresh: true))
            .called(1);
        verifyNever(() => mockRepository.signOut());
      },
    );

    test(
      'inactive account state is not overwritten by authStateChanges(null) during login signOut',
      () async {
        when(
          () => mockRepository.signInWithEmailAndPassword(
            email: 'admin@unity.com',
            password: 'validPassword123',
          ),
        ).thenAnswer((_) async {});
        when(() => mockRepository.getAuthenticatedUserProfile(forceRefresh: true))
            .thenThrow(const AccountInactiveException());
        when(() => mockRepository.signOut()).thenAnswer((_) async {
          authStateController.add(null);
          await Future<void>.delayed(Duration.zero);
        });

        final container = createContainer();
        addTearDown(container.dispose);
        container.read(authStateProvider);

        final result = await container.read(authStateProvider.notifier).login(
              email: 'admin@unity.com',
              password: 'validPassword123',
            );

        expect(result, isFalse);
        expect(container.read(authStateProvider).status, AuthStatus.inactive);
      },
    );

    test(
      'stale restoreSession failure started before login does not sign out the new session',
      () async {
        final mockUser = MockFirebaseUser();
        final staleProfile = Completer<AppUserModel>();
        var callCount = 0;

        when(
          () => mockRepository.signInWithEmailAndPassword(
            email: 'admin@unity.com',
            password: 'validPassword123',
          ),
        ).thenAnswer((_) async {});
        when(() => mockRepository.getAuthenticatedUserProfile(forceRefresh: true))
            .thenAnswer((_) {
          callCount++;
          if (callCount == 1) return staleProfile.future;
          return Future.value(testAdminUser);
        });

        final container = createContainer();
        addTearDown(container.dispose);
        container.read(authStateProvider);

        // Start a slow session restoration before login.
        authStateController.add(mockUser);
        await Future<void>.delayed(Duration.zero);

        final result = await container.read(authStateProvider.notifier).login(
              email: 'admin@unity.com',
              password: 'validPassword123',
            );
        expect(result, isTrue);

        // Stale restoreSession fails afterward; must not signOut or clobber state.
        staleProfile.completeError(const AuthException('stale timeout'));
        await Future<void>.delayed(Duration.zero);

        expect(container.read(authStateProvider).status, AuthStatus.authenticated);
        verifyNever(() => mockRepository.signOut());
      },
    );

    test('sets distinct error codes for wrong email, wrong password, and clears error', () async {
      when(
        () => mockRepository.signInWithEmailAndPassword(
          email: 'missing@unity.com',
          password: 'password123',
        ),
      ).thenThrow(AuthException.userNotFound());

      final container = createContainer();
      addTearDown(container.dispose);

      final okEmail = await container.read(authStateProvider.notifier).login(
            email: 'missing@unity.com',
            password: 'password123',
          );
      expect(okEmail, isFalse);
      expect(container.read(authStateProvider).errorCode, 'user-not-found');
      expect(container.read(authStateProvider).errorMessage, contains('Wrong email'));

      container.read(authStateProvider.notifier).clearError();
      expect(container.read(authStateProvider).errorMessage, isNull);
      expect(container.read(authStateProvider).errorCode, isNull);

      when(
        () => mockRepository.signInWithEmailAndPassword(
          email: 'admin@unity.com',
          password: 'wrongPassword',
        ),
      ).thenThrow(AuthException.wrongPassword());

      final okPass = await container.read(authStateProvider.notifier).login(
            email: 'admin@unity.com',
            password: 'wrongPassword',
          );
      expect(okPass, isFalse);
      expect(container.read(authStateProvider).errorCode, 'wrong-password');
      expect(container.read(authStateProvider).errorMessage, contains('Wrong password'));
    });
  });
}
