// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';

/// Semantic color tokens for the Boya inspector UI.
///
/// Register via [ThemeData.extensions] (done automatically by
/// [BoyaTheme.dark] and [BoyaTheme.light]).
final class BoyaColors extends ThemeExtension<BoyaColors> {
  /// Creates a complete set of semantic inspector colors.
  const BoyaColors({
    required this.httpSuccess,
    required this.httpRedirect,
    required this.httpClientError,
    required this.httpServerError,
    required this.httpPending,
    required this.categoryHttp,
    required this.categoryError,
    required this.categoryState,
    required this.categoryRoute,
    required this.categoryLog,
    required this.jsonKey,
    required this.jsonString,
    required this.jsonNumber,
    required this.jsonLiteral,
    required this.redactedMuted,
  });

  /// Returns the dark-mode semantic color tokens.
  const BoyaColors.dark()
      : httpSuccess = const Color(0xFF4ADE80),
        httpRedirect = const Color(0xFF60A5FA),
        httpClientError = const Color(0xFFFBBF24),
        httpServerError = const Color(0xFFF87171),
        httpPending = const Color(0xFF94A3B8),
        categoryHttp = const Color(0xFF38BDF8),
        categoryError = const Color(0xFFF87171),
        categoryState = const Color(0xFFC084FC),
        categoryRoute = const Color(0xFF2DD4BF),
        categoryLog = const Color(0xFF94A3B8),
        jsonKey = const Color(0xFF38BDF8),
        jsonString = const Color(0xFF4ADE80),
        jsonNumber = const Color(0xFFFBBF24),
        jsonLiteral = const Color(0xFFC084FC),
        redactedMuted = const Color(0xFF94A3B8);

  /// Returns the light-mode semantic color tokens.
  const BoyaColors.light()
      : httpSuccess = const Color(0xFF15803D),
        httpRedirect = const Color(0xFF1D4ED8),
        httpClientError = const Color(0xFFB45309),
        httpServerError = const Color(0xFFB91C1C),
        httpPending = const Color(0xFF475569),
        categoryHttp = const Color(0xFF38BDF8),
        categoryError = const Color(0xFFF87171),
        categoryState = const Color(0xFFC084FC),
        categoryRoute = const Color(0xFF2DD4BF),
        categoryLog = const Color(0xFF94A3B8),
        jsonKey = const Color(0xFF0369A1),
        jsonString = const Color(0xFF15803D),
        jsonNumber = const Color(0xFFB45309),
        jsonLiteral = const Color(0xFF7E22CE),
        redactedMuted = const Color(0xFF64748B);

  /// Color for HTTP `200`–`299` responses.
  final Color httpSuccess;

  /// Color for HTTP `300`–`399` responses.
  final Color httpRedirect;

  /// Color for HTTP `400`–`499` responses.
  final Color httpClientError;

  /// Color for HTTP `500`–`599` responses and network/timeout errors.
  final Color httpServerError;

  /// Color for in-flight HTTP requests.
  final Color httpPending;

  /// Accent color for HTTP events in the unified timeline.
  final Color categoryHttp;

  /// Accent color for error and crash events in the unified timeline.
  final Color categoryError;

  /// Accent color for state-management events in the unified timeline.
  final Color categoryState;

  /// Accent color for navigation and route events in the unified timeline.
  final Color categoryRoute;

  /// Accent color for custom log events in the unified timeline.
  final Color categoryLog;

  /// Syntax-highlighting color for JSON object keys.
  final Color jsonKey;

  /// Syntax-highlighting color for JSON string values.
  final Color jsonString;

  /// Syntax-highlighting color for JSON numeric values.
  final Color jsonNumber;

  /// Syntax-highlighting color for JSON boolean and `null` literals.
  final Color jsonLiteral;

  /// Muted foreground color used for `[REDACTED]` placeholders.
  final Color redactedMuted;

