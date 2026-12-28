import 'package:flutter_bloc/flutter_bloc.dart';

/// Base event handled by [AuthBloc].
sealed class AuthEvent {
  /// Creates an auth event.
  const AuthEvent();
}

/// Requests a demo sign-in carrying sensitive fields for redaction testing.
final class AuthSignInRequested extends AuthEvent {
  /// Creates a sign-in request for [user].
  const AuthSignInRequested({
    this.user = 'alice',
    this.accessToken = 'demo-access-token',
    this.password = 'super-secret-pass',
  });

  /// Display username.
  final String user;

  /// Sensitive access token deliberately present in [AuthAuthenticated].
  final String accessToken;

  /// Sensitive password deliberately present in [AuthAuthenticated].
  final String password;
}

/// Requests signing out of the demo session.
final class AuthSignOutRequested extends AuthEvent {
  /// Creates a sign-out request.
  const AuthSignOutRequested();
}

/// Base state emitted by [AuthBloc].
sealed class AuthState {
  /// Creates an auth state.
  const AuthState();
}

/// Signed-out state.
final class AuthUnauthenticated extends AuthState {
  /// Creates an unauthenticated state.
  const AuthUnauthenticated();

  @override
  String toString() => 'AuthUnauthenticated()';
}

/// Signed-in state whose `toString()` exposes unquoted sensitive keys so Boya
/// demonstrates linear regex redaction before storage.
final class AuthAuthenticated extends AuthState {
  /// Creates an authenticated state for [user].
  const AuthAuthenticated({
    required this.user,
    required this.accessToken,
    required this.password,
  });

  /// Authenticated username.
  final String user;

  /// Demo access token redacted by Boya when logged.
  final String accessToken;

  /// Demo password redacted by Boya when logged.
  final String password;

  @override
  String toString() =>
      'AuthAuthenticated(user: $user, accessToken: $accessToken, password: $password)';
}

/// Simple BLoC demonstrating event and state transition capture.
final class AuthBloc extends Bloc<AuthEvent, AuthState> {
  /// Creates an [AuthBloc] starting in [AuthUnauthenticated].
  AuthBloc() : super(const AuthUnauthenticated()) {
    on<AuthSignInRequested>((event, emit) {
      emit(
        AuthAuthenticated(
          user: event.user,
          accessToken: event.accessToken,
          password: event.password,
        ),
      );
    });
    on<AuthSignOutRequested>((event, emit) {
      emit(const AuthUnauthenticated());
    });
  }
}

/// Simple Cubit demonstrating `onChange` capture in [BoyaBlocObserver].
final class CounterCubit extends Cubit<int> {
  /// Creates a [CounterCubit] initialized to `0`.
  CounterCubit() : super(0);

  /// Increments the current counter value by `1`.
  void increment() => emit(state + 1);
}
