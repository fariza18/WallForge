import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'models/workshop_item.dart';
import 'services/workshop_repository.dart';
import 'viewer.dart' show Details;

class WallpaperSheetCard extends StatelessWidget {
  const WallpaperSheetCard({
    super.key,
    required this.item,
    required this.busy,
    required this.preview,
    required this.metadata,
  });

  static final _repo = WorkshopRepository();
  final Map item;
  final bool busy;
  final Widget preview;
  final List<Widget> metadata;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                preview,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 32),
                        child: Text(
                          item['title'] as String? ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...metadata,
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SizedBox.square(
              dimension: 42,
              child: IconButton(
                tooltip: '作品详情',
                padding: const EdgeInsets.fromLTRB(13, 8, 8, 13),
                icon: const Icon(Icons.info_outline_rounded, size: 21),
                color: colors.primary,
                onPressed: busy
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Details.local(item, _repo),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WallpaperSheetHeader extends StatelessWidget {
  const WallpaperSheetHeader({
    super.key,
    required this.item,
    required this.type,
    required this.icon,
    required this.busy,
  });
  final Map item;
  final String type;
  final IconData icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final cover = item['cover'] as String? ?? '';
    return WallpaperSheetCard(
      item: item,
      busy: busy,
      preview: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: SizedBox(
          width: 66,
          height: 76,
          child: cover.isEmpty
              ? Icon(icon, size: 30, color: colors.primary)
              : Image.file(
                  File(cover),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Icon(icon, color: colors.primary),
                ),
        ),
      ),
      metadata: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                type,
                style: TextStyle(
                  fontSize: 11,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
            Text(
              formatMB(item['size'] as int? ?? 0),
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ],
    );
  }
}

class WallpaperControlGroup extends StatelessWidget {
  const WallpaperControlGroup({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    borderRadius: BorderRadius.circular(15),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );
}
