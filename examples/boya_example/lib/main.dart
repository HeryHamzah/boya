import 'dart:async';

import 'package:boya_bloc/boya_bloc.dart';
import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
import 'package:flutter/foundation.dart';
// Keep `flutter/material.dart` while supporting Flutter >=3.27.0 (v3.47+ moved
// Material widgets to `package:material_ui/material_ui.dart`).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'demo_api.dart';
import 'demo_bloc.dart';
import 'demo_router.dart';

/// Launches the integrated Boya example application.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = Boya.init(
    config: const BoyaConfig(enabled: kDebugMode),
  );
  BoyaErrorHandler.install(controller);
  Bloc.observer = BoyaBlocObserver();
  runApp(const BoyaExampleApp());
}

/// Root widget demonstrating Boya integration with Dio, BLoC, and GoRouter.
final class BoyaExampleApp extends StatefulWidget {
  /// Creates a [BoyaExampleApp].
  ///
  /// Supply [api] in tests to override delays such as the slow-request mock.
  const BoyaExampleApp({this.api, super.key});

  /// Optional mock API client override; owned and disposed by this widget only
  /// when omitted.
  final DemoApi? api;

  @override
  State<BoyaExampleApp> createState() => _BoyaExampleAppState();
}

final class _BoyaExampleAppState extends State<BoyaExampleApp> {
  late final DemoApi _api;
  late final bool _ownsApi;
  late final AuthBloc _authBloc;
  late final CounterCubit _counterCubit;
  late final ValueNotifier<ThemeMode> _themeModeNotifier;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    final externalApi = widget.api;
    if (externalApi != null) {
      _api = externalApi;
      _ownsApi = false;
    } else {
      _api = DemoApi();
      _ownsApi = true;
    }
    _authBloc = AuthBloc();
    _counterCubit = CounterCubit();
    _themeModeNotifier = ValueNotifier<ThemeMode>(ThemeMode.dark);
    _router = createDemoRouter(
      api: _api,
      themeModeNotifier: _themeModeNotifier,
    );
  }

  @override
  void dispose() {
    _router.dispose();
    _themeModeNotifier.dispose();
    unawaited(_counterCubit.close());
    unawaited(_authBloc.close());
    if (_ownsApi) {
      _api.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: <BlocProvider<dynamic>>[
        BlocProvider<AuthBloc>.value(value: _authBloc),
        BlocProvider<CounterCubit>.value(value: _counterCubit),
      ],
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: _themeModeNotifier,
        builder: (context, themeMode, _) {
          return MaterialApp.router(
            title: 'Boya Example',
            debugShowCheckedModeBanner: false,
            themeMode: themeMode,
            theme: ThemeData(
              colorSchemeSeed: Colors.lightBlue,
              brightness: Brightness.light,
              useMaterial3: true,
            ),
            darkTheme: ThemeData(
              colorSchemeSeed: Colors.lightBlue,
              brightness: Brightness.dark,
              useMaterial3: true,
            ),
            routerConfig: _router,
            builder: (context, child) => BoyaOverlay(
              child: child ?? const SizedBox.shrink(),
            ),
          );
        },
      ),
    );
  }
}
