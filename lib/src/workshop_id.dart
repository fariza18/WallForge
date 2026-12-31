final _workshopId = RegExp(r'^\d{5,20}$');

/// 从搜索框输入中识别创意工坊作品 ID。
///
/// 接受纯数字 ID，或 `steamcommunity.com` 的作品链接（`?id=xxx`）。
/// 识别失败返回 null，调用方应回退到普通关键词搜索。
String? parseWorkshopId(String raw) {
  final text = raw.trim();
  if (_workshopId.hasMatch(text)) return text;
  if (!text.contains('id=')) return null;
  final uri = Uri.tryParse(
    text.contains('://') ? text : 'https://$text',
  );
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  if (host != 'steamcommunity.com' &&
      !host.endsWith('.steamcommunity.com')) {
    return null;
  }
  final id = uri.queryParameters['id'];
  return id != null && _workshopId.hasMatch(id) ? id : null;
}
