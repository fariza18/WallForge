import 'package:material_ui/material_ui.dart';

import 'models/workshop_rating.dart';

class WorkshopRatingSummary extends StatelessWidget {
  const WorkshopRatingSummary(this.rating, {super.key});

  final WorkshopRating rating;

  static String _count(int value) {
    if (value >= 100000000) return '${_trim(value / 100000000)}亿';
    if (value >= 10000) return '${_trim(value / 10000)}万';
    return '$value';
  }

  static String _trim(double value) =>
      value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final stars = rating.stars;
    return Card(
      margin: const EdgeInsets.only(top: 14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                for (var star = 1; star <= 5; star++)
                  Icon(
                    stars >= star
                        ? Icons.star_rounded
                        : stars >= star - .5
                        ? Icons.star_half_rounded
                        : Icons.star_border_rounded,
                    size: 19,
                    color: rating.hasScore ? colors.tertiary : colors.outline,
                  ),
                const SizedBox(width: 7),
                Text(
                  rating.hasScore ? stars.toStringAsFixed(1) : '暂无评分',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _RatingCount('赞', rating.votesUp),
                _RatingCount('踩', rating.votesDown),
                _RatingCount('订阅', rating.subscriptions),
                _RatingCount('收藏', rating.favorited),
                _RatingCount('浏览', rating.views),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RatingCount extends StatelessWidget {
  const _RatingCount(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Text(
    '$label ${WorkshopRatingSummary._count(value)}',
    style: TextStyle(
      fontSize: 12,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
