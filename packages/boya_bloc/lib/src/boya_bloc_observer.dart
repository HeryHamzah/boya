import 'package:bloc/bloc.dart';
import 'package:boya_core/boya_core.dart';

import 'boya_bloc_config.dart';

/// [BlocObserver] adapter that records BLoC and Cubit lifecycle, transition,
/// change, and error events into a [BoyaController] while optionally chaining
/// to another [BlocObserver] delegate.
final class BoyaBlocObserver extends BlocObserver {
  /// Creates an observer reporting to [controller] (or resolving
  /// [Boya.instance] lazily when omitted) and forwarding callbacks to
  /// [delegate] unconditionally.
  BoyaBlocObserver({
    BoyaController? controller,
    BlocObserver? delegate,
    this.config = const BoyaBlocConfig(),
  })  : _controller = controller,
        _delegate = delegate;

  final BoyaController? _controller;
  final BlocObserver? _delegate;

  /// Callback toggle configuration controlling which events are captured.
  final BoyaBlocConfig config;

  BoyaController get _activeController => _controller ?? Boya.instance;

  @override
  void onCreate(BlocBase<dynamic> bloc) {
    super.onCreate(bloc);
    final controller = _activeController;
    if (controller.isEnabled && config.logCreate) {
      controller.recordState(
        observerType: _observerTypeFor(bloc),
        targetName: bloc.runtimeType.toString(),
        eventName: 'onCreate',
        nextState: bloc.state.toString(),
      );
    }
    // ignore: invalid_use_of_protected_member
    _delegate?.onCreate(bloc);
  }

  @override
  void onEvent(Bloc<dynamic, dynamic> bloc, Object? event) {
    super.onEvent(bloc, event);
    final controller = _activeController;
    if (controller.isEnabled && config.logEvent) {
      controller.recordState(
        observerType: BoyaStateObserverType.bloc,
        targetName: bloc.runtimeType.toString(),
        eventName: event?.runtimeType.toString(),
      );
    }
    // ignore: invalid_use_of_protected_member
    _delegate?.onEvent(bloc, event);
  }

  @override
  void onChange(BlocBase<dynamic> bloc, Change<dynamic> change) {
    super.onChange(bloc, change);
    final controller = _activeController;
    final isBloc = bloc is Bloc;
    if (controller.isEnabled &&
        config.logChange &&
        (!isBloc || config.logChangeForBloc)) {
      controller.recordState(
        observerType:
            isBloc ? BoyaStateObserverType.bloc : BoyaStateObserverType.cubit,
        targetName: bloc.runtimeType.toString(),
        previousState: change.currentState.toString(),
        nextState: change.nextState.toString(),
      );
    }
    // ignore: invalid_use_of_protected_member
    _delegate?.onChange(bloc, change);
  }

  @override
  void onTransition(
    Bloc<dynamic, dynamic> bloc,
    Transition<dynamic, dynamic> transition,
  ) {
    super.onTransition(bloc, transition);
    final controller = _activeController;
    if (controller.isEnabled && config.logTransition) {
      controller.recordState(
        observerType: BoyaStateObserverType.bloc,
        targetName: bloc.runtimeType.toString(),
        eventName: transition.event?.runtimeType.toString(),
        previousState: transition.currentState.toString(),
        nextState: transition.nextState.toString(),
      );
    }
    // ignore: invalid_use_of_protected_member
    _delegate?.onTransition(bloc, transition);
  }

  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    final controller = _activeController;
    if (controller.isEnabled && config.logError) {
      controller.recordError(
        error,
        stackTrace: stackTrace,
        source: BoyaErrorSource.manual,
      );
    }
    // ignore: invalid_use_of_protected_member
    _delegate?.onError(bloc, error, stackTrace);
  }

  @override
  void onDone(
    Bloc<dynamic, dynamic> bloc,
    Object? event, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    super.onDone(bloc, event, error, stackTrace);
    // ignore: invalid_use_of_protected_member
    _delegate?.onDone(bloc, event, error, stackTrace);
  }

  @override
  void onClose(BlocBase<dynamic> bloc) {
    super.onClose(bloc);
    final controller = _activeController;
    if (controller.isEnabled && config.logClose) {
      controller.recordState(
        observerType: _observerTypeFor(bloc),
        targetName: bloc.runtimeType.toString(),
        eventName: 'onClose',
      );
    }
    // ignore: invalid_use_of_protected_member
    _delegate?.onClose(bloc);
  }

  static BoyaStateObserverType _observerTypeFor(BlocBase<dynamic> bloc) {
    return bloc is Bloc
        ? BoyaStateObserverType.bloc
        : BoyaStateObserverType.cubit;
  }
}
