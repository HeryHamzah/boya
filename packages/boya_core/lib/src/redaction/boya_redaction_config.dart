import '../constants.dart';

/// Optional custom hook used to transform the value of a sensitive key.
typedef BoyaValueTransform = Object? Function(String key, Object? value);

/// Custom regex replacement rule applied during text redaction.
final class BoyaRegexRule {
  /// Creates a regex redaction rule replacing matches with [replacement].
  const BoyaRegexRule(
    this.pattern, {
    this.replacement = BoyaConstants.redactedValue,
  });

  /// Regular expression matched against text payloads.
  final RegExp pattern;

  /// Replacement string substituted for each match.
  final String replacement;
}

/// Configuration controlling pre-storage key, regex, and depth redaction.
final class BoyaRedactionConfig {
  /// Creates a redaction configuration with secure defaults enabled.
  const BoyaRedactionConfig({
    this.includeDefaults = true,
    this.additionalKeys = const {},
    this.regexRules = const [],
    this.valueTransform,
    this.maxDepth = BoyaConstants.maxRedactionDepth,
  });

  /// Whether Boya's built-in sensitive key list is included.
  final bool includeDefaults;

  /// Extra sensitive keys normalized by lowercasing and stripping `-` and `_`.
  final Set<String> additionalKeys;

  /// Additional regex rules applied after built-in fallback redaction patterns.
  final List<BoyaRegexRule> regexRules;

  /// Optional callback invoked to transform values for matched sensitive keys.
  ///
  /// Exceptions thrown by this callback are caught and fall back to
  /// [BoyaConstants.redactedValue].
  final BoyaValueTransform? valueTransform;

  /// Maximum nesting depth traversed during structural object redaction.
  final int maxDepth;
}
