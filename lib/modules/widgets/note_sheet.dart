import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

Future<String?> editNote(
  BuildContext context, {
  required String text,
  required String note,
  required Color color,
  String? hint,
}) async {
  String? typed;
  var cancelled = false;
  final saved = await showShioriSheet<String>(
    context,
    scrollable: false,
    useRootNavigator: false,
    builder: (context) => _NoteSheet(
      text: text,
      note: note,
      color: color,
      hint: hint,
      onChanged: (t) => typed = t,
      onCancel: () => cancelled = true,
    ),
  );
  if (saved != null || cancelled) return saved;
  final kept = typed?.trim();
  return kept == null || kept == note.trim() ? null : kept;
}

/// Owns the controller so it lasts through the close animation
class _NoteSheet extends StatefulWidget {
  const _NoteSheet({
    required this.text,
    required this.note,
    required this.color,
    required this.onChanged,
    required this.onCancel,
    this.hint,
  });
  final String text;
  final String note;
  final Color color;

  final String? hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onCancel;

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  late final _field = TextEditingController(text: widget.note);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      ShioriSpace.s16,
      20,
      MediaQuery.paddingOf(context).bottom + 16,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsetsDirectional.only(start: 12),
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: widget.color, width: 3),
              ),
            ),
            child: Text(
              widget.text,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _field,
            autofocus: true,
            minLines: 3,
            maxLines: 8,
            onChanged: widget.onChanged,
            decoration: InputDecoration(
              hintText: widget.hint ?? context.l10n.book_note_hint,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () {
                  widget.onCancel();
                  Navigator.pop(context);
                },
                child: Text(context.l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, _field.text.trim()),
                child: Text(context.l10n.save),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
