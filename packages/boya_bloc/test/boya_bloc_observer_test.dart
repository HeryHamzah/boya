import 'package:bloc/bloc.dart';
import 'package:boya_bloc/boya_bloc.dart';
import 'package:boya_core/boya_core.dart';
import 'package:test/test.dart';

class _AuthState {
  const _AuthState({
    required this.user,
    required this.accessToken,
    required this.password,
  });

  final String user;
  final String accessToken;
  final String password;

  @override
  String toString() =>
      'AuthState(user: $user, accessToken: $accessToken, password: $password)';
}

class _TestCubit extends Cubit<_AuthState> {
  _TestCubit()
      : super(
          const _AuthState(
            user: 'bob',
            accessToken: 'initial-tok',
            password: 'initial-pw',
          ),
        );

  void signIn(String token, String password) {
    emit(_AuthState(user: 'alice', accessToken: token, password: password));
  }

  void fail() {
    addError(StateError('cubit boom password=secret'), StackTrace.current);
  }
}

sealed class _CounterEvent {
  const _CounterEvent();
}

final class _IncrementEvent extends _CounterEvent {
  const _IncrementEvent();
}

class _TestBloc extends Bloc<_CounterEvent, int> {
  _TestBloc() : super(0) {
    on<_IncrementEvent>((event, emit) => emit(state + 1));
  }
}

class _RecordingDelegate extends BlocObserver {
  final List<String> calls = <String>[];

  @override
  void onCreate(BlocBase<dynamic> bloc) {
    super.onCreate(bloc);
    calls.add('onCreate:${bloc.runtimeType}');
  }

  @override
  void onEvent(Bloc<dynamic, dynamic> bloc, Object? event) {
    super.onEvent(bloc, event);
    calls.add('onEvent:${event.runtimeType}');
  }

  @override
  void onChange(BlocBase<dynamic> bloc, Change<dynamic> change) {
    super.onChange(bloc, change);
    calls.add('onChange:${bloc.runtimeType}');
  }

  @override
  void onTransition(
    Bloc<dynamic, dynamic> bloc,
    Transition<dynamic, dynamic> transition,
  ) {
    super.onTransition(bloc, transition);
    calls.add('onTransition:${transition.event.runtimeType}');
  }

  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    calls.add('onError:${bloc.runtimeType}');
  }

  @override
  void onDone(
    Bloc<dynamic, dynamic> bloc,
    Object? event, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    super.onDone(bloc, event, error, stackTrace);
    calls.add('onDone:${event.runtimeType}');
  }

  @override
  void onClose(BlocBase<dynamic> bloc) {
    super.onClose(bloc);
    calls.add('onClose:${bloc.runtimeType}');
  }
}

