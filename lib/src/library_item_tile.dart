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
    required this.isWallpaper,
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
  final bool isWallpaper;
  final bool selected;
  final bool selecting;
  final bool deleting;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final wallpaperColor = dark
        ? const Color(0xff163629)
        : const Color(0xffe0f5e7);
    final cover = VideoCover(covers, index);
    final scene = row['type'] == 'scene';
    final web = row['type'] == 'web';
    final size = row['size'] as int? ?? -1;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Material(
        color: isWallpaper ? wallpaperColor : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(15),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: ValueKey(row['path']),
          contentPadding: const EdgeInsets.only(left: 14, right: 4),
          horizontalTitleGap: 10,
          leading: isWallpaper
              ? _markedCover(
                  cover,
                  dark,
                  selected ? theme.colorScheme.primaryContainer : wallpaperColor,
                )
              : cover,
          title: Text(
            row['title'],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: theme.textTheme.titleMedium?.fontSize ?? 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            'ID ${row['id']} · ${formatStorageM(size)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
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
              ? SceneWallpaperActions(
                  scene: row,
                  onDelete: deleting ? null : onDelete,
                )
              : VideoWallpaperActions(
                  movie: row,
                  onDelete: deleting ? null : onDelete,
                ),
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

  Widget _markedCover(Widget cover, bool dark, Color border) => Stack(
    clipBehavior: Clip.none,
    children: [
      cover,
      Positioned(
        right: -3,
        bottom: -3,
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: dark ? const Color(0xff65e49d) : const Color(0xff087b44),
            border: Border.all(width: 2, color: border),
          ),
          child: Icon(
            Icons.check_rounded,
            size: 14,
            color: dark ? const Color(0xff092c1a) : Colors.white,
            semanticLabel: '当前壁纸',
          ),
        ),
      ),
    ],
  );
}
