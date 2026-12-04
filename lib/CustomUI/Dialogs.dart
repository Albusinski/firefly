import 'package:material_ui/material_ui.dart';

// wyskakujacy z dolu tekst
void showToast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> showConfirm(
    BuildContext context, {
      required String title,
      required String body,
      required String confirmLabel,
      bool destructive = false,
    }) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text("Cancel"),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: destructive
              ? TextButton.styleFrom(
            foregroundColor: Theme.of(ctx).colorScheme.error,
          )
              : null,
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok == true;
}

Future<String?> showTextPrompt(
    BuildContext context, {
      required String title,
      String initial = '',
      String? hint,
      int maxLength = 32,
      int maxLines = 1,
      bool allowEmpty = false,
    }) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _PromptDialog(
      title: title,
      initial: initial,
      hint: hint,
      maxLength: maxLength,
      maxLines: maxLines,
      allowEmpty: allowEmpty,
    ),
  );
}

class _PromptDialog extends StatefulWidget {
  const _PromptDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.maxLength,
    required this.maxLines,
    required this.allowEmpty,
  });

  final String title;
  final String initial;
  final String? hint;
  final int maxLength;
  final int maxLines;
  final bool allowEmpty;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final TextEditingController _ctl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _save() {
    final v = _ctl.text.trim();
    if (v.isEmpty && !widget.allowEmpty) return;
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctl,
        autofocus: true,
        maxLength: widget.maxLength,
        minLines: 1,
        maxLines: widget.maxLines,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: widget.maxLines == 1 ? (_) => _save() : null,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text("Cancel"),
        ),
        TextButton(onPressed: _save, child: const Text("Save")),
      ],
    );
  }
}

class SheetAction {
  const SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final bool destructive;
  final VoidCallback onTap;
}

Future<void> showActionSheet(BuildContext context, List<SheetAction> actions) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final a in actions)
              ListTile(
                leading: Icon(a.icon, color: a.destructive ? scheme.error : null),
                title: Text(
                  a.label,
                  style: a.destructive ? TextStyle(color: scheme.error) : null,
                ),
                subtitle: a.subtitle == null ? null : Text(a.subtitle!),
                onTap: () {
                  Navigator.pop(ctx);
                  a.onTap();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}
