import 'package:material_ui/material_ui.dart';

import 'scene_wallpaper_sheet.dart';
import 'web_wallpaper_sheet.dart';
import 'models/workshop_item.dart';
import 'video_cover.dart';
import 'video_wallpaper_sheet.dart';

class LibraryItemTile extends StatelessWidget {
  const LibraryItemTile({
    super.key,
    required this.row,
    required this.covers,
    required this.index,
    required this.selected,
    required this.selecting,
    required this.deleting,
    required this.onToggle,
    required this.onDelete,
    required this.onPlay,
  });

  final Map row;
  final VideoCovers covers;
  final int index;
  final bool selected;
  final bool selecting;
  final bool deleting;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scene = row['type'] == 'scene';
    final web = row['type'] == 'web';
    final accent = web ? const Color(0xff9ec8ff) : scene ? const Color(0xffd0b1ff) : theme.colorScheme.primary;
    final size = row['size'] as int? ?? -1;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(15),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
      key: ValueKey(row['path']),
      contentPadding: const EdgeInsets.only(left: 14, right: 4),
      horizontalTitleGap: 10,
      leading: VideoCover(covers, index),
      title: Text(
        row['title'],
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: theme.textTheme.titleMedium?.fontSize ?? 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .13),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              web ? '网页' : scene ? '场景' : '视频',
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '工坊 ID ${row['id']} · ${formatMB(size)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
      selected: selected,
      selectedTileColor: theme.colorScheme.primaryContainer,
      trailing: selecting
          ? Checkbox(
              value: selected,
              onChanged: deleting ? null : (_) => onToggle(),
            )
          : web
          ? WebWallpaperActions(
              item: row,
              onDelete: deleting ? null : onDelete,
              coverFuture: covers.pending(index),
            )
          : scene
          ? SceneWallpaperActions(scene: row, onDelete: deleting ? null : onDelete)
          : VideoWallpaperActions(movie: row, onDelete: deleting ? null : onDelete),
      onLongPress: deleting ? null : onToggle,
      onTap: deleting
          ? null
          : () {
              if (selecting) {
                onToggle();
              } else if (web) {
                showWebWallpaperSheet(
                  context,
                  row,
                  coverFuture: covers.pending(index),
                );
              } else if (scene) {
                showSceneWallpaperSheet(context, row);
              } else {
                onPlay();
              }
            },
    ),
    ),
    );
  }
}
