import 'dart:math';

/// Monotonic, collision-resistant ID generator that stays pure Dart and Web-safe.
final class BoyaIdGenerator {
  /// Creates an ID generator seeded with a non-blocking PRNG.
  BoyaIdGenerator() : _random = _createRandom();

  final Random _random;
  int _counter = 0;

  static Random _createRandom() {
    try {
      return Random.secure();
    } on UnsupportedError {
      return Random();
    }
  }

  /// Generates a unique, non-empty, URL-safe event identifier.
  String nextId() {
    final counter = ++_counter;
    final micros = DateTime.now().toUtc().microsecondsSinceEpoch;
    final rand = _random.nextInt(0x100000).toRadixString(16).padLeft(5, '0');
    return 'boya-${micros.toRadixString(16)}-$counter-$rand';
  }
}
