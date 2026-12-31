import 'package:material_ui/material_ui.dart';

import 'cover.dart';
import 'filters.dart';
import 'models/workshop_item.dart';

class SubscriptionTile extends StatelessWidget {
  const SubscriptionTile(this.item, {super.key, required this.open});

  final WorkshopItem item;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final narrow = MediaQuery.sizeOf(context).width < 350;
    final radius = BorderRadius.circular(12);
    return InkWell(
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        child: Row(
          children: [
            CoverHero(
              item: item,
              borderRadius: radius,
              thumbnailWidth: 360,
              child: ClipRRect(
                borderRadius: radius,
                child: SizedBox(
                  width: narrow ? 86 : 102,
                  height: narrow ? 62 : 70,
                  child: Cover(item, thumbnailWidth: 360),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                constraints: BoxConstraints(minHeight: narrow ? 82 : 90),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: colors.outlineVariant.withValues(alpha: .54),
                      width: .7,
                    ),
                  ),
                ),
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.32,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${types[item.type]}  ·  ${item.formattedSize}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
