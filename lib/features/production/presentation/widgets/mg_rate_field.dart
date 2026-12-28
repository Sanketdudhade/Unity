import 'package:flutter/material.dart';

/// The controller belongs to the row so price recalculation doesn't reset the
/// cursor or discard an unfinished decimal while the user is typing.
class MgRateField extends StatefulWidget {
  const MgRateField({
    super.key,
    required this.rate,
    required this.overridden,
    required this.onRateChanged,
    required this.onRestore,
    required this.enabled,
  });

  final double rate;
  final bool overridden;
  final ValueChanged<double> onRateChanged;
  final VoidCallback onRestore;
  final bool enabled;

  @override
  State<MgRateField> createState() => _MgRateFieldState();
}

class _MgRateFieldState extends State<MgRateField> {
  late final _controller = TextEditingController(text: _displayRate);

  String get _displayRate => widget.rate > 0 ? widget.rate.toStringAsFixed(2) : '';

  @override
  void didUpdateWidget(MgRateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.overridden && (oldWidget.overridden || oldWidget.rate != widget.rate)) {
      _controller.text = _displayRate;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 116,
      child: TextFormField(
        controller: _controller,
        enabled: widget.enabled,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.done,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          hintText: 'Rate',
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
          filled: widget.overridden,
          fillColor: colors.primary.withValues(alpha: .08),
          suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 32),
          suffixIcon: widget.overridden
              ? IconButton(
                  tooltip: 'Restore calculated rate',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 32),
                  icon: const Icon(Icons.restore_rounded, size: 17),
                  onPressed: widget.enabled ? widget.onRestore : null,
                )
              : const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.edit_outlined, size: 14),
                ),
        ),
        onTap: () {
          if (!widget.overridden) {
            _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
          }
        },
        onChanged: (input) {
          final text = input.trim();
          final valid = RegExp(r'^(?:\d+(?:\.\d{0,2})?|\.\d{1,2})$').hasMatch(text);
          final value = valid ? double.tryParse(text) : null;
          widget.onRateChanged(value != null && value.isFinite ? value : 0);
        },
      ),
    );
  }
}
