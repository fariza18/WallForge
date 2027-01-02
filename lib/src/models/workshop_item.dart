import '../filters.dart';

const previewSize = 480;

String workshopPreviewUrl(String original, {int size = previewSize}) {
  final uri = Uri.tryParse(original);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'images.steamusercontent.com' ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443) {
    return original;
  }
  return '$original?ima=fit&impolicy=Letterbox&imw=$size&imh=$size&letterbox=false';
}

String formatMB(int bytes) => bytes < 0
    ? '体积未知'
    : bytes > 0 && bytes < 50000
    ? '<0.1 MB'
    : '${(bytes / 1000000).toStringAsFixed(1)} MB';

String formatStorageM(int bytes) =>
    bytes < 0 ? '体积未知' : '${(bytes / 1000000).toStringAsFixed(2)} M';

class WorkshopItem {
  WorkshopItem.fromSteam(
    Map<String, dynamic> json,
    Map<String, String> creators,
  ) : id = '${json['publishedfileid']}',
      title = json['title'] ?? '未命名作品',
      previewUrl = json['preview_url'] ?? '',
      description = json['short_description'] ?? '',
      fileSize = int.tryParse('${json['file_size']}') ?? 0,
      creatorId = '${json['creator'] ?? ''}',
      creator =
          json['creator_name'] ??
          creators['${json['creator']}'] ??
          '${json['creator'] ?? ''}',
      updatedAt = int.tryParse('${json['time_updated']}') ?? 0,
      tags = [
        for (final t in json['tags'] ?? [])
          if (t is Map) '${t['tag']}',
      ];
  final String id, title, previewUrl, description, creator, creatorId;
  late final preview = workshopPreviewUrl(previewUrl);
  final int fileSize, updatedAt;
  final List<String> tags;
  String get type => tags.where(types.containsKey).firstOrNull ?? '作品';
  String? get resolutionTag => tags.where(resolutions.containsKey).firstOrNull;
  String? get resolution => resolutions[resolutionTag];
  String get formattedSize => fileSize <= 0 ? '体积未知' : formatMB(fileSize);

  Map<String, dynamic> toCacheJson() => {
    'publishedfileid': id,
    'title': title,
    'preview_url': previewUrl,
    'short_description': description,
    'file_size': fileSize,
    'creator': creatorId,
    if (creator.isNotEmpty && creator != creatorId) 'creator_name': creator,
    'time_updated': updatedAt,
    'tags': [
      for (final tag in tags) {'tag': tag},
    ],
  };
}
