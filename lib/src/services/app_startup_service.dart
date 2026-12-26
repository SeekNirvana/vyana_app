import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

/// Keeps the heavyweight model runtime initialisation off the first
/// Flutter frame and shared across the guide services. Ported from the
/// SeekNirvana app's on-device AI stack.
class AppStartupService {
  AppStartupService._();

  static final AppStartupService instance = AppStartupService._();

  Future<void>? _initialization;
  Object? _lastError;
  StackTrace? _lastStackTrace;

  Object? get lastError => _lastError;
  StackTrace? get lastStackTrace => _lastStackTrace;

  Future<void> ensureInitialized() {
    if (_lastError != null) {
      _initialization = null;
    }

    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      // Engines are opt-in: this one runs `.litertlm` files.
      await FlutterEdgeAi.initialize(
        inferenceEngines: const [LiteRtLmEngine()],
      ).timeout(const Duration(seconds: 20));
      _lastError = null;
      _lastStackTrace = null;
      debugPrint('[AppStartupService] model runtime ready');
    } catch (error, stackTrace) {
      _lastError = error;
      _lastStackTrace = stackTrace;
      debugPrint('[AppStartupService] model runtime init failed: $error');
      debugPrint('$stackTrace');
      rethrow;
    }
  }
}
