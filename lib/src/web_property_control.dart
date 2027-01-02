import 'package:material_ui/material_ui.dart';

class WebPropertyControl extends StatelessWidget {
  const WebPropertyControl({super.key, required this.property, required this.value, required this.onChanged});
  final Map property;
  final Object? value;
  final ValueChanged<Object>? onChanged;

  @override
  Widget build(BuildContext context) {
    final label = property['text'] as String? ?? property['key'] as String;
    final type = property['type'];
    if (type == 'bool') {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero, title: Text(label),
        value: value == true, onChanged: onChanged == null ? null : (v) => onChanged!(v),
      );
    }
    if (type == 'slider') {
      final min = _number(property['min'], 0);
      final max = _number(property['max'], 100).clamp(min, double.infinity);
      final current = _number(value, min).clamp(min, max);
      final step = _numberOrNull(property['step']);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label)),
          Text(current.toStringAsFixed(current == current.roundToDouble() ? 0 : 2),
              style: TextStyle(color: Theme.of(context).colorScheme.primary)),
        ]),
        Slider(
          key: ValueKey(property['key']),
          min: min, max: max, value: current,
          divisions: _divisions(min, max, step),
          onChanged: onChanged == null || max == min ? null : (v) => onChanged!(v),
        ),
      ]);
    }
    if (type == 'combo') {
      final options = (property['options'] as List? ?? const [])
          .whereType<Map>()
          .where((option) => option['value'] != null)
          .fold<List<Map>>([], (result, option) {
            if (!result.any((existing) => existing['value'].toString() == option['value'].toString())) {
              result.add(option);
            }
            return result;
          });
      final selected = options.where((o) => o['value'].toString() == value.toString()).firstOrNull;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: DropdownButtonFormField<String>(
          key: ValueKey('${property['key']}:$value'),
          initialValue: selected?['value'].toString(),
          isExpanded: true,
          decoration: InputDecoration(labelText: label, filled: true),
          items: [
            for (final option in options)
              DropdownMenuItem(value: option['value'].toString(),
                  child: Text(option['label']?.toString() ?? option['value'].toString())),
          ],
          onChanged: onChanged == null ? null : (v) {
            final item = options.where((o) => o['value'].toString() == v).firstOrNull;
            if (item != null && item['value'] != null) onChanged!(item['value']);
          },
        ),
      );
    }
    if (type == 'color') {
      final parts = value.toString().trim().split(RegExp(r'\s+'));
      final rgb = List<double>.generate(
        3,
        (i) => _number(parts.elementAtOrNull(i), 1).clamp(0.0, 1.0),
      );
      void change(List<double> next) => onChanged?.call(next.join(' '));
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(label),
        leading: Container(
          width: 28, height: 28,
          decoration: BoxDecoration(
            color: Color.fromRGBO((rgb[0] * 255).round(), (rgb[1] * 255).round(), (rgb[2] * 255).round(), 1),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
        ),
        children: [
          Wrap(spacing: 10, children: [
            for (final preset in const [[1.0, 1.0, 1.0], [.78, 1.0, .4], [.62, .78, 1.0], [1.0, .65, .75]])
              IconButton(
                tooltip: '颜色 ${preset.join(' ')}',
                onPressed: onChanged == null ? null : () => change(preset),
                icon: Icon(Icons.circle, color: Color.fromRGBO(
                  (preset[0] * 255).round(), (preset[1] * 255).round(), (preset[2] * 255).round(), 1)),
              ),
          ]),
          for (var i = 0; i < 3; i++)
            Row(children: [
              Text(['R', 'G', 'B'][i]),
              Expanded(child: Slider(
                value: rgb[i],
                onChanged: onChanged == null ? null : (v) {
                  final next = [...rgb]; next[i] = v; change(next);
                },
              )),
            ]),
        ],
      );
    }
    return _WebTextPropertyField(
      key: ValueKey(property['key']),
      label: label,
      value: type == 'file' || type == 'directory' ? '' : value?.toString() ?? '',
      enabled: onChanged != null && type == 'textinput',
      maxLength: type == 'textinput' ? 4096 : null,
      hintText: type == 'file' || type == 'directory' ? '手机端暂不支持选择资源' : null,
      onChanged: onChanged == null ? null : (v) => onChanged!(v),
    );
  }

  static int? _divisions(double min, double max, double? step) {
    if (step == null || step <= 0 || max <= min) return null;
    final count = (max - min) / step;
    if (!count.isFinite) return null;
    return count.round().clamp(1, 1000);
  }

  static double _number(Object? value, double fallback) =>
      _numberOrNull(value) ?? fallback;

  static double? _numberOrNull(Object? value) {
    if (value is num) return value.toDouble().isFinite ? value.toDouble() : null;
    final parsed = double.tryParse(value?.toString() ?? '');
    return parsed?.isFinite == true ? parsed : null;
  }
}

class _WebTextPropertyField extends StatefulWidget {
  const _WebTextPropertyField({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.maxLength,
    required this.hintText,
    required this.onChanged,
  });

  final String label;
  final String value;
  final bool enabled;
  final int? maxLength;
  final String? hintText;
  final ValueChanged<String>? onChanged;

  @override
  State<_WebTextPropertyField> createState() => _WebTextPropertyFieldState();
}

class _WebTextPropertyFieldState extends State<_WebTextPropertyField> {
  late final TextEditingController controller =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _WebTextPropertyField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != controller.text) {
      controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: TextField(
      controller: controller,
      enabled: widget.enabled,
      maxLength: widget.maxLength,
      decoration: InputDecoration(
        labelText: widget.label,
        filled: true,
        counterText: '',
        hintText: widget.hintText,
      ),
      onChanged: widget.onChanged,
    ),
  );
}
