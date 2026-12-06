import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class SyncedTextField extends StatefulWidget {
  const SyncedTextField({
    required this.initialValue,
    super.key,
    this.decoration,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
    this.maxLines = 1,
    this.enabled,
    this.style,
    this.textAlign = TextAlign.start,
  });
  final String? initialValue;
  final InputDecoration? decoration;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final int? maxLines;
  final bool? enabled;
  final TextStyle? style;
  final TextAlign textAlign;
  @override
  State<SyncedTextField> createState() => _SyncedTextFieldState();
}

class _SyncedTextFieldState extends State<SyncedTextField> {
  late final _controller = TextEditingController(text: widget.initialValue);
  @override
  void didUpdateWidget(SyncedTextField old) {
    super.didUpdateWidget(old);
    final next = widget.initialValue ?? '';
    if (_controller.text != next) {
      final offset = _controller.selection.baseOffset.clamp(0, next.length);
      _controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: offset),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: _controller,
    decoration: widget.decoration,
    keyboardType: widget.keyboardType,
    inputFormatters: widget.inputFormatters,
    onChanged: widget.onChanged,
    maxLines: widget.maxLines,
    enabled: widget.enabled,
    style: widget.style,
    textAlign: widget.textAlign,
  );
}
