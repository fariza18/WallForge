import 'package:material_ui/material_ui.dart';

import 'models/workshop_item.dart';

class WallpaperSheetLayout extends StatelessWidget {
  const WallpaperSheetLayout({
    super.key,
    required this.item,
    required this.type,
    required this.icon,
    required this.active,
    required this.activeType,
    this.currentActive = false,
    required this.preview,
    required this.actions,
    required this.settings,
    this.error,
    this.success,
  });

  final Map item;
  final String type;
  final IconData icon;
  final bool active;
  final String activeType;
  final bool currentActive;
  final Widget preview;
  final Widget actions;
  final List<Widget> settings;
  final String? error;
  final String? success;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final screen = MediaQuery.sizeOf(context);
    final aspect = screen.height > 0 ? screen.width / screen.height : 9 / 19.5;
    final previewHeight = (screen.height * 0.22).clamp(112.0, 168.0);
    final isCurrent = active && currentActive;
    final statusLabel = isCurrent
        ? '正在桌面使用'
        : active
        ? activeType == 'web'
              ? '当前桌面为其他网页'
              : activeType == 'video'
              ? '当前桌面为其他视频'
              : '当前桌面为其他壁纸'
        : '尚未设为系统壁纸';
    final resolution = (item['resolution'] as String? ?? '').trim();
    final sizeBytes = item['size'] as int? ?? 0;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screen.height * .86),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            18 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 148,
                          maxHeight: previewHeight,
                        ),
                        child: AspectRatio(
                          aspectRatio: aspect,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF121318),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: colors.outlineVariant,
                                width: 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: preview,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              item['title'] as String? ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.primaryContainer,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        icon,
                                        size: 12,
                                        color: colors.onPrimaryContainer,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        type,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: colors.onPrimaryContainer,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (sizeBytes > 0)
                                  Text(
                                    formatMB(sizeBytes),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                if (resolution.isNotEmpty)
                                  Text(
                                    resolution,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: isCurrent
                                    ? colors.primaryContainer
                                    : colors.surface,
                                borderRadius: BorderRadius.circular(10),
                                border: isCurrent
                                    ? null
                                    : Border.all(
                                        color: colors.outlineVariant,
                                        width: 0.8,
                                      ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isCurrent
                                        ? Icons.check_circle_rounded
                                        : Icons.wallpaper_rounded,
                                    size: 14,
                                    color: isCurrent
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      statusLabel,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        height: 1.25,
                                        color: isCurrent
                                            ? colors.onPrimaryContainer
                                            : colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              actions,
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: TextStyle(fontSize: 13, color: colors.error),
                ),
              ],
              if (success != null) ...[
                const SizedBox(height: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 16,
                          color: colors.onPrimaryContainer,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            success!,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              ...settings,
            ],
          ),
        ),
      ),
    );
  }
}

class WallpaperSettingsCard extends StatelessWidget {
  const WallpaperSettingsCard({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 0.6,
                  color: colors.outlineVariant.withValues(alpha: 0.6),
                ),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }
}

class WallpaperSettingRow extends StatelessWidget {
  const WallpaperSettingRow({
    super.key,
    required this.label,
    required this.control,
    this.leading,
    this.stacked = false,
  });

  final String label;
  final Widget control;
  final Widget? leading;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final title = Text(
      label,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
    if (stacked) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [title, const SizedBox(height: 8), control],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 8)],
            Expanded(child: title),
            const SizedBox(width: 10),
            control,
          ],
        ),
      ),
    );
  }
}

ButtonStyle compactSegmentStyle(ColorScheme colors) => ButtonStyle(
  visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
  padding: const WidgetStatePropertyAll(
    EdgeInsets.symmetric(horizontal: 10, vertical: 0),
  ),
  textStyle: const WidgetStatePropertyAll(
    TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
  ),
  side: WidgetStatePropertyAll(
    BorderSide(color: colors.outlineVariant, width: 0.8),
  ),
);

class WallpaperActionRow extends StatelessWidget {
  const WallpaperActionRow({
    super.key,
    required this.busy,
    required this.onOpen,
  });

  final bool busy;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: wallpaperActionHeight,
    child: FilledButton.icon(
      style: _filledStyle,
      onPressed: busy ? null : onOpen,
      icon: busy
          ? const SizedBox.square(
              dimension: _actionIconSize,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.wallpaper_rounded, size: _actionIconSize),
      label: _ActionLabel(busy ? '正在处理' : '应用内预览设置'),
    ),
  );
}

const wallpaperActionHeight = 48.0;
const _actionIconSize = 18.0;
const _actionTextStyle = TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600);
final _actionShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(14),
);
final _filledStyle = FilledButton.styleFrom(
  minimumSize: const Size(0, wallpaperActionHeight),
  maximumSize: const Size(double.infinity, wallpaperActionHeight),
  padding: const EdgeInsets.symmetric(horizontal: 12),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  textStyle: _actionTextStyle,
  shape: _actionShape,
);

class _ActionLabel extends StatelessWidget {
  const _ActionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );
}
