import 'dart:async';

import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'demo_api.dart';
import 'demo_bloc.dart';

/// Shared shell scaffold hosting the `StatefulShellRoute` navigation bar and
/// quick inspector / theme actions.
final class DemoShellScaffold extends StatelessWidget {
  /// Creates a [DemoShellScaffold].
  const DemoShellScaffold({
    required this.navigationShell,
    required this.themeModeNotifier,
    super.key,
  });

  /// Active stateful shell holding branch navigators and state.
  final StatefulNavigationShell navigationShell;

  /// Host brightness controller allowing quick dark/light theme checks.
  final ValueNotifier<ThemeMode> themeModeNotifier;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Boya Example'),
        actions: <Widget>[
          ValueListenableBuilder<ThemeMode>(
            valueListenable: themeModeNotifier,
            builder: (context, mode, _) {
              final isDark = mode == ThemeMode.dark;
              return IconButton(
                key: const Key('btn_toggle_theme'),
                tooltip:
                    isDark ? 'Switch to light theme' : 'Switch to dark theme',
                onPressed: () {
                  themeModeNotifier.value =
                      isDark ? ThemeMode.light : ThemeMode.dark;
                },
                icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
              );
            },
          ),
          IconButton(
            key: const Key('btn_open_inspector'),
            tooltip: 'Open Boya inspector',
            onPressed: () => BoyaOverlay.open(context),
            icon: const Icon(Icons.bug_report_outlined),
          ),
        ],
      ),
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
        },
        destinations: const <NavigationDestination>[
          NavigationDestination(
            key: Key('demo_tab_http'),
            icon: Icon(Icons.swap_vert),
            label: 'HTTP',
          ),
          NavigationDestination(
            key: Key('demo_tab_state'),
            icon: Icon(Icons.bolt),
            label: 'State & Tools',
          ),
        ],
      ),
    );
  }
}

/// Branch screen containing offline HTTP trigger buttons for [DemoApi].
final class HttpDemoScreen extends StatefulWidget {
  /// Creates an [HttpDemoScreen].
  const HttpDemoScreen({required this.api, super.key});

  /// Mock API client issuing requests through [BoyaDioInterceptor].
  final DemoApi api;

  @override
  State<HttpDemoScreen> createState() => _HttpDemoScreenState();
}

final class _HttpDemoScreenState extends State<HttpDemoScreen> {
  String _lastResult = 'Tap any button below to record an HTTP event.';
  bool _isBusy = false;

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _isBusy = true);
    try {
      final result = await action();
      if (!mounted) return;
      setState(() => _lastResult = result);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _lastResult = 'Error: $error');
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        _StatusBanner(message: _lastResult, isBusy: _isBusy),
        const SizedBox(height: 16),
        const _SectionHeader(title: 'Core HTTP Scenarios'),
        const SizedBox(height: 8),
        _ActionButton(
          key: const Key('btn_http_200'),
          label: 'GET 200 OK',
          onPressed: () => unawaited(_run(api.fetchOk)),
        ),
        _ActionButton(
          key: const Key('btn_http_401_retry'),
          label: '401 → Retry → 200',
          onPressed: () => unawaited(_run(api.fetchWith401Retry)),
        ),
        _ActionButton(
          key: const Key('btn_http_500'),
          label: 'GET 500 Error',
          onPressed: () => unawaited(_run(api.fetchServerError)),
        ),
        _ActionButton(
          key: const Key('btn_http_slow'),
          label: 'Slow Request (>2s)',
          onPressed: () => unawaited(_run(api.fetchSlow)),
        ),
        const SizedBox(height: 16),
        const _SectionHeader(title: 'Payloads, Bypass & Redaction'),
        const SizedBox(height: 8),
        _ActionButton(
          key: const Key('btn_http_large_json'),
          label: '500 KB JSON (Nested Tokens)',
          onPressed: () => unawaited(_run(api.fetchLargeJson)),
        ),
        _ActionButton(
          key: const Key('btn_http_stream'),
          label: 'Stream Bypass (SSE)',
          onPressed: () => unawaited(_run(api.fetchStreamBypass)),
        ),
        _ActionButton(
          key: const Key('btn_http_image'),
          label: 'Binary Bypass (image/png)',
          onPressed: () => unawaited(_run(api.fetchImageBypass)),
        ),
        _ActionButton(
          key: const Key('btn_http_form_data'),
          label: 'POST FormData Upload',
          onPressed: () => unawaited(_run(api.uploadFormData)),
        ),
        _ActionButton(
          key: const Key('btn_http_sensitive'),
          label: 'Sensitive Headers / Query / Userinfo',
          onPressed: () => unawaited(_run(api.fetchSensitiveRequest)),
        ),
        const SizedBox(height: 16),
        const _SectionHeader(title: 'Navigation'),
        const SizedBox(height: 8),
        _ActionButton(
          key: const Key('btn_http_push_detail'),
          label: 'Push HTTP Branch Detail',
          onPressed: () => unawaited(context.push('/http/detail')),
        ),
      ],
    );
  }
}

/// Branch screen covering BLoC/Cubit, routes, popups, errors, and logs.
final class StateToolsDemoScreen extends StatelessWidget {
  /// Creates a [StateToolsDemoScreen].
  const StateToolsDemoScreen({super.key});

