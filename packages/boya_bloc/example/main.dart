import 'package:bloc/bloc.dart';
import 'package:boya_bloc/boya_bloc.dart';
import 'package:boya_core/boya_core.dart';

/// Minimal example installing [BoyaBlocObserver] as the global [Bloc.observer].
void main() {
  Boya.init(config: const BoyaConfig(enabled: true));

  Bloc.observer = BoyaBlocObserver(
    delegate: Bloc.observer,
    config: const BoyaBlocConfig(logClose: false),
  );

  Boya.reset();
}
