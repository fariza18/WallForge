import 'package:material_ui/material_ui.dart';

class MovieOptions<T> extends StatelessWidget {
  const MovieOptions({
    super.key,
    required this.tooltip,
    required this.value,
    required this.options,
    required this.onSelected,
    required this.child,
  });

  final String tooltip;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T>? onSelected;
  final Widget child;

  Future<void> open(BuildContext context) async {
    final colors = Theme.of(context).colorScheme;
    final choice = await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 420),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 8),
                child: Text(
                  tooltip,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final option in options.entries)
                ListTile(
                  selected: option.key == value,
                  selectedTileColor: colors.primaryContainer,
                  tileColor: colors.surfaceContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  title: Text(option.value),
                  trailing: option.key == value
                      ? const Icon(Icons.check_circle_rounded)
                      : null,
                  onTap: () => Navigator.pop(context, option.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && context.mounted) onSelected?.call(choice);
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onSelected == null ? null : () => open(context),
      child: child,
    ),
  );
}
