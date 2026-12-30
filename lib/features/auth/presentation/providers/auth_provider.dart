import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/core/errors/app_exceptions.dart';
import 'package:unity/core/errors/error_handler.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/data/repositories/auth_repository.dart';

/// State representation for authentication and RBAC session lifecycle.
class AuthState {
  final AuthStatus status;
  final AppUserModel? user;
  final String? errorMessage;
  final String? errorCode;

  const AuthState({
    required this.status,
    this.user,
    this.errorMessage,
    this.errorCode,
  });

  factory AuthState.initial() => const AuthState(status: AuthStatus.initial);

  factory AuthState.authenticating([AppUserModel? user]) =>
      AuthState(status: AuthStatus.authenticating, user: user);

  factory AuthState.authenticated(AppUserModel user) =>
      AuthState(status: AuthStatus.authenticated, user: user);

  factory AuthState.unauthenticated() =>
      const AuthState(status: AuthStatus.unauthenticated);

  factory AuthState.inactive(String message) =>
      AuthState(
        status: AuthStatus.inactive,
        errorMessage: message,
        errorCode: 'account-inactive',
      );

  factory AuthState.error(String message, {String? code}) =>
      AuthState(
        status: AuthStatus.error,
        errorMessage: message,
        errorCode: code,
      );

  bool get isLoading =>
      status == AuthStatus.initial || status == AuthStatus.authenticating;

  bool get isAuthenticated =>
      status == AuthStatus.authenticated && user != null;

  bool get isAdmin => isAuthenticated && user!.role.isAdmin;
  bool get isEmployee => isAuthenticated && user!.role.isEmployee;

  AuthState copyWith({
    AuthStatus? status,
    AppUserModel? user,
    String? errorMessage,
    String? errorCode,
    bool clearErrorMessage = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      errorCode: clearErrorMessage ? null : (errorCode ?? this.errorCode),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthState &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          user == other.user &&
          errorMessage == other.errorMessage &&
          errorCode == other.errorCode;

  @override
  int get hashCode =>
      status.hashCode ^
      user.hashCode ^
      errorMessage.hashCode ^
      errorCode.hashCode;
}

/// State notifier managing session state, credentials verification, and RBAC authorization.
class AuthNotifier extends Notifier<AuthState> {
  final AuthRepository? _injectedRepository;
  StreamSubscription? _authSubscription;
  bool _isLoggingIn = false;
  bool _isLoggingOut = false;
  int _authEventToken = 0;

  AuthNotifier([this._injectedRepository]);

  AuthRepository get _repository =>
      _injectedRepository ?? ref.read(authRepositoryProvider);

  @override
  AuthState get state => super.state;

  @override
  set state(AuthState value) => super.state = value;

  @override
  AuthState build() {
    _initialize();
    ref.onDispose(() {
      _authEventToken++;
      _authSubscription?.cancel();
    });
    return AuthState.initial();
  }

  void _initialize() {
    _authSubscription?.cancel();
    _authSubscription = _repository.authStateChanges.listen(
      (user) async {
        // Explicit login/logout owns auth state transitions and sign-out cleanup;
        // ignore overlapping authStateChanges events so _restoreSession cannot
        // race with login() and call signOut() mid-flight.
        if (_isLoggingIn || _isLoggingOut) return;
        final token = ++_authEventToken;
        if (user == null) {
          state = AuthState.unauthenticated();
        } else {
          await _restoreSession(token);
        }
      },
      onError: (error) {
        if (_isLoggingIn || _isLoggingOut) return;
        state = AuthState.error(ErrorHandler.getUserMessage(error));
      },
    );
  }

  /// Restores existing authenticated session and verifies custom claims and profile.
  Future<void> _restoreSession(int token) async {
    bool isStale() =>
        token != _authEventToken || _isLoggingIn || _isLoggingOut;
    try {
      final profile = await _repository
          .getAuthenticatedUserProfile(forceRefresh: true)
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw const AuthException(
              'Session restoration timed out. Please sign in.',
            ),
          );
      if (isStale()) return;
      state = AuthState.authenticated(profile);
    } on AccountInactiveException catch (e) {
      if (isStale()) return;
      await _repository.signOut();
      state = AuthState.inactive(e.message);
    } on AppException catch (e) {
      if (isStale()) return;
      await _repository.signOut();
      state = AuthState.error(e.message, code: e.code);
    } catch (e) {
      if (isStale()) return;
      await _repository.signOut();
      state = AuthState.error(ErrorHandler.getUserMessage(e));
    }
  }

  /// Signs in with email and password and loads user profile.
  Future<bool> login({required String email, required String password}) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      state = AuthState.error(
        'Please enter a valid email address.',
        code: 'invalid-email',
      );
      return false;
    }
    if (password.isEmpty) {
      state = AuthState.error(
        'Please enter your password.',
        code: 'wrong-password',
      );
      return false;
    }

    _isLoggingIn = true;
    _authEventToken++;
    state = AuthState.authenticating();
    debugPrint('[Auth] Attempting login for: $cleanEmail');

    try {
      await _repository
          .signInWithEmailAndPassword(
            email: cleanEmail,
            password: password,
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw const AuthException(
              'Sign in timed out. Please check your connection.',
            ),
          );

      debugPrint('[Auth] Firebase sign-in successful. Fetching user profile...');

      // Force refresh claims on fresh login
      final profile = await _repository
          .getAuthenticatedUserProfile(forceRefresh: true)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw const AuthException(
              'Profile retrieval timed out.',
            ),
          );

      debugPrint('[Auth] Profile retrieved successfully for ${profile.fullName} (${profile.role}).');
      state = AuthState.authenticated(profile);
      return true;

    } on AccountInactiveException catch (e) {
      debugPrint('[Auth] AccountInactiveException: ${e.message}');
      await _repository.signOut();
      state = AuthState.inactive(e.message);
      return false;
    } on AppException catch (e) {
      debugPrint('[Auth] AppException during login: ${e.message} (code: ${e.code})');
      await _repository.signOut();
      state = AuthState.error(e.message, code: e.code);
      return false;
    } catch (e, stack) {
      debugPrint('[Auth] Unexpected error during login: $e\n$stack');
      await _repository.signOut();
      state = AuthState.error(ErrorHandler.getUserMessage(e));
      return false;
    } finally {
      _isLoggingIn = false;
    }
  }

  /// Logs out the user and clears session state.
  Future<void> logout() async {
    _isLoggingOut = true;
    _authEventToken++;
    try {
      state = AuthState.authenticating(state.user);
      await _repository.signOut();
      state = AuthState.unauthenticated();
    } catch (e) {
      state = AuthState.error(ErrorHandler.getUserMessage(e));
    } finally {
      _isLoggingOut = false;
    }
  }

  /// Clears any active error banner.
  void clearError() {
    if (state.errorMessage != null || state.errorCode != null) {
      state = state.copyWith(clearErrorMessage: true);
    }
  }
}

/// Global provider for [AuthNotifier] and [AuthState].
final authStateProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);
