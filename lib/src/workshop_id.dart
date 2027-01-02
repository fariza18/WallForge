final _digits = RegExp(r'^\d{1,19}$');

enum WorkshopSearchMode {
  name('名称', '搜索作品名称'),
  id('ID', '输入工坊作品 ID'),
  author('作者', '搜索作者昵称或 SteamID64');

  const WorkshopSearchMode(this.label, this.hint);
  final String label;
  final String hint;
}

String? parseWorkshopId(String raw) {
  final text = raw.trim();
  if (!_digits.hasMatch(text)) return null;
  final value = int.tryParse(text);
  return value != null && value > 0 ? '$value' : null;
}
