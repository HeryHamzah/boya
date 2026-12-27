/// Configuration toggles controlling which BLoC and Cubit callbacks are logged.
final class BoyaBlocConfig {
  /// Creates a [BoyaBlocConfig] with sensible MVP defaults.
  ///
  /// [logClose] and [logChangeForBloc] default to `false` to reduce noise and
  /// avoid duplicating `Bloc` transitions that are already recorded by
  /// `onTransition`. `Cubit` state updates are always recorded through
  /// `onChange` when [logChange] is `true`.
  const BoyaBlocConfig({
    this.logCreate = true,
    this.logEvent = true,
    this.logChange = true,
    this.logTransition = true,
    this.logError = true,
    this.logClose = false,
    this.logChangeForBloc = false,
  });

  /// Whether `onCreate` lifecycle events are recorded.
  final bool logCreate;

  /// Whether `Bloc.onEvent` dispatches are recorded.
  final bool logEvent;

  /// Whether `onChange` state updates are recorded.
  final bool logChange;

  /// Whether `Bloc.onTransition` state transitions are recorded.
  final bool logTransition;

  /// Whether `onError` failures are recorded as error events.
  final bool logError;

  /// Whether `onClose` lifecycle events are recorded.
  final bool logClose;

  /// Whether `onChange` is also recorded for `Bloc` instances.
  ///
  /// Leave `false` when [logTransition] is enabled to prevent duplicate entries.
  final bool logChangeForBloc;
}
