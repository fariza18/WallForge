import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:io';

import 'services/bridge.dart';
import 'video_wallpaper_preview.dart';
import 'wallpaper_sheet_header.dart';
import 'web_property_control.dart';
import 'web_wallpaper_controls.dart';
import 'wallpaper_sheet_layout.dart';

Future<void> showWebWallpaperSheet(
  BuildContext context,
  Map item, {
  Future<String?>? coverFuture,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: 460),
  builder: (_) => _WebWallpaperSheet(item: item, coverFuture: coverFuture),
);

class WebWallpaperActions extends StatelessWidget {
  const WebWallpaperActions({
    super.key,
    required this.item,
    required this.onDelete,
    this.coverFuture,
  });
  final Map item;
  final VoidCallback? onDelete;
  final Future<String?>? coverFuture;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '删除本地网页',
        onPressed: onDelete,
        icon: const Icon(Icons.delete_outline_rounded, size: 20),
      ),
      IconButton(
        tooltip: '设置轻幕壁纸',
        onPressed: () =>
            showWebWallpaperSheet(context, item, coverFuture: coverFuture),
        icon: const Icon(Icons.wallpaper_rounded, size: 20),
      ),
    ],
  );
}

class _WebWallpaperSheet extends StatefulWidget {
  const _WebWallpaperSheet({required this.item, this.coverFuture});
  final Map item;
  final Future<String?>? coverFuture;
  @override
  State<_WebWallpaperSheet> createState() => _WebWallpaperSheetState();
}

