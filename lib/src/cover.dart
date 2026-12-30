import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';

import 'filters.dart';
import 'models/workshop_item.dart';
import 'services/image_cache.dart';
import 'services/app_log.dart';

class Cover extends StatefulWidget {
  const Cover(
    this.item, {
    super.key,
    this.thumbnailWidth,
    this.fit,
    this.showPlaceholder = true,
    this.interactive = true,
  });
  final WorkshopItem item;
  final int? thumbnailWidth;
  final BoxFit? fit;
  final bool showPlaceholder;
  final bool interactive;

  @override
  State<Cover> createState() => _CoverState();
}

class _CoverState extends State<Cover> {
  Timer? retryTimer;
  int attempt = 0;
  int? handledAttempt;
  bool usingOriginal = false;
  bool retriedNetwork = false;
  bool exhausted = false;
  final timer = Stopwatch()..start();
  bool loaded = false;

  bool get _hasThumbnail => widget.item.preview != widget.item.previewUrl;

  String get _currentUrl =>
      usingOriginal ? widget.item.previewUrl : widget.item.preview;

  @override
  void initState() {
    super.initState();
    if (widget.thumbnailWidth == null) {
      previewPriority.showDetail(this, widget.item);
    }
    usingOriginal =
        !_hasThumbnail || prefersOriginalPreview(widget.item.previewUrl);
  }

