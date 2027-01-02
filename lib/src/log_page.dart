import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/app_log.dart';

class LogPage extends StatefulWidget {
  const LogPage({super.key});

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  final scroll = ScrollController();
  List<List<String>> rows = const [];
  bool busy = false, exporting = false, errorsOnly = false, incomplete = false;
  bool privacyAvailable = false, privacyEnabled = false;
  String? failure;
  String area = '全部';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> load({bool clear = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (clear) await logChannel.invokeMethod<void>('clear');
      final data = await logChannel.invokeMapMethod<String, dynamic>('read');
      final privacy = await logChannel.invokeMapMethod<String, dynamic>(
        'privacyStatus',
      );
      if (!mounted) return;
      rows = (data!['rows'] as List)
          .cast<List>()
          .map((row) => row.cast<String>())
          .toList();
      incomplete = data['incomplete'] == true;
      privacyAvailable = privacy?['available'] == true;
      privacyEnabled = privacy?['enabled'] == true;
      failure = null;
      if (!rows.any((row) => row[3] == area)) area = '全部';
      if (clear) errorsOnly = false;
      top();
    } catch (_) {
      rows = const [];
      area = '全部';
      incomplete = false;
      failure = clear ? '清空日志失败，请刷新' : '无法读取日志，请重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> setPrivacy(bool enabled) async {
    if (busy || !privacyAvailable) return;
    setState(() => busy = true);
    try {
      final result = await logChannel.invokeMapMethod<String, dynamic>(
        'privacySetEnabled',
        {'enabled': enabled},
      );
      if (!mounted) return;
      setState(() {
        privacyEnabled = result?['enabled'] == true;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('更新隐私日志设置失败')));
      }
    } finally {
      if (mounted && busy) setState(() => busy = false);
    }
  }