class _WebWallpaperSheetState extends State<_WebWallpaperSheet>
    with WidgetsBindingObserver {
  Map state = {};
  int stateRevision = 0;
  List<Map> properties = [];
  Map<String, Object> values = {};
  bool valuesDirty = false;
  int valuesRevision = 0;
  bool loading = true;
  bool busy = false;
  int? draftFps;
  double? draftScale;
  int? draftRotation;
  String? draftFrameMode;
  double? draftZoom;
  double? draftPanX;
  double? draftPanY;
  double? draftGyroSensitivity;
  late String coverPath = widget.item['cover'] as String? ?? '';
  bool coverLoading = false;
  String? error;
  String? success;
  Future<void> pending = Future.value();
  Timer? debounce;
  String get id => widget.item['id'] as String;

  bool get otherWebActive =>
      state['active'] == true &&
      state['activeType'] == 'web' &&
      state['id'] != id;

  int get currentFps => draftFps ?? (state['fps'] as int? ?? 30);
  double get currentScale =>
      draftScale ?? (state['scale'] as num? ?? 0.75).toDouble();
  int get currentRotation {
    final value = draftRotation ?? (state['rotation'] as num? ?? 90).toInt();
    return const {0, 90, 180, 270}.contains(value) ? value : 90;
  }

  bool get supportsParallax => state['supportsParallax'] != false;
  bool get supportsAudio => state['supportsAudio'] != false;
  bool get gyroAvailable => state['gyroAvailable'] != false;
  double get currentGyroSensitivity =>
      (draftGyroSensitivity ??
              (state['gyroSensitivity'] as num? ?? 1).toDouble())
          .clamp(0.25, 3.0);

  String get currentFrameMode {
    final value =
        draftFrameMode ?? (state['frameMode'] as String? ?? 'adaptive');
    return value == 'wide16x9' ? 'wide16x9' : 'adaptive';
  }

  double get currentZoom =>
      (draftZoom ?? (state['zoom'] as num? ?? 1).toDouble()).clamp(1.0, 2.5);
  double get currentPanX =>
      (draftPanX ?? (state['panX'] as num? ?? 0.5).toDouble()).clamp(0.0, 1.0);
  double get currentPanY =>
      (draftPanY ?? (state['panY'] as num? ?? 0.5).toDouble()).clamp(0.0, 1.0);

  String get currentNetworkMode {
    final value = state['networkMode'] as String? ?? 'off';
    return value == 'trusted' || value == 'all' ? value : 'off';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    _watchCover();
  }

  void _watchCover() {
    final future = widget.coverFuture;
    if (future == null ||
        (coverPath.isNotEmpty && File(coverPath).existsSync())) {
      return;
    }
    coverLoading = true;
    future.then(
      (saved) {
        if (!mounted) return;
        setState(() {
          coverLoading = false;
          if (saved != null && saved.isNotEmpty) {
            coverPath = saved;
            widget.item['cover'] = saved;
          }
        });
      },
      onError: (_) {
        if (mounted) setState(() => coverLoading = false);
      },
    );
  }

  @override
  void dispose() {
    debounce?.cancel();
    if (valuesDirty) unawaited(flush().catchError((Object _) {}));
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) refreshState();
  }

  Future<void> refreshState() async {
    final revision = ++stateRevision;
    try {
      final next =
          await channel.invokeMapMethod<Object?, Object?>('webWallpaperGet', {
            'id': id,
          }) ??
          {};
      if (mounted && revision == stateRevision) setState(() => state = next);
    } on PlatformException catch (e) {
      if (mounted && revision == stateRevision) {
        setState(() => error = e.message ?? '读取设置失败');
      }
    }
  }

  Future<void> load() async {
    final revision = ++stateRevision;
    try {
      final next =
          await channel.invokeMapMethod<Object?, Object?>('webWallpaperGet', {
            'id': id,
          }) ??
          {};
      final props =
          await channel.invokeListMethod<Map>('webWallpaperPropsGet', {
            'id': id,
          }) ??
          [];
      if (!mounted) return;
      setState(() {
        if (revision == stateRevision) state = next;
        properties = props;
        values = {
          for (final p in props)
            if (p['value'] != null) p['key'] as String: p['value'] as Object,
        };
        valuesDirty = false;
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = e is PlatformException ? e.message : '读取网页设置失败';
        });
      }
    }
  }

  Future<void> perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      success = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(
          () =>
              error = e is PlatformException ? e.message ?? '操作失败' : '操作失败，请重试',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> flush() {
    debounce?.cancel();
    if (!valuesDirty) return pending;
    final current = Map<String, Object>.of(values);
    final revision = valuesRevision;
    pending = pending
        .catchError((Object _) {})
        .then(
          (_) => channel.invokeMethod<void>('webWallpaperPropsSet', {
            'id': id,
            'values': current,
          }),
        );
    return pending.then((_) {
      if (revision == valuesRevision) valuesDirty = false;
    });
  }

  void change(String key, Object value) {
    setState(() {
      values[key] = value;
      valuesDirty = true;
      valuesRevision++;
      error = null;
      success = null;
    });
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 220), () async {
      try {
        await flush();
      } catch (e) {
        if (mounted) {
          setState(() => error = e is PlatformException ? e.message : '保存属性失败');
        }
      }
    });
  }

  Future<void> performance({int? fps, double? scale, int? rotation}) {
    if (otherWebActive) {
      setState(() {
        if (fps != null) draftFps = fps;
        if (scale != null) draftScale = scale;
        if (rotation != null) draftRotation = rotation;
        error = null;
        success = null;
      });
      return Future.value();
    }
    return perform(() async {
      await channel.invokeMethod<void>('webWallpaperUpdate', {
        'id': id,
        'fps': ?fps,
        'scale': ?scale,
        'rotation': ?rotation,
      });
      if (mounted) {
        setState(() {
          if (fps != null) draftFps = null;
          if (scale != null) draftScale = null;
          if (rotation != null) draftRotation = null;
          stateRevision++;
          state = {
            ...state,
            'fps': ?fps,
            'scale': ?scale,
            'rotation': ?rotation,
          };
        });
      }
    });
  }

  Future<void> updateWorkSetting({
    String? frameMode,
    double? zoom,
    double? panX,
    double? panY,
    String? networkMode,
    bool? muted,
    bool? tapEnabled,
    bool? gyroParallax,
    double? gyroSensitivity,
    bool? audioSpectrum,
  }) => perform(() async {
    try {
      await channel.invokeMethod<void>('webWallpaperUpdate', {
        'id': id,
        'frameMode': ?frameMode,
        'zoom': ?zoom,
        'panX': ?panX,
        'panY': ?panY,
        'networkMode': ?networkMode,
        'muted': ?muted,
        'tapEnabled': ?tapEnabled,
        'gyroParallax': ?gyroParallax,
        'gyroSensitivity': ?gyroSensitivity,
        'audioSpectrum': ?audioSpectrum,
      });
      if (mounted) {
        setState(() {
          if (frameMode != null) draftFrameMode = null;
          if (zoom != null) draftZoom = null;
          if (panX != null) draftPanX = null;
          if (panY != null) draftPanY = null;
          if (gyroSensitivity != null) draftGyroSensitivity = null;
          stateRevision++;
          state = {
            ...state,
            'frameMode': ?frameMode,
            'zoom': ?zoom,
            'panX': ?panX,
            'panY': ?panY,
            'networkMode': ?networkMode,
            'muted': ?muted,
            'tapEnabled': ?tapEnabled,
            'gyroParallax': ?gyroParallax,
            'gyroSensitivity': ?gyroSensitivity,
            'audioSpectrum': ?audioSpectrum,
          };
        });
      }
    } catch (_) {
      if (mounted && (zoom != null || gyroSensitivity != null)) {
        setState(() {
          if (zoom != null) draftZoom = null;
          if (gyroSensitivity != null) draftGyroSensitivity = null;
        });
      }
      rethrow;
    }
  });

  Future<void> openPreviewSettings() => perform(() async {
    final wasSameActive =
        state['active'] == true &&
        state['activeType'] == 'web' &&
        state['id'] == id;
    await flush();
    final result = await channel
        .invokeMapMethod<Object?, Object?>('webWallpaperPreview', {
          'id': id,
          'fps': currentFps,
          'scale': currentScale,
          'rotation': currentRotation,
          'frameMode': currentFrameMode,
          'zoom': currentZoom,
          'panX': currentPanX,
          'panY': currentPanY,
          'networkMode': currentNetworkMode,
        })
        .whenComplete(() => wallpaperRevision.value++);
    final applied = result?['applied'] == true;
    if (applied) await clearWallpaperRecoveryIgnore();
    final rawRotation = result?['rotation'];
    final returnedRotation =
        rawRotation is num &&
            const {0, 90, 180, 270}.contains(rawRotation.toInt())
        ? rawRotation.toInt()
        : null;
    final returnedFrame =
        result?['frameMode'] is String &&
            (result?['frameMode'] == 'adaptive' ||
                result?['frameMode'] == 'wide16x9')
        ? result!['frameMode'] as String
        : null;
    final returnedZoom = result?['zoom'] is num
        ? (result!['zoom'] as num).toDouble().clamp(1.0, 2.5)
        : null;
    final returnedPanX = result?['panX'] is num
        ? (result!['panX'] as num).toDouble().clamp(0.0, 1.0)
        : null;
    final returnedPanY = result?['panY'] is num
        ? (result!['panY'] as num).toDouble().clamp(0.0, 1.0)
        : null;
    await refreshState();
    if (!mounted) return;
    if (applied) {
      setState(() {
        draftFps = null;
        draftScale = null;
        draftRotation = null;
        draftFrameMode = null;
        draftZoom = null;
        draftPanX = null;
        draftPanY = null;
        success = wasSameActive ? '已更新当前壁纸设置' : '已切换为当前壁纸';
      });
    } else {
      setState(() {
        if (returnedRotation != null) draftRotation = returnedRotation;
        if (returnedFrame != null) draftFrameMode = returnedFrame;
        if (returnedZoom != null) draftZoom = returnedZoom;
        if (returnedPanX != null) draftPanX = returnedPanX;
        if (returnedPanY != null) draftPanY = returnedPanY;
      });
    }
  });

  @override
  Widget build(BuildContext context) {
    final rotation = currentRotation;
    final compactWidth = MediaQuery.sizeOf(context).width < 360;
    return WallpaperSheetLayout(
      item: widget.item,
      busy: busy || loading,
      type: '网页',
      icon: Icons.language_rounded,
      active: state['active'] == true,
      activeType: state['activeType'] as String? ?? '',
      screens: state['screens'] as int? ?? 0,
      currentActive:
          state['active'] == true &&
          state['activeType'] == 'web' &&
          state['id'] == id,
      error: error,
      success: success,
      preview: _webPreview(rotation),
      actions: WallpaperActionRow(
        busy: busy || loading,
        onOpen: loading ? null : openPreviewSettings,
      ),
      settings: [
        if (loading) const LinearProgressIndicator(),
        WebWallpaperSettingsSection(
          compactWidth: compactWidth,
          disabled: busy || loading,
          fps: currentFps,
          scale: currentScale,
          frameMode: currentFrameMode,
          zoom: currentZoom,
          networkMode: currentNetworkMode,
          muted: state['muted'] == true,
          tapEnabled: state['tapEnabled'] == true,
          supportsParallax: supportsParallax,
          supportsAudio: supportsAudio,
          gyroAvailable: gyroAvailable,
          gyroParallax: state['gyroParallax'] == true,
          gyroSensitivity: currentGyroSensitivity,
          audioSpectrum: state['audioSpectrum'] == true,
          mediaEnabled: state['notificationAccessEnabled'] == true,
          onFpsChanged: (v) => performance(fps: v),
          onScaleChanged: (v) => performance(scale: v),
          onFrameModeChanged: (v) =>
              updateWorkSetting(frameMode: v, panX: 0.5, panY: 0.5),
          onZoomPreview: (v) => setState(() {
            draftZoom = v;
            success = null;
          }),
          onZoomCommitted: (v) => updateWorkSetting(zoom: v),
          onNetworkModeChanged: (v) => updateWorkSetting(networkMode: v),
          onMutedChanged: (v) => updateWorkSetting(muted: v),
          onTapEnabledChanged: (v) => updateWorkSetting(tapEnabled: v),
          onGyroParallaxChanged: (v) => updateWorkSetting(gyroParallax: v),
          onGyroSensitivityPreview: (v) => setState(() {
            draftGyroSensitivity = v;
            success = null;
          }),
          onGyroSensitivityCommitted: (v) =>
              updateWorkSetting(gyroSensitivity: v),
          onAudioSpectrumChanged: (v) => updateWorkSetting(audioSpectrum: v),
          onOpenNotificationAccess: () => perform(
            () => channel.invokeMethod<void>(
              'webWallpaperOpenNotificationAccess',
            ),
          ),
        ),
        if (properties.isNotEmpty) ...[
          const SizedBox(height: 10),
          WallpaperControlGroup(
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 4),
              shape: const Border(),
              collapsedShape: const Border(),
              dense: true,
              title: const Text(
                '作品属性',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              initiallyExpanded: true,
              children: [
                for (final property in properties)
                  WebPropertyControl(
                    property: property,
                    value: values[property['key']],
                    onChanged: busy || property['readonly'] == true
                        ? null
                        : (v) => change(property['key'] as String, v),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: busy
                        ? null
                        : () => perform(() async {
                            setState(() {
                              values = {
                                for (final p in properties)
                                  if (p['default'] != null)
                                    p['key'] as String: p['default'] as Object,
                              };
                              valuesDirty = true;
                              valuesRevision++;
                            });
                            await flush();
                          }),
                    child: const Text('恢复默认'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _webPreview(int rotation) {
    final hasCover = coverPath.isNotEmpty && File(coverPath).existsSync();
    return Stack(
      fit: StackFit.expand,
      children: [
        if (hasCover)
          RotatedWallpaperPreview(
            rotation: rotation,
            child: Image.file(File(coverPath), fit: BoxFit.cover),
          )
        else
          const ColoredBox(color: Color(0xFF17191F)),
        Center(
          child: coverLoading && !hasCover
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : IconButton.filledTonal(
                  tooltip: '应用内预览设置',
                  onPressed: busy || loading ? null : openPreviewSettings,
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
        ),
      ],
    );
  }
}
