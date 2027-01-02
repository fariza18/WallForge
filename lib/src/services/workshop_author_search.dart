part of 'workshop_repository.dart';

typedef AuthorFilesResult = ({
  List<WorkshopItem> items,
  int pages,
  bool incomplete,
});

class WorkshopAuthorCandidate {
  const WorkshopAuthorCandidate({
    required this.name,
    this.steamId,
    this.vanity,
    this.avatarUrl = '',
  });

  final String name;
  final String? steamId;
  final String? vanity;
  final String avatarUrl;
}

class AuthorSearchResult {
  const AuthorSearchResult({required this.authors, required this.hasMore});

  final List<WorkshopAuthorCandidate> authors;
  final bool hasMore;
}

extension WorkshopAuthorSearch on WorkshopRepository {
  Future<String> _ensureCommunitySession(
    String query,
    CancelToken token,
  ) async {
    final cached = _communitySessionId;
    if (cached != null && cached.isNotEmpty) return cached;
    final response = await _dio.get<String>(
      'https://steamcommunity.com/search/users/',
      queryParameters: {'q': query, 'l': 'schinese'},
      cancelToken: token,
      options: Options(connectTimeout: const Duration(seconds: 8)),
    );
    final cookies = response.headers['set-cookie'] ?? const <String>[];
    for (final raw in cookies) {
      final match = RegExp(r'sessionid=([^;\s]+)').firstMatch(raw);
      if (match != null) {
        final sid = match.group(1)!;
        _communitySessionId = sid;
        return sid;
      }
    }
    throw const FormatException('无法初始化 Steam 社区搜索会话，请稍后重试');
  }

  Future<AuthorSearchResult> searchAuthors(
    String query,
    int page,
    CancelToken token,
  ) async {
    final key = '${query.toLowerCase()}#$page';
    final cached = _authorSearchCache[key];
    if (cached != null) return cached;
    Future<Response<Object?>> request(String sid) => _dio.get<Object?>(
      'https://steamcommunity.com/search/SearchCommunityAjax',
      queryParameters: {
        'text': query,
        'filter': 'users',
        'sessionid': sid,
        'steamid_user': '',
        'page': '$page',
      },
      cancelToken: token,
      options: Options(
        responseType: ResponseType.json,
        connectTimeout: const Duration(seconds: 8),
        headers: {
          'Cookie': 'sessionid=$sid',
          'X-Requested-With': 'XMLHttpRequest',
          'Referer': 'https://steamcommunity.com/search/users/',
        },
      ),
    );
    Future<Map<dynamic, dynamic>?> fetchWithSession() async {
      final sid = await _ensureCommunitySession(query, token);
      final response = await request(sid);
      var body = response.data;
      if (body is String) body = jsonDecode(body);
      return body is Map ? body : null;
    }

    Map<dynamic, dynamic>? body;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        body = await fetchWithSession();
        if (body != null && body['success'] == 1) break;
        _communitySessionId = null;
      } on DioException catch (e) {
        if (token.isCancelled) rethrow;
        _communitySessionId = null;
        if (e.response?.statusCode == 429) {
          throw const FormatException('Steam 搜索过于频繁，请稍后重试');
        }
        if (attempt == 1) rethrow;
      } on FormatException {
        _communitySessionId = null;
        if (attempt == 1) rethrow;
      }
    }
    if (body == null || body['success'] != 1) {
      throw const FormatException('搜索作者失败，请稍后重试');
    }
    final total = int.tryParse('${body['search_result_count'] ?? 0}') ?? 0;
    final snippet = body['html'] as String? ?? '';
    final authors = parseAuthorSearchHtml(snippet);
    final result = AuthorSearchResult(
      authors: authors,
      hasMore: authors.isNotEmpty && page * 20 < total,
    );
    _authorSearchCache[key] = result;
    return result;
  }

  Future<String?> resolveAuthorVanity(String vanity, CancelToken token) async {
    final key = vanity.toLowerCase();
    if (_vanityCache.containsKey(key)) return _vanityCache[key];
    final response = await _dio.get<String>(
      'https://steamcommunity.com/id/${Uri.encodeComponent(vanity)}/',
      queryParameters: const {'xml': '1'},
      cancelToken: token,
      options: Options(connectTimeout: const Duration(seconds: 8)),
    );
    final match = RegExp(r'<steamID64>\s*(\d{17})\s*</steamID64>')
        .firstMatch(response.data ?? '');
    final steamId = match?.group(1);
    if (steamId != null) _vanityCache[key] = steamId;
    return steamId;
  }

  Future<AuthorFilesResult> authorFiles(
    String steamId,
    int page,
    CancelToken token, {
    bool continueOnWeb = false,
  }) async {
    if (_online && !continueOnWeb) {
      try {
        final data = await _steamPage('workshopAuthorFiles', {
          'steamId': steamId,
          'page': page,
          'perPage': 30,
        }, token);
        final decoded = WorkshopRepository._decodePage(data, page);
        return (items: decoded.items, pages: decoded.pages, incomplete: false);
      } on PlatformException {
        if (token.isCancelled) rethrow;
      } on MissingPluginException {
        // 测试或未注入原生通道时回退到公开网页。
      }
    }
    // 两个来源的作品范围不同，回退时从第一页重新分页。
    final webPage = continueOnWeb ? page : 1;
    final response = await _dio.get<String>(
      'https://steamcommunity.com/profiles/$steamId/myworkshopfiles/',
      queryParameters: {
        'appid': '431960',
        'p': '$webPage',
        'numperpage': '30',
        'browsefilter': 'myfiles',
        'l': 'english',
      },
      cancelToken: token,
      options: Options(connectTimeout: const Duration(seconds: 10)),
    );
    final parsed = parseAuthorFilesHtml(response.data ?? '', webPage);
    if (parsed.ids.isEmpty) {
      return (items: <WorkshopItem>[], pages: parsed.pages, incomplete: true);
    }
    final found = await lookupItems(parsed.ids, token);
    final items = <WorkshopItem>[
      for (final id in parsed.ids)
        if (found[id] case final item? when types.containsKey(item.type)) item,
    ];
    return (items: items, pages: parsed.pages, incomplete: true);
  }
}