  @override
  BoyaColors copyWith({
    Color? httpSuccess,
    Color? httpRedirect,
    Color? httpClientError,
    Color? httpServerError,
    Color? httpPending,
    Color? categoryHttp,
    Color? categoryError,
    Color? categoryState,
    Color? categoryRoute,
    Color? categoryLog,
    Color? jsonKey,
    Color? jsonString,
    Color? jsonNumber,
    Color? jsonLiteral,
    Color? redactedMuted,
  }) {
    return BoyaColors(
      httpSuccess: httpSuccess ?? this.httpSuccess,
      httpRedirect: httpRedirect ?? this.httpRedirect,
      httpClientError: httpClientError ?? this.httpClientError,
      httpServerError: httpServerError ?? this.httpServerError,
      httpPending: httpPending ?? this.httpPending,
      categoryHttp: categoryHttp ?? this.categoryHttp,
      categoryError: categoryError ?? this.categoryError,
      categoryState: categoryState ?? this.categoryState,
      categoryRoute: categoryRoute ?? this.categoryRoute,
      categoryLog: categoryLog ?? this.categoryLog,
      jsonKey: jsonKey ?? this.jsonKey,
      jsonString: jsonString ?? this.jsonString,
      jsonNumber: jsonNumber ?? this.jsonNumber,
      jsonLiteral: jsonLiteral ?? this.jsonLiteral,
      redactedMuted: redactedMuted ?? this.redactedMuted,
    );
  }

  @override
  BoyaColors lerp(covariant ThemeExtension<BoyaColors>? other, double t) {
    if (other is! BoyaColors) {
      return this;
    }
    return BoyaColors(
      httpSuccess: Color.lerp(httpSuccess, other.httpSuccess, t)!,
      httpRedirect: Color.lerp(httpRedirect, other.httpRedirect, t)!,
      httpClientError: Color.lerp(httpClientError, other.httpClientError, t)!,
      httpServerError: Color.lerp(httpServerError, other.httpServerError, t)!,
      httpPending: Color.lerp(httpPending, other.httpPending, t)!,
      categoryHttp: Color.lerp(categoryHttp, other.categoryHttp, t)!,
      categoryError: Color.lerp(categoryError, other.categoryError, t)!,
      categoryState: Color.lerp(categoryState, other.categoryState, t)!,
      categoryRoute: Color.lerp(categoryRoute, other.categoryRoute, t)!,
      categoryLog: Color.lerp(categoryLog, other.categoryLog, t)!,
      jsonKey: Color.lerp(jsonKey, other.jsonKey, t)!,
      jsonString: Color.lerp(jsonString, other.jsonString, t)!,
      jsonNumber: Color.lerp(jsonNumber, other.jsonNumber, t)!,
      jsonLiteral: Color.lerp(jsonLiteral, other.jsonLiteral, t)!,
      redactedMuted: Color.lerp(redactedMuted, other.redactedMuted, t)!,
    );
  }
}

/// Adaptive Material 3 themes and typography helpers for the Boya inspector.
abstract final class BoyaTheme {
  /// Builds the compact dark-mode [ThemeData] for the Boya inspector.
  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: Color(0xFF38BDF8),
      onPrimary: Color(0xFF082F49),
      surface: Color(0xFF0F172A),
      onSurface: Color(0xFFE2E8F0),
      surfaceContainerHighest: Color(0xFF1E293B),
      outlineVariant: Color(0xFF334155),
      error: Color(0xFFF87171),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      visualDensity: VisualDensity.compact,
      scaffoldBackgroundColor: scheme.surface,
      dividerTheme: const DividerThemeData(
        space: 1,
        thickness: 1,
        color: Color(0xFF1E293B),
      ),
      extensions: const <ThemeExtension<dynamic>>[
        BoyaColors.dark(),
      ],
    );
  }

  /// Builds the compact light-mode [ThemeData] for the Boya inspector.
  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: Color(0xFF0284C7),
      onPrimary: Color(0xFFFFFFFF),
      surface: Color(0xFFF8FAFC),
      onSurface: Color(0xFF0F172A),
      surfaceContainerHighest: Color(0xFFE2E8F0),
      outlineVariant: Color(0xFFCBD5E1),
      error: Color(0xFFB91C1C),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      visualDensity: VisualDensity.compact,
      scaffoldBackgroundColor: scheme.surface,
      dividerTheme: const DividerThemeData(
        space: 1,
        thickness: 1,
        color: Color(0xFFE2E8F0),
      ),
      extensions: const <ThemeExtension<dynamic>>[
        BoyaColors.light(),
      ],
    );
  }

  /// Returns a monospace [TextStyle] with tabular figures for technical data.
  static TextStyle monoStyle(
    BuildContext context, {
    Color? color,
    double fontSize = 12,
    FontWeight? fontWeight,
  }) {
    final baseColor = color ?? Theme.of(context).colorScheme.onSurface;
    return TextStyle(
      fontFamily: 'monospace',
      fontSize: fontSize,
      height: 1.4,
      color: baseColor,
      fontWeight: fontWeight,
      fontFeatures: const <FontFeature>[
        FontFeature.tabularFigures(),
      ],
    );
  }
}
