import 'package:material_ui/material_ui.dart';

import 'cover.dart';
import 'layout_settings.dart';
import 'models/workshop_item.dart';

class WorkshopTiles extends StatelessWidget {
  const WorkshopTiles({
    super.key,
    required this.items,
    required this.open,
    this.unavailable,
  });

  final List<WorkshopItem> items;
  final ValueChanged<WorkshopItem> open;
  final Widget? Function(WorkshopItem)? unavailable;

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final layout = browseLayoutSettings.value;
    final columns = landscape
        ? layout.landscapeColumns
        : layout.portraitColumns;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(16, landscape ? 3 : 0, 16, 0),
      sliver: SliverGrid.builder(
        gridDelegate: WorkshopGrid(items.length, columns, landscape, null),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return unavailable?.call(item) ??
              WallpaperTile(
                item,
                key: ValueKey(item.id),
                compact: !landscape && columns >= 4,
                onTap: () => open(item),
              );
        },
      ),
    );
  }
}