List<WorkshopAuthorCandidate> parseAuthorSearchHtml(String snippet) {
  if (snippet.trim().isEmpty) return const [];
  final doc = html.parseFragment(snippet);
  final results = <WorkshopAuthorCandidate>[];
  for (final row in doc.querySelectorAll('.search_row')) {
    final link = row.querySelector('a.searchPersonaName');
    final href = link?.attributes['href']?.trim() ?? '';
    final name = link?.text.trim() ?? '';
    if (href.isEmpty || name.isEmpty) continue;
    final uri = Uri.tryParse(href);
    final segments =
        uri?.pathSegments.where((s) => s.isNotEmpty).toList() ??
        const <String>[];
    String? steamId;
    String? vanity;
    if (segments.length >= 2 && segments[0] == 'profiles') {
      if (RegExp(r'^\d{17}$').hasMatch(segments[1])) steamId = segments[1];
    } else if (segments.length >= 2 && segments[0] == 'id') {
      vanity = segments[1];
    }
    if (steamId == null && vanity == null) continue;
    final avatar =
        row.querySelector('.avatarMedium img')?.attributes['src']?.trim() ?? '';
    results.add(
      WorkshopAuthorCandidate(
        name: name,
        steamId: steamId,
        vanity: vanity,
        avatarUrl: avatar.startsWith('https://') ? avatar : '',
      ),
    );
  }
  return results;
}

({List<String> ids, int pages}) parseAuthorFilesHtml(String body, int page) {
  final doc = html.parse(body);
  final ids = <String>[];
  final seen = <String>{};
  for (final node in doc.querySelectorAll('[data-publishedfileid]')) {
    final appid = node.attributes['data-appid'];
    if (appid != null && appid != '431960') continue;
    final id = node.attributes['data-publishedfileid']?.trim() ?? '';
    if (RegExp(r'^\d+$').hasMatch(id) && seen.add(id)) {
      ids.add(id);
    }
  }
  var pages = page;
  final enMatch = RegExp(
    r'Showing\s+\d+\s*-\s*\d+\s+of\s+([\d,]+)\s+entries',
    caseSensitive: false,
  ).firstMatch(body);
  final zhMatch = RegExp(r'共\s*([\d,]+)\s*项条目').firstMatch(body);
  final totalRaw = (enMatch ?? zhMatch)?.group(1)?.replaceAll(',', '');
  final total = int.tryParse(totalRaw ?? '');
  if (total != null) {
    pages = total == 0 ? 1 : (total + 29) ~/ 30;
  } else if (ids.length >= 30) {
    pages = page + 1;
  } else {
    pages = page;
  }
  return (ids: ids, pages: pages);
}
