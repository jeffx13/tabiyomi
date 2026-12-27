import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens.dart';
import 'button.dart';

InputDecoration pasteDecoration(
  InputDecoration decoration,
  TextEditingController controller, {
  ValueChanged<String>? onPasted,
  bool enabled = true,
  Widget? trailing,
}) => decoration.copyWith(
  suffixIcon: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Paste(
        controller: controller,
        onPasted: onPasted,
        enabled: enabled,
        room: trailing == null ? ShioriSpace.s12 : 0,
      ),
      ?trailing,
    ],
  ),
  suffixIconConstraints: const BoxConstraints(minHeight: 48),
);

class _Paste extends StatefulWidget {
  const _Paste({
    required this.controller,
    required this.onPasted,
    required this.enabled,
    required this.room,
  });

  final TextEditingController controller;
  final ValueChanged<String>? onPasted;
  final bool enabled;

  final double room;

  @override
  State<_Paste> createState() => _PasteState();
}

class _PasteState extends State<_Paste> {
  late final AppLifecycleListener _lifecycle;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _look);
    _look();
  }

  /// Only check for text, reading it makes iOS prompt
  Future<void> _look() async {
    bool has;
    try {
      has = await Clipboard.hasStrings();
    } on PlatformException {
      has = false;
    }
    if (mounted && has != _hasText) setState(() => _hasText = has);
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted || text == null || text.isEmpty) return;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onPasted?.call(text);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => _hasText && widget.controller.text.isEmpty
        ? ShioriButton.quiet(
            label: MaterialLocalizations.of(context).pasteButtonLabel,
            onPressed: widget.enabled ? _paste : null,
          )
        : SizedBox(width: widget.room),
  );
}
