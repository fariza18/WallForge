import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'bridge.dart';

const releaseApiUrl =
    'https://api.github.com/repos/feiniaonn/WallForge/releases/latest';
const releasesPageUrl = 'https://github.com/feiniaonn/WallForge/releases';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestTag,
    required this.releaseUrl,
    required this.notes,
    required this.hasUpdate,
  });

  final String currentVersion;
  final String latestTag;
  final String releaseUrl;
  final String notes;
  final bool hasUpdate;
}

final ValueNotifier<AppUpdateInfo?> latestAppUpdate =
    ValueNotifier<AppUpdateInfo?>(null);

Future<AppUpdateInfo?>? _inFlightCheck;

List<int>? _parseSemver(String raw) {
  var text = raw.trim();
  if (text.isEmpty) return null;
  final paren = text.indexOf('(');
  if (paren >= 0) text = text.substring(0, paren).trim();
  final plus = text.indexOf('+');
  if (plus >= 0) text = text.substring(0, plus).trim();
  final dash = text.indexOf('-');
  if (dash >= 0) text = text.substring(0, dash).trim();
  if (text.startsWith('v') || text.startsWith('V')) {
    text = text.substring(1).trim();
  }
  if (text.isEmpty) return null;
  final parts = text.split('.');
  if (parts.length < 2 || parts.length > 4) return null;
  final nums = <int>[];
  for (final part in parts) {
    final value = int.tryParse(part);
    if (value == null || value < 0) return null;
    nums.add(value);
  }
  return nums;
}

bool isNewerVersion(String current, String latest) {
  final cur = _parseSemver(current);
  final next = _parseSemver(latest);
  if (cur == null || next == null) return false;
  final length = cur.length > next.length ? cur.length : next.length;
  for (var i = 0; i < length; i++) {
    final a = i < cur.length ? cur[i] : 0;
    final b = i < next.length ? next[i] : 0;
    if (b != a) return b > a;
  }
  return false;
}

String _safeReleaseUrl(Object? raw) {
  final value = raw is String ? raw.trim() : '';
  final uri = Uri.tryParse(value);
  if (uri != null &&
      uri.scheme.toLowerCase() == 'https' &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      uri.host.toLowerCase() == 'github.com' &&
      uri.pathSegments.length >= 2 &&
      uri.pathSegments[0] == 'feiniaonn' &&
      uri.pathSegments[1] == 'WallForge' &&
      uri.pathSegments.every((seg) => seg != '..' && seg != '.')) {
    return value;
  }
  return releasesPageUrl;
}

Future<AppUpdateInfo?> checkAppUpdate({
  bool force = false,
  Dio? client,
  Future<String?> Function()? readVersion,
}) {
  if (!force &&
      client == null &&
      Platform.environment.containsKey('FLUTTER_TEST')) {
    return Future.value(null);
  }
  if (!force && latestAppUpdate.value != null) {
    return Future.value(latestAppUpdate.value);
  }
  if (!force && _inFlightCheck != null) return _inFlightCheck!;
  late final Future<AppUpdateInfo?> task;
  task = () async {
    try {
      return await _performCheck(client: client, readVersion: readVersion);
    } finally {
      if (identical(_inFlightCheck, task)) _inFlightCheck = null;
    }
  }();
  if (!force) _inFlightCheck = task;
  return task;
}

Future<AppUpdateInfo?> _performCheck({
  Dio? client,
  Future<String?> Function()? readVersion,
}) async {
  final current =
      (await (readVersion?.call() ??
              channel.invokeMethod<String>('appVersion')))
          ?.trim() ??
      '';
  if (current.isEmpty) return null;

  final ownClient = client == null;
  final dio =
      client ??
      Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          headers: const {
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'WallForge-Android',
          },
        ),
      );
  try {
    final response = await dio.get<Object?>(releaseApiUrl);
    final data = response.data;
    if (data is! Map) return null;
    final tag = (data['tag_name'] as String? ?? '').trim();
    if (tag.isEmpty) return null;
    final info = AppUpdateInfo(
      currentVersion: current,
      latestTag: tag,
      releaseUrl: _safeReleaseUrl(data['html_url']),
      notes: (data['body'] as String? ?? '').trim(),
      hasUpdate: isNewerVersion(current, tag),
    );
    latestAppUpdate.value = info;
    return info;
  } finally {
    if (ownClient) dio.close();
  }
}

Future<void> openReleasePage(String url) =>
    channel.invokeMethod<void>('openExternalUrl', {'url': url});
