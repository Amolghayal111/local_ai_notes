import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

import '../logging/app_logger.dart';

/// Installs global error hooks that log only privacy-safe diagnostics and show
/// a calm fallback UI instead of a red error screen in release builds.
class AppErrorHandler {
  const AppErrorHandler({required this.logger});

  final AppLogger logger;

  void install() {
    FlutterError.onError = (FlutterErrorDetails details) {
      logger.error(
        'flutter.error',
        details.exception,
        details.stack ?? StackTrace.empty,
        data: const {'phase': 'framework'},
      );
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      logger.error(
        'platform.unhandled_error',
        error,
        stack,
        data: const {'phase': 'platform'},
      );
      return true;
    };

    ErrorWidget.builder = (FlutterErrorDetails details) =>
        const AppErrorFallback();
  }
}

/// Minimal fallback shown if a widget subtree fails to build.
///
/// It intentionally contains no error details, which could include user data.
class AppErrorFallback extends StatelessWidget {
  const AppErrorFallback({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFFF4F7F5),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: DefaultTextStyle(
              style: TextStyle(fontSize: 16, color: Color(0xFF17332E)),
              textAlign: TextAlign.center,
              child: Text(
                'Something went wrong. Your notes are still on this device.',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
