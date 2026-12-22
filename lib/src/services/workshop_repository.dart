import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;

import '../filters.dart';
import '../models/workshop_item.dart';
import 'bridge.dart';
import 'app_log.dart';

typedef Results = ({List<WorkshopItem> items, int pages});

class WorkshopRepository {
  static int _nextQuery = 0;
  WorkshopRepository({Dio? client}) : _dio = client ?? _newDio();

  bool _useSteam = false;
  bool get _online => snapshot.value['auth'] == 'ready';
  bool get canPipeline => _useSteam && _online;
  final Dio _dio;

  static Dio _newDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
        responseType: ResponseType.plain,
      ),
    );
  }

  Future<String?> author(String id) async {
    if (!_online) return null;
    try {
      return await logOperation(
        LogEvent.author,
        () => channel.invokeMethod<String>('workshopAuthor', {'id': id}),
      );
    } on Exception {
      return null;
    }
  }

  static Future<Map<String, String>> previewUrls(List<String> ids) async {
    final dio = _newDio();
    try {
      final result = await dio.post<Map<String, dynamic>>(
        'https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/',
        options: Options(contentType: Headers.formUrlEncodedContentType),
        data: {
          'itemcount': ids.length,
          for (final (index, id) in ids.indexed) 'publishedfileids[$index]': id,
        },
      );
      final entries =
          result.data?['response']?['publishedfiledetails'] as List?;
      return {
        for (final row in entries?.whereType<Map>() ?? const <Map>[])
          if (row['result'] == 1 &&
              row['consumer_app_id'] == 431960 &&
              ids.contains('${row['publishedfileid']}') &&
              row['preview_url'] is String)
            '${row['publishedfileid']}': row['preview_url'] as String,
      };
    } finally {
      dio.close();
    }
  }

  Future<Results> browse(
    String query,
    Filters filters,
    Ranking sort,
    int page,
    CancelToken token,
  ) async {
    final required = filters.requiredTags, excluded = filters.excludedTags;
    if (filters.empty) return (items: <WorkshopItem>[], pages: 0);
    final clientOnly = sort == Ranking.votes || filters.mobileOnly;
    if (page == 1) _useSteam = clientOnly || _online;
    Future<Map> steam() async {
      if (token.isCancelled) throw token.cancelError!;
      final id = ++_nextQuery;
      var pending = true;
      unawaited(
        token.whenCancel.then((_) async {
          if (pending) {
            await channel.invokeMethod<void>('cancelWorkshopQuery', {
              'requestId': id,
            });
          }
        }),
      );
      try {
        final result = await channel.invokeMapMethod<String, dynamic>(
          'workshopQuery',
          {
            'requestId': id,
            'query': query,
            'page': page,
            'sort': sort.key,
            'days': sort.days,
            'mobileOnly': filters.mobileOnly,
            'required': required,
            'excluded': excluded,
          },
        );
        if (token.isCancelled) throw token.cancelError!;
        _useSteam = true;
        return result!;
      } finally {
        pending = false;
      }
    }

    Future<Map> community(CancelToken webToken) =>
        logOperation(LogEvent.webQuery, () async {
          final uri = Uri.https('steamcommunity.com', '/workshop/browse/', {
            'appid': '431960',
            'p': '$page',
            'num_per_page': '50',
            'l': 'schinese',
            'browsesort': sort.key,
            if (sort.days != null) 'days': '${sort.days}',
            if (query.isNotEmpty) 'searchtext': query,
            if (required.isNotEmpty) 'requiredtags[]': required,
            if (excluded.isNotEmpty) 'excludedtags[]': excluded,
          });
          final response = await _dio.getUri<String>(
            uri,
            cancelToken: webToken,
            options: Options(connectTimeout: const Duration(seconds: 5)),
          );
          return compute(_decodeBrowse, (response.data!, sort, page));
        });

    Future<Map> steamFirst() async {
      try {
        return await steam();
      } on PlatformException catch (e) {
        if (clientOnly || token.isCancelled || e.code != 'WORKSHOP_NETWORK') {
          rethrow;
        }
        final data = await community(token);
        if (!token.isCancelled) _useSteam = false;
        return data;
      }
    }

    Map data;
    if (_useSteam || clientOnly) {
      data = await steamFirst();
    } else {
      final webToken = CancelToken();
      final switchToSteam = Object();
      void onLogin() {
        if (!token.isCancelled && !webToken.isCancelled && _online) {
          _useSteam = true;
          webToken.cancel(switchToSteam);
        }
      }

      if (page == 1) snapshot.addListener(onLogin);
      unawaited(
        token.whenCancel.then((_) {
          if (!webToken.isCancelled) webToken.cancel();
        }),
      );
      try {
        data = await community(webToken);
      } on DioException catch (e) {
        if (token.isCancelled) rethrow;
        if (CancelToken.isCancel(e) && identical(e.error, switchToSteam)) {
          unawaited(logEvent(LogEvent.onlineQuery, page: page));
          data = await steamFirst();
        } else {
          if (!canRetryCommunity(e)) rethrow;
          data = await steam();
        }
      } on FormatException {
        data = await steam();
      } finally {
        if (page == 1) snapshot.removeListener(onLogin);
      }
    }
    if (token.isCancelled) throw token.cancelError!;
    final creators = <String, String>{};
    for (final creator in data['creator_player_link_details'] ?? []) {
      final person = creator['public_data'];
      if (person != null) {
        creators['${person['steamid']}'] = person['persona_name'] ?? '';
      }
    }
    final rows = (data['results'] ?? []) as List;
    final items = rows
        .whereType<Map>()
        .where((e) => e['consumer_appid'] == 431960 && e['banned'] != true)
        .map(
          (e) => WorkshopItem.fromSteam(Map<String, dynamic>.from(e), creators),
        )
        .where((item) => filters.accepts(item.tags))
        .toList();
    return (items: items, pages: (data['total_pages'] as int?) ?? page);
  }

  static bool canRetryCommunity(DioException e) => switch (e.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.connectionError => true,
    DioExceptionType.badResponse => (e.response?.statusCode ?? 0) >= 500,
    DioExceptionType.unknown => switch (e.error) {
      SocketException() ||
      HandshakeException(
        message: 'Connection terminated during handshake',
      ) => true,
      HttpException(:final message) => message.startsWith('Connection closed'),
      _ => false,
    },
    _ => false,
  };

  static Map _decodeBrowse((String, Ranking, int) request) {
    final (body, sort, page) = request;
    final raw = RegExp(
      r'<script[^>]+id="valve-ssr-data"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(body)?.group(1);
    if (raw != null) {
      final cache = jsonDecode(raw)['renderContext']?['queryData'];
      if (cache is String) {
        for (final q in jsonDecode(cache)['queries'] ?? []) {
          final key = q['queryKey'];
          if (key is! List ||
              key.length < 2 ||
              key.first != 'workshop_browse') {
            continue;
          }
          final args = key[1], data = q['state']['data'];
          if (args['appid'] != 431960 ||
              args['browse_sort'] != sort.key ||
              args['page'] != page ||
              sort.days != null && args['trend_days'] != sort.days) {
            continue;
          }
          if (data is Map &&
              data['eresult'] == 1 &&
              (data['results'] is List || data['total_count'] == 0)) {
            return data;
          }
        }
      }
    }
    throw const FormatException('未能读取工坊结果，请重试或更换排序');
  }

  Future<String> description(String id, CancelToken token) =>
      logOperation(LogEvent.details, () async {
        final response = await _dio.get<String>(
          'https://steamcommunity.com/sharedfiles/filedetails/',
          queryParameters: {'id': id, 'l': 'schinese'},
          cancelToken: token,
        );
        return compute(_decodeDescription, response.data!);
      });

  static String _decodeDescription(String body) {
    final doc = html.parse(body);
    final element = doc.querySelector(
      '#highlightContent, .workshopItemDescription',
    );
    for (final br in element?.querySelectorAll('br') ?? []) {
      br.replaceWith(html.parseFragment('\n'));
    }
    return element?.text.trim() ?? '';
  }
}
