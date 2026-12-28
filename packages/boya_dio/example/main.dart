import 'package:boya_core/boya_core.dart';
import 'package:boya_dio/boya_dio.dart';
import 'package:dio/dio.dart';

/// Minimal usage example attaching [BoyaDioInterceptor] to a [Dio] client.
void main() {
  Boya.init(config: const BoyaConfig(enabled: true));

  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
  // Attach BoyaDioInterceptor last so headers added by auth interceptors
  // are captured and redacted before storage.
  dio.interceptors.add(BoyaDioInterceptor());

  Boya.reset();
}
