import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;

import '../filters.dart';
import '../models/workshop_item.dart';
import '../models/workshop_rating.dart';
import 'bridge.dart';
import 'app_log.dart';

part 'workshop_author_search.dart';

typedef Results = ({List<WorkshopItem> items, int pages});

class WorkshopRepository {
  static int _nextQuery = 0;

  WorkshopRepository({
    Dio? client,
    this.hedgeDelay = const Duration(milliseconds: 900),
    this.preferredSource,
    this.onSourceChanged,
  }) : _dio = client ?? _newDio(),
       _stickySource = preferredSource;

  final Duration hedgeDelay;
  final String? preferredSource;
  final ValueChanged<String>? onSourceChanged;
  String? _stickySource;
  String? _communitySessionId;
  final Map<String, AuthorSearchResult> _authorSearchCache = {};
  final Map<String, String> _authorCache = {};
  final Map<String, String?> _vanityCache = {};
  bool _useSteam = false;
  bool _lastOnline = false;
  bool _steamFallbackToWeb = false;
  bool get _online => snapshot.value['auth'] == 'ready';
  bool get canPipeline => _useSteam && _online;
  final Dio _dio;

  void _rememberSource(String source) {
    if (_stickySource == source) return;
    _stickySource = source;
    onSourceChanged?.call(source);
  }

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
    final steamId = id.trim();
    if (_authorCache.containsKey(steamId)) return _authorCache[steamId];
    if (!RegExp(r'^\d+$').hasMatch(steamId)) return null;
    try {
      final name = await logOperation(LogEvent.author, () async {
        if (_online) {
          try {
            final name = await channel.invokeMethod<String>('workshopAuthor', {
              'id': steamId,
            });
            if (name?.trim().isNotEmpty == true) return name!.trim();
          } on Exception {
            // Public profiles remain available when the Steam session is offline.
          }
        }
        final response = await _dio.get<String>(
          'https://steamcommunity.com/profiles/$steamId/',
          queryParameters: const {'xml': '1'},
          options: Options(connectTimeout: const Duration(seconds: 8)),
        );
        return _steamProfileNickname(response.data ?? '');
      });
      if (name != null) _authorCache[steamId] = name;
      return name;
    } on Exception {
      return null;
    }
  }

  static Future<List<Map>> _publishedFiles(
    Dio dio,
    List<String> ids, {
    CancelToken? token,
  }) async {
    final result = await dio.post<Map<String, dynamic>>(
      'https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/',
      cancelToken: token,
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.json,
      ),
      data: {
        'itemcount': ids.length,
        for (final (index, id) in ids.indexed) 'publishedfileids[$index]': id,
      },
    );
    final entries = result.data?['response']?['publishedfiledetails'] as List?;
    return [
      for (final row in entries?.whereType<Map>() ?? const <Map>[])
        if (row['result'] == 1 &&
            row['consumer_app_id'] == 431960 &&
            row['banned'] != true &&
            row['banned'] != 1 &&
            ids.contains('${row['publishedfileid']}'))
          row,
    ];
  }

  Future<WorkshopItem?> lookupItem(String id, CancelToken token) async {
    return (await lookupItems([id], token))[id];
  }

  Future<Map<String, WorkshopItem>> lookupItems(
    List<String> ids,
    CancelToken token,
  ) async {
    final rows = await _publishedFiles(_dio, ids, token: token);
    return {
      for (final row in rows)
        '${row['publishedfileid']}': WorkshopItem.fromSteam({
          ...Map<String, dynamic>.from(row),
          'short_description': row['description'],
        }, const {}),
    };
  }

  static Future<Map<String, String>> previewUrls(List<String> ids) async {
    final dio = _newDio();
    try {
      return {
        for (final row in await _publishedFiles(dio, ids))
          if (row['preview_url'] is String)
            '${row['publishedfileid']}': row['preview_url'] as String,
      };
    } finally {
      dio.close();
    }
  }

  Future<Map> _steamPage(String method, Map args, CancelToken token) async {
    if (token.isCancelled) throw token.cancelError!;
    final id = ++_nextQuery;
    var pending = true;
    unawaited(
      token.whenCancel.then((_) async {
        if (pending) {
          await channel
              .invokeMethod<void>('cancelWorkshopQuery', {'requestId': id})
              .catchError((Object _) {});
        }
      }),
    );
    try {
      final result = await channel.invokeMapMethod<String, dynamic>(method, {
        'requestId': id,
        ...args,
      });
      if (token.isCancelled) throw token.cancelError!;
      if (result == null) {
        throw PlatformException(code: 'WORKSHOP_NETWORK', message: '无法读取工坊作品');
      }
      return result;
    } finally {
      pending = false;
    }
  }

  Future<Results> subscriptions(
    int page,
    bool byUpdate,
    CancelToken token,
  ) async {
    final data = await _steamPage('workshopSubscriptions', {
      'page': page,
      'byUpdate': byUpdate,
    }, token);
    return _decodePage(data, page);
  }

  Future<Results> browse(
    String query,
    Filters filters,
    Ranking sort,
    int page,
    CancelToken token, {
    int perPage = 50,
  }) async {
    final required = filters.requiredTags, excluded = filters.excludedTags;
    if (filters.empty) return (items: <WorkshopItem>[], pages: 0);
    final clientOnly = sort == Ranking.votes || filters.mobileOnly;
    final onlineNow = _online;
    if (onlineNow != _lastOnline) _steamFallbackToWeb = false;
    _lastOnline = onlineNow;
    if (page == 1 && onlineNow) _steamFallbackToWeb = false;
    _useSteam =
        clientOnly ||
        (onlineNow && !_steamFallbackToWeb) ||
        _stickySource == 'steam';

    Future<Map> steam(CancelToken activeToken) => _steamPage('workshopQuery', {
      'query': query,
      'page': page,
      if (perPage != 50) 'perPage': perPage,
      'sort': sort.key,
      'days': sort.days,
      'mobileOnly': filters.mobileOnly,
      'required': required,
      'excluded': excluded,
    }, activeToken);

    Future<Map> community(CancelToken webToken) =>
        logOperation(LogEvent.webQuery, () async {
          final uri = Uri.https('steamcommunity.com', '/workshop/browse/', {
            'appid': '431960',
            'p': '$page',
            'num_per_page': '$perPage',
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
          final decoded = await compute(_decodeBrowse, (
            response.data!,
            sort,
            page,
          ));
          if (webToken.isCancelled) throw webToken.cancelError!;
          return decoded;
        });

    if (token.isCancelled) throw token.cancelError!;
    final result = Completer<({Map data, bool fromSteam})>();
    CancelToken? steamToken, webToken;
    var oneFailed = false;
    var usingLogin = onlineNow;
    Timer? hedge;

    void cancelAttempts() {
      hedge?.cancel();
      steamToken?.cancel();
      webToken?.cancel();
      steamToken = webToken = null;
    }

    void start(bool fromSteam) {
      if (result.isCompleted || token.isCancelled) return;
      if (fromSteam ? steamToken != null : clientOnly || webToken != null) {
        return;
      }
      final attempt = CancelToken();
      bool obsolete() =>
          result.isCompleted || attempt.isCancelled || token.isCancelled;
      if (fromSteam) {
        steamToken = attempt;
        _useSteam = true;
      } else {
        webToken = attempt;
      }
      final request = fromSteam ? steam(attempt) : community(attempt);
      unawaited(
        request.then(
          (value) {
            if (obsolete()) return;
            result.complete((data: value, fromSteam: fromSteam));
          },
          onError: (Object error, StackTrace stack) {
            if (obsolete()) return;
            // A rejected hedge must not cancel an already running primary.
            final otherStarted = (fromSteam ? webToken : steamToken) != null;
            final retryable = fromSteam
                ? error is PlatformException && error.code == 'WORKSHOP_NETWORK'
                : error is FormatException ||
                      (error is DioException && canRetryCommunity(error));
            if (clientOnly || oneFailed || (!otherStarted && !retryable)) {
              result.completeError(error, stack);
              return;
            }
            oneFailed = true;
            hedge?.cancel();
            if (!otherStarted) start(!fromSteam);
          },
        ),
      );
    }

    void startPreferred(bool preferSteam) {
      start(preferSteam);
      if (!clientOnly &&
          hedgeDelay > Duration.zero &&
          (preferSteam || !_steamFallbackToWeb)) {
        hedge = Timer(hedgeDelay, () => start(!preferSteam));
      }
    }

    void onLogin() {
      if (usingLogin || !_online || token.isCancelled || result.isCompleted) {
        return;
      }
      usingLogin = true;
      _lastOnline = true;
      cancelAttempts();
      oneFailed = false;
      unawaited(logEvent(LogEvent.onlineQuery, page: page));
      startPreferred(true);
    }

    if (!onlineNow) snapshot.addListener(onLogin);
    unawaited(
      token.whenCancel.then((error) {
        if (result.isCompleted) return;
        cancelAttempts();
        result.completeError(error, StackTrace.current);
      }),
    );
    startPreferred(_useSteam);
    final Map data;
    try {
      final winner = await result.future;
      if (token.isCancelled) throw token.cancelError!;
      data = winner.data;
      _useSteam = winner.fromSteam;
      if (_useSteam) {
        steamToken = null;
        _steamFallbackToWeb = false;
      } else {
        webToken = null;
        _steamFallbackToWeb = _online;
      }
      if (!clientOnly) _rememberSource(_useSteam ? 'steam' : 'web');
    } finally {
      if (!onlineNow) snapshot.removeListener(onLogin);
      cancelAttempts();
    }
    return _decodePage(data, page, filters);
  }

  static Results _decodePage(Map data, int page, [Filters? filters]) {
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
        .where(
          (item) => filters?.accepts(item.tags) ?? types.containsKey(item.type),
        )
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

  Future<String> _steamDescription(String id, CancelToken token) async {
    if (token.isCancelled) throw token.cancelError!;
    final requestId = ++_nextQuery;
    var pending = true;
    unawaited(
      token.whenCancel.then((_) async {
        if (pending) {
          await channel
              .invokeMethod<void>('cancelWorkshopQuery', {
                'requestId': requestId,
              })
              .catchError((Object _) {});
        }
      }),
    );
    try {
      final text = await channel.invokeMethod<String>('workshopDescription', {
        'requestId': requestId,
        'id': id,
      });
      if (token.isCancelled) throw token.cancelError!;
      if (text == null) {
        throw PlatformException(code: 'WORKSHOP_NETWORK', message: '无法读取作品详情');
      }
      return text;
    } on PlatformException {
      if (token.isCancelled) throw token.cancelError!;
      rethrow;
    } finally {
      pending = false;
    }
  }

  Future<String> _webDescription(String id, CancelToken token) async {
    final response = await _dio.get<String>(
      'https://steamcommunity.com/sharedfiles/filedetails/',
      queryParameters: {'id': id, 'l': 'schinese'},
      cancelToken: token,
      options: Options(connectTimeout: const Duration(seconds: 5)),
    );
    return compute(_decodeDescription, response.data!);
  }

  Future<String> description(String id, CancelToken token) =>
      logOperation(LogEvent.details, () async {
        final preferSteam = _online || _useSteam || _stickySource == 'steam';
        if (preferSteam) {
          try {
            return await _steamDescription(id, token);
          } on PlatformException {
            if (token.isCancelled) throw token.cancelError!;
            return _webDescription(id, token);
          } on MissingPluginException {
            return _webDescription(id, token);
          }
        }
        try {
          return await _webDescription(id, token);
        } on DioException catch (error) {
          if (token.isCancelled || !canRetryCommunity(error)) rethrow;
          return _steamDescription(id, token);
        }
      });

  Future<WorkshopRating?> rating(String id, CancelToken token) async {
    try {
      final data = await _steamPage('workshopItemRating', {'id': id}, token);
      if (token.isCancelled) throw token.cancelError!;
      return WorkshopRating.fromMap(data);
    } on Exception {
      if (token.isCancelled) throw token.cancelError!;
      return null;
    }
  }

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

String? _steamProfileNickname(String xml) {
  final content = RegExp(
    r'<steamID\b[^>]*>(.*?)</steamID>',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(xml)?.group(1);
  if (content == null) return null;
  final cdata = RegExp(
    r'^\s*<!\[CDATA\[(.*)\]\]>\s*$',
    dotAll: true,
  ).firstMatch(content)?.group(1);
  final nickname = cdata ?? html.parseFragment(content).text?.trim() ?? '';
  return nickname.isEmpty ? null : nickname;
}