void main() {
  tearDown(() {
    Bloc.observer = _RecordingDelegate();
    Boya.reset();
  });

  test('captures Cubit lifecycle, redacted state changes, errors, and close',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final delegate = _RecordingDelegate();
    Bloc.observer = BoyaBlocObserver(
      controller: controller,
      delegate: delegate,
      config: const BoyaBlocConfig(logClose: true),
    );

    final cubit = _TestCubit();
    cubit.signIn('tok-super-secret', 'pw-super-secret');
    cubit.fail();
    await cubit.close();

    final events = controller.storage.getAll();
    expect(events, hasLength(4));

    final createEvent = events[0] as StateBoyaEvent;
    expect(createEvent.observerType, BoyaStateObserverType.cubit);
    expect(createEvent.targetName, '_TestCubit');
    expect(createEvent.eventName, 'onCreate');
    expect(createEvent.nextState, isNot(contains('initial-tok')));
    expect(createEvent.nextState, isNot(contains('initial-pw')));

    final changeEvent = events[1] as StateBoyaEvent;
    expect(changeEvent.observerType, BoyaStateObserverType.cubit);
    expect(changeEvent.previousState, contains('user: bob'));
    expect(changeEvent.previousState, contains('accessToken: [REDACTED]'));
    expect(changeEvent.previousState, isNot(contains('initial-tok')));
    expect(changeEvent.nextState, contains('user: alice'));
    expect(changeEvent.nextState, contains('password: [REDACTED]'));
    expect(changeEvent.nextState, isNot(contains('tok-super-secret')));
    expect(changeEvent.nextState, isNot(contains('pw-super-secret')));

    final errorEvent = events[2] as ErrorBoyaEvent;
    expect(errorEvent.source, BoyaErrorSource.manual);
    expect(errorEvent.error, isNot(contains('secret')));
    expect(errorEvent.stackTrace, isNotNull);

    final closeEvent = events[3] as StateBoyaEvent;
    expect(closeEvent.eventName, 'onClose');

    expect(delegate.calls, [
      'onCreate:_TestCubit',
      'onChange:_TestCubit',
      'onError:_TestCubit',
      'onClose:_TestCubit',
    ]);
  });

  test('captures Bloc event and transition while skipping duplicate onChange',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final delegate = _RecordingDelegate();
    Bloc.observer = BoyaBlocObserver(
      controller: controller,
      delegate: delegate,
    );

    final bloc = _TestBloc();
    bloc.add(const _IncrementEvent());
    await Future<void>.delayed(Duration.zero);
    await bloc.close();

    final events =
        controller.storage.getAll().whereType<StateBoyaEvent>().toList();
    expect(events.map((e) => e.eventName).toList(), [
      'onCreate',
      '_IncrementEvent',
      '_IncrementEvent',
    ]);
    expect(events[0].observerType, BoyaStateObserverType.bloc);
    expect(events[2].previousState, '0');
    expect(events[2].nextState, '1');
    // Default logClose is false, and logChangeForBloc is false.
    expect(events, hasLength(3));

    // Delegate still receives onChange, onDone, and onClose.
    expect(delegate.calls, contains('onChange:_TestBloc'));
    expect(delegate.calls, contains('onDone:_IncrementEvent'));
    expect(delegate.calls, contains('onClose:_TestBloc'));
  });

  test('is inert when controller disabled but still forwards to delegate',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: false),
    );
    final delegate = _RecordingDelegate();
    Bloc.observer = BoyaBlocObserver(
      controller: controller,
      delegate: delegate,
    );

    final cubit = _TestCubit();
    cubit.signIn('tok', 'pw');
    cubit.fail();
    await cubit.close();

    expect(controller.storage.getAll(), isEmpty);
    expect(delegate.calls, [
      'onCreate:_TestCubit',
      'onChange:_TestCubit',
      'onError:_TestCubit',
      'onClose:_TestCubit',
    ]);
  });

  test('respects granular toggles without blocking delegate', () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final delegate = _RecordingDelegate();
    Bloc.observer = BoyaBlocObserver(
      controller: controller,
      delegate: delegate,
      config: const BoyaBlocConfig(
        logCreate: false,
        logEvent: false,
        logChange: true,
        logTransition: false,
        logError: false,
        logClose: false,
        logChangeForBloc: true,
      ),
    );

    final bloc = _TestBloc();
    bloc.add(const _IncrementEvent());
    await Future<void>.delayed(Duration.zero);
    await bloc.close();

    final events = controller.storage.getAll();
    expect(events, hasLength(1));
    final changeEvent = events.single as StateBoyaEvent;
    expect(changeEvent.observerType, BoyaStateObserverType.bloc);
    expect(changeEvent.eventName, isNull);
    expect(changeEvent.previousState, '0');
    expect(changeEvent.nextState, '1');

    expect(delegate.calls, contains('onCreate:_TestBloc'));
    expect(delegate.calls, contains('onEvent:_IncrementEvent'));
    expect(delegate.calls, contains('onTransition:_IncrementEvent'));
    expect(delegate.calls, contains('onClose:_TestBloc'));
  });
}
