import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' show ClientException;

const logChannel = MethodChannel('com.wallforge/log.v1');

enum LogEvent {
  ready,
  framework,
  asyncError,
  browse,
  prefetch,
  waitForPage,
  onlineQuery,
  author,
  webQuery,
  details,
  cover,
  coverCache,
  coverQueue,
  coverFetch,
  retryCover,
  thumbnail,
  lookup,
  avatar,
  localCover,
  autoDecode,
  softwareDecode,
  surface,
  openVideo,
  playback,
}

String _fault(Object error) => switch (error) {
  DioException(:final type, :final error) => switch (type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.sendTimeout => 'TIMEOUT',
    DioExceptionType.badCertificate => 'TLS',
    DioExceptionType.badResponse => 'HTTP',
    _ => error is TlsException ? 'TLS' : 'NETWORK',
  },
  TimeoutException() => 'TIMEOUT',
  TlsException() => 'TLS',
  HttpExceptionWithStatus() => 'HTTP',
  SocketException() || HttpException() || ClientException() => 'NETWORK',
  FileSystemException() => 'STORAGE',
  FormatException() => 'FORMAT',
  PlatformException() => 'PLATFORM',
  _ => 'OTHER',
};

// Never send exceptions, stack traces or request data across the log channel.
Future<void> logEvent(
  LogEvent event, {
  Object? error,
  int? count,
  int? page,
  Stopwatch? timer,
}) async {
  try {
    if (error is DioException && CancelToken.isCancel(error)) return;
    await logChannel.invokeMethod<void>('event', {
      'event': event.name,
      if (error != null) 'fault': _fault(error),
      if (error is DioException) 'status': error.response?.statusCode,
      if (error is HttpExceptionWithStatus) 'status': error.statusCode,
      'count': ?count,
      'page': ?page,
      'ms': ?timer?.elapsedMilliseconds,
    });
  } catch (_) {
    // A broken log channel must not generate new framework errors.
  }
}

Future<T> logOperation<T>(
  LogEvent event,
  Future<T> Function() operation,
) async {
  final timer = Stopwatch()..start();
  try {
    final result = await operation();
    unawaited(logEvent(event, timer: timer));
    return result;
  } catch (error) {
    unawaited(logEvent(event, error: error, timer: timer));
    rethrow;
  }
}

void installErrorLogging() {
  final framework = FlutterError.onError;
  FlutterError.onError = (details) {
    unawaited(logEvent(LogEvent.framework, error: details.exception));
    framework?.call(details);
  };
  final dispatcher = PlatformDispatcher.instance;
  final previous = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    unawaited(logEvent(LogEvent.asyncError, error: error));
    return previous?.call(error, stack) ?? false;
  };
}