  Future<void> clearAll() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空全部日志？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (mounted && yes == true) await load(clear: true);
  }

  Future<void> exportLog() async {
    if (busy || exporting || rows.isEmpty) return;
    setState(() => exporting = true);
    try {
      final action = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('导出脱敏日志'),
          content: const Text(
            '导出的日志仅包含脱敏后的运行状态与故障类别，不含账号、密码、登录令牌、二维码、作品名称或下载内容，可放心上传用于排查问题。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'export'),
              child: const Text('保存到下载目录'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'share'),
              child: const Text('分享日志文件'),
            ),
          ],
        ),
      );
      if (!mounted || action == null) return;
      var data = await logChannel.invokeMapMethod<String, dynamic>(action);
      if (action == 'export' && data?['shareRequired'] == true) {
        data = await logChannel.invokeMapMethod<String, dynamic>('share');
      }
      if (!mounted) return;
      final path = data?['displayPath'] as String?;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(path?.isNotEmpty == true ? '已保存到 $path' : '已打开分享面板'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is PlatformException && error.code == 'LOG_EXPORT'
          ? error.message
          : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message ?? '导出日志失败，请重试')),
      );
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Future<void> copy(List<List<String>> shown) async {
    final copyRows = shown
        .where((row) => area == '隐私' ? row[3] == '隐私' : row[3] != '隐私')
        .toList();
    if (copyRows.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('当前仅含隐私日志，请切到「隐私」分类后复制'),
            duration: Duration(seconds: 2),
          ),
        );
      return;
    }
    final skippedPrivacy = copyRows.length != shown.length;
    // Split large clipboard transactions on record boundaries, keeping all rows available.
    final chunks = <({String start, String text})>[];
    final buffer = StringBuffer();
    var start = copyRows.first[0];
    for (final row in copyRows) {
      final line = row.join(' ');
      if (buffer.length + line.length > 240000 && buffer.isNotEmpty) {
        chunks.add((start: start, text: buffer.toString()));
        buffer.clear();
        start = row[0];
      }
      buffer.write('\n$line');
    }
    chunks.add((start: start, text: buffer.toString()));
    var index = 0;
    if (chunks.length > 1) {
      final selected = await showDialog<int>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('分段复制日志'),
          children: [
            for (var i = 0; i < chunks.length; i++)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, i),
                child: Text('第 ${i + 1} 段 · ${chunks[i].start} 起'),
              ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      index = selected;
    }
    final section = chunks.length == 1
        ? ''
        : ' · 第 ${index + 1}/${chunks.length} 段';
    String message;
    try {
      final header =
          '轻幕 · ${area == '全部' ? '普通日志' : area}${errorsOnly ? ' · 仅异常' : ''} · 共 ${copyRows.length} 条${skippedPrivacy ? '（已跳过隐私日志）' : incomplete ? '（记录不完整）' : ''}$section';
      await Clipboard.setData(
        ClipboardData(text: '$header${chunks[index].text}'),
      );
      message = chunks.length == 1
          ? area == '隐私'
                ? '已复制 ${copyRows.length} 条隐私日志'
                : skippedPrivacy
                ? '已复制 ${copyRows.length} 条普通日志，隐私日志已跳过'
                : '已复制 ${copyRows.length} 条日志'
          : '已复制$section';
    } catch (_) {
      message = '复制失败，请筛选日志后重试';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final areas = {'全部', for (final row in rows.reversed) row[3]};
    final shown = rows
        .where(
          (row) =>
              (area == '全部' || row[3] == area) &&
              (!errorsOnly || row[2] == 'E'),
        )
        .toList();
    final start = shown.isEmpty ? null : DateTime.tryParse(shown.first[0]);
    final end = shown.isEmpty ? null : DateTime.tryParse(shown.last[0]);
    final sameDay =
        start != null && end != null && DateUtils.isSameDay(start, end);
    String stamp(DateTime time) =>
        time.toString().substring(sameDay ? 11 : 5, 16);
    return Scaffold(
      appBar: AppBar(
        title: const Text('软件日志'),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: busy || exporting ? null : load,
          ),
          IconButton(
            tooltip: '复制当前日志',
            icon: const Icon(Icons.copy_rounded),
            onPressed: busy || shown.isEmpty ? null : () => copy(shown),
          ),
          IconButton(
            tooltip: '导出日志',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: busy || exporting || rows.isEmpty ? null : exportLog,
          ),
          IconButton(
            tooltip: '清空全部日志',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: busy || (rows.isEmpty && !incomplete && failure == null)
                ? null
                : clearAll,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: area,
                          items: [
                            for (final name in areas)
                              DropdownMenuItem(value: name, child: Text(name)),
                          ],
                          onChanged: (value) {
                            top();
                            setState(() => area = value!);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${shown.length} 条',
                              style: theme.textTheme.bodySmall,
                            ),
                            if (start != null &&
                                end != null &&
                                shown.length > 1)
                              Text(
                                '${stamp(start)} – ${stamp(end)}',
                                style: theme.textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                      FilterChip(
                        label: const Text('仅异常'),
                        selected: errorsOnly,
                        onSelected: (value) {
                          top();
                          setState(() => errorsOnly = value);
                        },
                      ),
                    ],
                  ),
                  if (privacyAvailable)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '隐私诊断 · 仅脱敏密钥，关闭后停止采集，历史记录保留',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        Switch.adaptive(
                          value: privacyEnabled,
                          onChanged: busy ? null : setPrivacy,
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (busy) const LinearProgressIndicator(minHeight: 2),
            if (incomplete)
              Text('部分日志未写入', style: TextStyle(color: colors.error)),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        failure ??
                            (busy
                                ? '正在读取…'
                                : rows.isEmpty
                                ? '暂无日志'
                                : '无匹配日志'),
                      ),
                    )
                  : ListView.separated(
                      controller: scroll,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      itemCount: shown.length,
                      separatorBuilder: (_, _) => const Divider(height: 20),
                      itemBuilder: (context, index) {
                        final row = shown[shown.length - 1 - index];
                        final error = row[2] == 'E';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 10,
                              children: [
                                Text(
                                  '${row[3]}${error ? ' · 异常' : ''}',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: error
                                        ? colors.error
                                        : colors.primary,
                                  ),
                                ),
                                Text(
                                  '${row[0]} · ${row[1]}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(row[4], style: theme.textTheme.bodyMedium),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