  @override
  void dispose() {
    if (widget.thumbnailWidth == null) previewPriority.showDetail(this, null);
    retryTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(Cover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.thumbnailWidth == null || widget.thumbnailWidth == null) &&
        (oldWidget.item != widget.item ||
            oldWidget.thumbnailWidth != widget.thumbnailWidth)) {
      previewPriority.showDetail(
        this,
        widget.thumbnailWidth == null ? widget.item : null,
      );
    }
    if (oldWidget.item.previewUrl != widget.item.previewUrl) {
      retryTimer?.cancel();
      retryTimer = null;
      usingOriginal =
          !_hasThumbnail || prefersOriginalPreview(widget.item.previewUrl);
      retriedNetwork = false;
      exhausted = false;
      handledAttempt = null;
      loaded = false;
      attempt++;
      timer
        ..reset()
        ..start();
    } else if (oldWidget.thumbnailWidth != widget.thumbnailWidth) {
      loaded = false;
    }
  }

  Future<void> retryByUser() async {
    logEvent(LogEvent.retryCover);
    retryTimer?.cancel();
    retryTimer = null;
    final targetUrl = widget.item.previewUrl;
    final currentAttempt = attempt;
    final failedUrl = _currentUrl;
    clearOriginalPreview(targetUrl);
    await discardPreview(failedUrl);
    if (!mounted ||
        widget.item.previewUrl != targetUrl ||
        attempt != currentAttempt) {
      return;
    }
    setState(() {
      usingOriginal = !_hasThumbnail;
      retriedNetwork = false;
      exhausted = false;
      handledAttempt = null;
      loaded = false;
      attempt++;
      timer
        ..reset()
        ..start();
    });
  }

  void _schedule(Duration delay, VoidCallback update) {
    if (retryTimer != null) return;
    retryTimer = Timer(delay, () {
      retryTimer = null;
      if (!mounted) return;
      setState(() {
        update();
        attempt++;
      });
    });
  }

  void _handleError(Object error) {
    if (handledAttempt == attempt) return;
    handledAttempt = attempt;
    logEvent(LogEvent.cover, error: error, timer: timer);
    final networkError = isPreviewNetworkError(error);
    if (!networkError && error is! HttpExceptionWithStatus) {
      unawaited(discardPreview(_currentUrl));
    }
    if (!usingOriginal && _hasThumbnail) {
      if (!networkError) {
        rememberOriginalPreview(widget.item.previewUrl);
        _schedule(Duration.zero, () {
          usingOriginal = true;
          retriedNetwork = false;
        });
      } else if (!retriedNetwork) {
        _schedule(const Duration(milliseconds: 500), () {
          retriedNetwork = true;
        });
      } else {
        exhausted = true;
      }
      return;
    }
    if (networkError && !retriedNetwork) {
      _schedule(const Duration(milliseconds: 500), () {
        retriedNetwork = true;
      });
    } else {
      if (_hasThumbnail && !networkError) {
        clearOriginalPreview(widget.item.previewUrl);
      }
      exhausted = true;
    }
  }

  Widget _placeholder(ColorScheme colors, double size) => Center(
    child: Icon(
      Icons.landscape_outlined,
      size: size,
      color: colors.outlineVariant,
    ),
  );

  Widget buildMissingCover(BuildContext context, Object error) {
    final colors = Theme.of(context).colorScheme;
    if (!widget.interactive) {
      return widget.showPlaceholder
          ? _placeholder(colors, 32)
          : const SizedBox.shrink();
    }
    _handleError(error);
    if (!exhausted) return _placeholder(colors, 32);
    if (widget.thumbnailWidth != null) {
      return Center(
        child: IconButton.filledTonal(
          tooltip: '重试',
          onPressed: retryByUser,
          icon: const Icon(Icons.refresh_rounded),
        ),
      );
    }
    return Center(
      child: TextButton.icon(
        onPressed: retryByUser,
        icon: const Icon(Icons.refresh_rounded, size: 20),
        label: const Text('重试'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (widget.item.previewUrl.isEmpty) {
      return Center(
        child: Icon(
          Icons.image_not_supported_outlined,
          size: 32,
          color: colors.onSurfaceVariant,
          semanticLabel: '封面不可用',
        ),
      );
    }
    final width = widget.thumbnailWidth;
    final fit = widget.fit ?? (width != null ? BoxFit.cover : BoxFit.contain);
    final url = _currentUrl;
    final provider = CachedNetworkImageProvider(
      url,
      cacheKey: url,
      cacheManager: workshopImageCache,
    );
    final ImageProvider image = width != null
        ? ResizeImage(
            provider,
            width: width,
            height: 720,
            policy: ResizeImagePolicy.fit,
          )
        : provider;
    return Image(
      key: ValueKey(attempt),
      image: image,
      gaplessPlayback: true,
      fit: fit,
      filterQuality: width != null ? FilterQuality.low : FilterQuality.medium,
      frameBuilder: (_, child, frame, _) {
        if (frame == null) {
          return widget.showPlaceholder
              ? _placeholder(colors, width != null ? 30 : 36)
              : const SizedBox.shrink();
        }
        if (!loaded) {
          loaded = true;
          if (timer.elapsedMilliseconds >= 100) {
            logEvent(LogEvent.cover, timer: timer);
          }
        }
        return child;
      },
      errorBuilder: (context, error, _) => buildMissingCover(context, error),
    );
  }
}

class CoverHero extends StatelessWidget {
  const CoverHero({
    super.key,
    required this.item,
    required this.borderRadius,
    required this.child,
    this.thumbnailWidth,
  });
  final WorkshopItem item;
  final BorderRadius borderRadius;
  final Widget child;
  final int? thumbnailWidth;

  static CoverHero? _of(BuildContext context) =>
      context.findAncestorWidgetOfExactType<CoverHero>();

  static Widget _shuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromHeroContext,
    BuildContext toHeroContext,
  ) {
    final fromHero = _of(fromHeroContext);
    final toHero = _of(toHeroContext);
    final item = toHero?.item ?? fromHero?.item;
    if (item == null) return (toHeroContext.widget as Hero).child;
    final fromRadius = fromHero?.borderRadius ?? BorderRadius.zero;
    final toRadius = toHero?.borderRadius ?? BorderRadius.zero;
    final begin = direction == HeroFlightDirection.push ? fromRadius : toRadius;
    final end = direction == HeroFlightDirection.push ? toRadius : fromRadius;
    final baseThumb = fromHero?.thumbnailWidth ?? toHero?.thumbnailWidth;
    return AnimatedBuilder(
      animation: animation,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (baseThumb != null)
              Cover(
                item,
                thumbnailWidth: baseThumb,
                showPlaceholder: false,
                interactive: false,
              ),
            Cover(
              item,
              fit: BoxFit.cover,
              showPlaceholder: baseThumb == null,
              interactive: false,
            ),
          ],
        ),
      ),
      builder: (_, child) => ClipRRect(
        borderRadius: BorderRadius.lerp(begin, end, animation.value)!,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      Hero(tag: item.id, flightShuttleBuilder: _shuttle, child: child);
}

IconData typeIcon(String type) => switch (type) {
  'Video' => Icons.play_circle_outline_rounded,
  'Web' => Icons.language_rounded,
  'Scene' => Icons.layers_outlined,
  _ => Icons.wallpaper_rounded,
};

class WallpaperTile extends StatelessWidget {
  const WallpaperTile(
    this.item, {
    super.key,
    required this.onTap,
    this.onLongPress,
    this.selected,
    this.compact = false,
  });
  final WorkshopItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool? selected;
  final bool compact;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final tight = compact || box.maxWidth < 94;
      final small = tight || box.maxWidth < 148 || box.maxHeight < 148;
      final thumbWidth = tight
          ? 256
          : small && box.maxWidth < 148
          ? 360
          : 540;
      final badge = switch (item.resolutionTag) {
        '3840 x 2160' || 'Portrait 2160 x 3840' => '4K',
        '2560 x 1440' || 'Portrait 1440 x 2560' => '1440p',
        '1920 x 1080' || 'Portrait 1080 x 1920' => '1080p',
        '1280 x 720' || 'Portrait 720 x 1280' => '720p',
        _ => null,
      };
      final type = types[item.type] ?? item.type;
      final size = item.formattedSize;
      final sizeLabel = small && item.fileSize <= 0 ? type : size;
      final inset = tight || box.maxHeight < 80
          ? 5.0
          : small
          ? 7.0
          : 10.0;
      final scaler = MediaQuery.textScalerOf(context).clamp(
        maxScaleFactor: tight ? 1.15 : 1.5,
      );
      final titleSize = small ? 11.0 : 13.0;
      final infoSize = tight ? 10.0 : (small ? 11.0 : 12.0);
      final iconSize = tight ? 12.0 : 15.0;
      const lineHeight = 1.35;
      final infoHeight = math.max(
        iconSize,
        (scaler.scale(infoSize) * lineHeight).ceilToDouble(),
      );
      final gap = small ? 2.0 : 5.0;
      final titleHeight = (scaler.scale(titleSize) * lineHeight).ceilToDouble();
      final topSpace = selected != null
          ? (tight ? 22 : 26)
          : badge != null
          ? 22
          : 0;
      final free = box.maxHeight - 2 * inset - infoHeight;
      final showTitle =
          box.maxHeight >= 60 && free >= topSpace + titleHeight + gap;
      // 横屏多列时不能让文字遮罩扩展到整张封面。
      final shadeHeight = math.min(
        box.maxHeight * .64,
        inset + infoHeight + (showTitle ? titleHeight + gap + 28 : 16),
      );
      final radius = BorderRadius.circular(
        tight
            ? 11
            : small
            ? 14
            : 18,
      );
      final dark = Theme.of(context).brightness == Brightness.dark;
      return Semantics(
        button: true,
        label: '${item.title}，$type，$size${badge == null ? '' : '，$badge'}',
        onTap: onTap,
        onLongPress: onLongPress,
        selected: selected,
        container: true,
        explicitChildNodes: true,
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          clipBehavior: Clip.antiAlias,
          borderRadius: radius,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            excludeFromSemantics: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverHero(
                  item: item,
                  borderRadius: radius,
                  thumbnailWidth: thumbWidth,
                  child: Cover(item, thumbnailWidth: thumbWidth),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: shadeHeight,
                  child: const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x00040910),
                            Color(0x23040910),
                            Color(0x93040910),
                            Color(0xc9040910),
                          ],
                          stops: [0, .16, .42, 1],
                        ),
                      ),
                    ),
                  ),
                ),
                if (selected != null)
                  Positioned(
                    top: inset,
                    left: inset,
                    child: CircleAvatar(
                      radius: tight ? 10 : 12,
                      backgroundColor: selected!
                          ? Theme.of(context).colorScheme.primary
                          : Colors.black54,
                      child: Icon(
                        selected! ? Icons.check_rounded : Icons.circle_outlined,
                        size: tight ? 17 : 21,
                        color: selected!
                            ? Theme.of(context).colorScheme.onPrimary
                            : Colors.white,
                      ),
                    ),
                  ),
                if (badge != null && free >= 22 && !(tight && selected != null))
                  Positioned(
                    top: inset,
                    right: inset,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xa0040910),
                        borderRadius: BorderRadius.circular(small ? 5 : 7),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: small ? 5 : 7,
                          vertical: small ? 2 : 3,
                        ),
                        child: Text(
                          badge,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: tight ? 10 : 11,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  bottom: inset,
                  left: inset,
                  right: inset,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showTitle) ...[
                        Text(
                          item.title,
                          textScaler: scaler,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: titleSize,
                            height: lineHeight,
                            shadows: const [
                              Shadow(blurRadius: 1, color: Colors.black87),
                              Shadow(blurRadius: 3, color: Colors.black87),
                            ],
                          ),
                        ),
                        SizedBox(height: gap),
                      ],
                      Row(
                        children: [
                          Icon(
                            typeIcon(item.type),
                            size: iconSize,
                            color: Colors.white,
                          ),
                          SizedBox(width: tight ? 2 : 4),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                small ? sizeLabel : '$type  ·  $size',
                                textScaler: scaler,
                                maxLines: 1,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: infoSize,
                                  height: lineHeight,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                ExcludeSemantics(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.09)
                              : Colors.black.withValues(alpha: 0.05),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
