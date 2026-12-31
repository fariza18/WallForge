import 'package:material_ui/material_ui.dart';

import 'wallpaper_sheet_layout.dart';

class WebWallpaperSettingsSection extends StatelessWidget {
  const WebWallpaperSettingsSection({
    super.key,
    required this.compactWidth,
    required this.disabled,
    required this.fps,
    required this.scale,
    required this.frameMode,
    required this.zoom,
    required this.networkMode,
    required this.muted,
    required this.tapEnabled,
    required this.supportsParallax,
    required this.supportsAudio,
    required this.gyroAvailable,
    required this.gyroParallax,
    required this.gyroSensitivity,
    required this.audioSpectrum,
    required this.mediaEnabled,
    required this.onFpsChanged,
    required this.onScaleChanged,
    required this.onFrameModeChanged,
    required this.onZoomPreview,
    required this.onZoomCommitted,
    required this.onNetworkModeChanged,
    required this.onMutedChanged,
    required this.onTapEnabledChanged,
    required this.onGyroParallaxChanged,
    required this.onGyroSensitivityPreview,
    required this.onGyroSensitivityCommitted,
    required this.onAudioSpectrumChanged,
    required this.onOpenNotificationAccess,
  });

  final bool compactWidth;
  final bool disabled;
  final int fps;
  final double scale;
  final String frameMode;
  final double zoom;
  final String networkMode;
  final bool muted;
  final bool tapEnabled;
  final bool supportsParallax;
  final bool supportsAudio;
  final bool gyroAvailable;
  final bool gyroParallax;
  final double gyroSensitivity;
  final bool audioSpectrum;
  final bool mediaEnabled;
  final ValueChanged<int> onFpsChanged;
  final ValueChanged<double> onScaleChanged;
  final ValueChanged<String> onFrameModeChanged;
  final ValueChanged<double> onZoomPreview;
  final ValueChanged<double> onZoomCommitted;
  final ValueChanged<String> onNetworkModeChanged;
  final ValueChanged<bool> onMutedChanged;
  final ValueChanged<bool> onTapEnabledChanged;
  final ValueChanged<bool> onGyroParallaxChanged;
  final ValueChanged<double> onGyroSensitivityPreview;
  final ValueChanged<double> onGyroSensitivityCommitted;
  final ValueChanged<bool> onAudioSpectrumChanged;
  final VoidCallback onOpenNotificationAccess;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final segmentStyle = compactSegmentStyle(colors);
    return WallpaperSettingsCard(
      rows: [
        WallpaperSettingRow(
          label: '画面适配',
          stacked: compactWidth,
          control: SegmentedButton<String>(
            style: segmentStyle,
            segments: const [
              ButtonSegment(value: 'adaptive', label: Text('自适应')),
              ButtonSegment(value: 'wide16x9', label: Text('铺满')),
            ],
            selected: {frameMode},
            showSelectedIcon: false,
            onSelectionChanged: disabled
                ? null
                : (v) => onFrameModeChanged(v.single),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              const Text(
                '画面缩放',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.5,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14,
                    ),
                  ),
                  child: Slider(
                    min: 1.0,
                    max: 2.5,
                    divisions: 30,
                    value: zoom,
                    onChanged: disabled
                        ? null
                        : (v) =>
                              onZoomPreview(double.parse(v.toStringAsFixed(2))),
                    onChangeEnd: disabled
                        ? null
                        : (v) => onZoomCommitted(
                            double.parse(v.toStringAsFixed(2)),
                          ),
                  ),
                ),
              ),
              SizedBox(
                width: 44,
                child: Text(
                  '${zoom.toStringAsFixed(2)}×',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        WallpaperSettingRow(
          label: '帧率',
          stacked: compactWidth,
          control: SegmentedButton<int>(
            style: segmentStyle,
            segments: const [
              ButtonSegment(value: 60, label: Text('60 fps')),
              ButtonSegment(value: 30, label: Text('30 fps')),
            ],
            selected: {fps},
            showSelectedIcon: false,
            onSelectionChanged: disabled ? null : (v) => onFpsChanged(v.single),
          ),
        ),
        WallpaperSettingRow(
          label: '渲染分辨率',
          stacked: compactWidth,
          control: SegmentedButton<double>(
            style: segmentStyle,
            segments: const [
              ButtonSegment(value: 1.0, label: Text('100%')),
              ButtonSegment(value: .75, label: Text('75%')),
              ButtonSegment(value: .5, label: Text('50%')),
            ],
            selected: {scale},
            showSelectedIcon: false,
            onSelectionChanged: disabled
                ? null
                : (v) => onScaleChanged(v.single),
          ),
        ),
        WallpaperSettingRow(
          leading: Icon(
            muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            size: 18,
            color: muted ? colors.onSurfaceVariant : colors.primary,
          ),
          label: '静音',
          control: Switch.adaptive(
            value: muted,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: disabled ? null : onMutedChanged,
          ),
        ),
        WallpaperSettingRow(
          leading: Icon(
            Icons.touch_app_outlined,
            size: 18,
            color: tapEnabled ? colors.primary : colors.onSurfaceVariant,
          ),
          label: '点击互动',
          control: Switch.adaptive(
            value: tapEnabled,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: disabled ? null : onTapEnabledChanged,
          ),
        ),
        if (supportsParallax)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              WallpaperSettingRow(
                leading: Icon(
                  Icons.screen_rotation_rounded,
                  size: 18,
                  color: gyroAvailable && gyroParallax
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
                label: '陀螺仪视差',
                control: Switch.adaptive(
                  value: gyroParallax,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: disabled || !gyroAvailable
                      ? null
                      : onGyroParallaxChanged,
                ),
              ),
              if (!gyroAvailable)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '当前设备不支持陀螺仪',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    const Text(
                      '视差灵敏度',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 7,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 14,
                          ),
                        ),
                        child: Slider(
                          min: 0.25,
                          max: 3.0,
                          divisions: 55,
                          value: gyroSensitivity.clamp(0.25, 3.0),
                          onChanged: disabled || !gyroAvailable
                              ? null
                              : (v) => onGyroSensitivityPreview(
                                  double.parse(v.toStringAsFixed(2)),
                                ),
                          onChangeEnd: disabled || !gyroAvailable
                              ? null
                              : (v) => onGyroSensitivityCommitted(
                                  double.parse(v.toStringAsFixed(2)),
                                ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${gyroSensitivity.clamp(0.25, 3.0).toStringAsFixed(2)}×',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        if (supportsAudio)
          WallpaperSettingRow(
            leading: Icon(
              Icons.graphic_eq_rounded,
              size: 18,
              color: audioSpectrum ? colors.primary : colors.onSurfaceVariant,
            ),
            label: '轻量音频频谱',
            control: Switch.adaptive(
              value: audioSpectrum,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: disabled ? null : onAudioSpectrumChanged,
            ),
          ),
        WallpaperSettingRow(
          leading: Icon(
            networkMode == 'off'
                ? Icons.public_off_rounded
                : Icons.public_rounded,
            size: 18,
            color: networkMode == 'off'
                ? colors.onSurfaceVariant
                : colors.primary,
          ),
          label: '允许联网',
          control: Switch.adaptive(
            value: networkMode != 'off',
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: disabled
                ? null
                : (enabled) =>
                      onNetworkModeChanged(enabled ? 'trusted' : 'off'),
          ),
        ),
        Text(
          '联网后，壁纸可与外部服务器通信。请只为信任的作品开启。',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
        if (networkMode != 'off')
          WallpaperSettingRow(
            label: '放行范围',
            stacked: compactWidth,
            control: SegmentedButton<String>(
              style: segmentStyle,
              segments: const [
                ButtonSegment(value: 'trusted', label: Text('信任域名')),
                ButtonSegment(value: 'all', label: Text('全局放行')),
              ],
              selected: {networkMode},
              showSelectedIcon: false,
              onSelectionChanged: disabled
                  ? null
                  : (v) => onNetworkModeChanged(v.single),
            ),
          ),
        if (networkMode != 'off')
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '仅支持公开 HTTPS 的读取请求，能否获取歌词取决于作品接口',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        WallpaperSettingRow(
          leading: Icon(
            mediaEnabled ? Icons.music_note_rounded : Icons.music_off_rounded,
            size: 18,
            color: mediaEnabled ? colors.primary : colors.onSurfaceVariant,
          ),
          label: mediaEnabled ? '音乐联动已开启' : '音乐联动未开启',
          control: mediaEnabled
              ? const SizedBox.shrink()
              : TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: disabled ? null : onOpenNotificationAccess,
                  child: const Text('去开启'),
                ),
        ),
      ],
    );
  }
}
