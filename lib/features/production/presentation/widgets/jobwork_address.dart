import 'package:flutter/material.dart';

class JobworkAddressField extends StatelessWidget {
  const JobworkAddressField({
    super.key,
    required this.initialAddress,
    required this.onChanged,
    this.enabled = true,
  });

  final String initialAddress;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      initialValue: initialAddress,
      enabled: enabled,
      minLines: 2,
      maxLines: 5,
      keyboardType: TextInputType.multiline,
      decoration: const InputDecoration(
        labelText: 'Company address *',
        alignLabelWithHint: true,
        border: OutlineInputBorder(),
        isDense: true,
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (value) => (value ?? '').trim().isEmpty ? 'Enter the company address.' : null,
      onChanged: onChanged,
    );
  }
}

/// Correcting an issued PO should only change the address on that document.
class JobworkAddressDialog extends StatefulWidget {
  const JobworkAddressDialog({
    super.key,
    required this.poNumber,
    required this.address,
    required this.save,
  });
  final String poNumber;
  final String address;
  final Future<void> Function(String) save;

  @override
  State<JobworkAddressDialog> createState() => _JobworkAddressDialogState();
}

class _JobworkAddressDialogState extends State<JobworkAddressDialog> {
  final _form = GlobalKey<FormState>();
  late String _address = widget.address;
  bool _saving = false;
  bool _failed = false;

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.save(_address.trim());
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Edit company address'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SizedBox(
          width: double.maxFinite,
          child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('This changes only PO ${widget.poNumber} and its future exports.'),
              const SizedBox(height: 16),
              JobworkAddressField(
                initialAddress: widget.address,
                enabled: !_saving,
                onChanged: (value) => _address = value,
              ),
              if (_failed)
                Text(
                  'Could not save the address. Try again.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? 'Saving…' : 'Save address'),
        ),
      ],
    );
  }
}