  Future<void> _openPopupDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      routeSettings: const RouteSettings(
        name: '/demo-dialog',
        arguments: <String, Object?>{
          'token': 'dialog-secret-token',
          'source': 'state-tab',
        },
      ),
      builder: (dialogContext) => AlertDialog(
        title: const Text('Demo Popup Dialog'),
        content: const Text(
          'This PopupRoute carries sensitive route arguments that Boya redacts '
          'before storing the RouteBoyaEvent.',
        ),
        actions: <Widget>[
          FilledButton(
            key: const Key('btn_close_popup'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _triggerFlutterError() {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: StateError('Demo FlutterError (password: hidden-pass)'),
        stack: StackTrace.current,
        library: 'boya_example',
      ),
    );
  }

  void _triggerManualError() {
    Boya.instance.recordError(
      ArgumentError('Manual demo error (access_token=manual-secret-token)'),
      stackTrace: StackTrace.current,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        _LiveStateCard(
          authBloc: context.read<AuthBloc>(),
          counterCubit: context.read<CounterCubit>(),
        ),
        const SizedBox(height: 16),
        const _SectionHeader(title: 'BLoC & Cubit'),
        const SizedBox(height: 8),
        _ActionButton(
          key: const Key('btn_bloc_login'),
          label: 'AuthBloc: Sign In (Secret toString)',
          onPressed: () =>
              context.read<AuthBloc>().add(const AuthSignInRequested()),
        ),
        _ActionButton(
          key: const Key('btn_bloc_logout'),
          label: 'AuthBloc: Sign Out',
          onPressed: () =>
              context.read<AuthBloc>().add(const AuthSignOutRequested()),
        ),
        _ActionButton(
          key: const Key('btn_cubit_increment'),
          label: 'CounterCubit: Increment',
          onPressed: () => context.read<CounterCubit>().increment(),
        ),
        const SizedBox(height: 16),
        const _SectionHeader(title: 'Routes & Popups'),
        const SizedBox(height: 8),
        _ActionButton(
          key: const Key('btn_open_popup'),
          label: 'Open PopupRoute Dialog',
          onPressed: () => unawaited(_openPopupDialog(context)),
        ),
        _ActionButton(
          key: const Key('btn_state_push_detail'),
          label: 'Push State Branch Detail',
          onPressed: () => unawaited(context.push('/state/detail')),
        ),
        const SizedBox(height: 16),
        const _SectionHeader(title: 'Errors & Logs'),
        const SizedBox(height: 8),
        _ActionButton(
          key: const Key('btn_flutter_error'),
          label: 'Trigger FlutterError',
          onPressed: _triggerFlutterError,
        ),
        _ActionButton(
          key: const Key('btn_manual_error'),
          label: 'Manual recordError',
          onPressed: _triggerManualError,
        ),
        _ActionButton(
          key: const Key('btn_log_info'),
          label: 'Log Info',
          onPressed: () => Boya.instance.info(
            'User opened diagnostics panel',
            tag: 'demo',
            metadata: const <String, Object?>{
              'screen': 'state-demo',
              'api_key': 'log-secret-api-key',
            },
          ),
        ),
        _ActionButton(
          key: const Key('btn_log_warning'),
          label: 'Log Warning',
          onPressed: () => Boya.instance.warning(
            'Cache nearing soft limit (token=warn-secret-token)',
            tag: 'cache',
            metadata: const <String, Object?>{'entries': 420},
          ),
        ),
        _ActionButton(
          key: const Key('btn_log_error'),
          label: 'Log Error',
          onPressed: () => Boya.instance.error(
            'Background sync failed',
            tag: 'sync',
            metadata: const <String, Object?>{
              'password': 'sync-secret-password',
              'attempt': 3,
            },
          ),
        ),
      ],
    );
  }
}

/// Simple sub-route used to verify `StatefulShellRoute` and Back handling.
final class BranchDetailScreen extends StatelessWidget {
  /// Creates a [BranchDetailScreen].
  const BranchDetailScreen({
    required this.title,
    required this.scope,
    super.key,
  });

  /// Heading displayed on the detail screen.
  final String title;

  /// Navigator scope associated with the owning branch.
  final String scope;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'Scope: $scope',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              const Text(
                'Open Boya Inspector and press system Back to verify Boya '
                'pops before this branch route.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () => context.pop(),
                child: const Text('Pop Detail'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.message, required this.isBusy});

  final String message;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: <Widget>[
          if (isBusy) ...<Widget>[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

final class _LiveStateCard extends StatelessWidget {
  const _LiveStateCard({
    required this.authBloc,
    required this.counterCubit,
  });

  final AuthBloc authBloc;
  final CounterCubit counterCubit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          BlocBuilder<AuthBloc, AuthState>(
            bloc: authBloc,
            builder: (context, state) {
              final label = switch (state) {
                AuthUnauthenticated() => 'AuthBloc: Signed out',
                AuthAuthenticated(:final user) =>
                  'AuthBloc: Signed in as $user (secrets masked)',
              };
              return Text(label, style: Theme.of(context).textTheme.bodyMedium);
            },
          ),
          const SizedBox(height: 4),
          BlocBuilder<CounterCubit, int>(
            bloc: counterCubit,
            builder: (context, count) {
              return Text(
                'CounterCubit: $count',
                style: Theme.of(context).textTheme.bodyMedium,
              );
            },
          ),
        ],
      ),
    );
  }
}

final class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
    );
  }
}

final class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
          child: Text(label),
        ),
      ),
    );
  }
}
