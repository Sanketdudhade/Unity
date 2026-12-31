import 'package:flutter/material.dart';

import '../../data/models/jobwork_vendor.dart';

class JobworkVendorEditor extends StatefulWidget {
  final JobworkVendor vendor;
  final List<JobworkVendor> vendors;
  final Future<JobworkVendor> Function(JobworkVendor vendor) save;

  const JobworkVendorEditor({
    super.key,
    required this.vendor,
    required this.vendors,
    required this.save,
  });

  @override
  State<JobworkVendorEditor> createState() => _JobworkVendorEditorState();
}

class _JobworkVendorEditorState extends State<JobworkVendorEditor> {
  final _form = GlobalKey<FormState>();
  late final _vendor = widget.vendor;
  late String _name = _vendor.name,
      _address = _vendor.address,
      _gstin = _vendor.gstin,
      _phone = _vendor.phone,
      _email = _vendor.email,
      _terms = _vendor.paymentTerms,
      _process = _vendor.process;
  late final _rates = [
    for (final rate in _vendor.rates) [rate.grade, rate.milling.toString(), rate.grinding.toString()],
  ];
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _saving) return;
    _form.currentState!.save();
    final gstin = _gstin.trim().toUpperCase();
    if (widget.vendors.any(
      (v) =>
          v.id != _vendor.id &&
          (gstin.isNotEmpty
              ? v.gstin.toUpperCase() == gstin
              : v.name.toUpperCase() == _name.trim().toUpperCase()),
    )) {
      setState(() => _error = 'Vendor already saved. Select it and use Edit vendor.');
      return;
    }
    final rates = [
      for (final row in _rates)
        MgRate(
          MgRate.normalize(row[0]),
          double.tryParse(row[1]) ?? double.nan,
          double.tryParse(row[2]) ?? double.nan,
        ),
    ];
    if (rates.any((r) => !r.valid) || rates.map((r) => r.grade).toSet().length != rates.length) {
      setState(
        () => _error =
            'Use unique grades and non-negative rates. Each grade needs at least one positive rate.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.save(
        JobworkVendor(
          id: _vendor.id,
          name: _name,
          address: _address,
          gstin: gstin,
          phone: _phone,
          email: _email,
          paymentTerms: _terms,
          process: _process,
          rates: rates,
        ),
      );
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not save vendor: $e';
          _saving = false;
        });
      }
    }
  }

  Widget _field(String label, String value, ValueChanged<String> update, {bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        initialValue: value,
        enabled: !_saving,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        validator: (v) => required && (v ?? '').trim().isEmpty ? 'Required' : null,
        onSaved: (v) => update(v?.trim() ?? ''),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      actionsOverflowButtonSpacing: 8,
      title: Text(_vendor.id.isEmpty ? 'Save new vendor' : 'Edit vendor'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 510),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                _field('Name', _name, (v) => _name = v, required: true),
                _field('Address', _address, (v) => _address = v),
                _field('GSTIN', _gstin, (v) => _gstin = v),
                _field('Phone', _phone, (v) => _phone = v),
                _field('Email', _email, (v) => _email = v),
                _field('Payment terms', _terms, (v) => _terms = v, required: true),
                DropdownButtonFormField<String>(
                  initialValue: _process,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Usual jobwork process'),
                  items: const [
                    DropdownMenuItem(value: 'MAT', child: Text('Material order', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'M_G', child: Text('Milling & grinding', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'W_C', child: Text('Wire cutting', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'VMC', child: Text('VMC', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: _saving ? null : (v) => _process = v!,
                ),
                const SizedBox(height: 16),
                const Text('M/G rates in Rs. per mm²', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  'Other grades default to ${MgRate.otherDefault} / ${MgRate.otherDefault} per mm². Add a grade only to override it.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 340;
                    return Column(
                      children: [
                        for (final row in _rates)
                          if (compact)
                            Container(
                              key: ObjectKey(row),
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _field('Grade', row[0], (v) => row[0] = v, required: true),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.remove_circle_outline),
                                        tooltip: 'Remove grade',
                                        onPressed: _saving || _rates.length == 1
                                            ? null
                                            : () => setState(() => _rates.remove(row)),
                                      ),
                                    ],
                                  ),
                                  _field('Milling', row[1], (v) => row[1] = v, required: true),
                                  _field('Grinding', row[2], (v) => row[2] = v, required: true),
                                ],
                              ),
                            )
                          else
                            Row(
                              key: ObjectKey(row),
                              children: [
                                for (var i = 0; i < 3; i++)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: _field(
                                        const ['Grade', 'Milling', 'Grinding'][i],
                                        row[i],
                                        (v) => row[i] = v,
                                        required: true,
                                      ),
                                    ),
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline),
                                  tooltip: 'Remove grade',
                                  onPressed: _saving || _rates.length == 1
                                      ? null
                                      : () => setState(() => _rates.remove(row)),
                                ),
                              ],
                            ),
                      ],
                    );
                  },
                ),
                TextButton.icon(
                  onPressed: _saving ? null : () => setState(() => _rates.add(['', '', ''])),
                  icon: const Icon(Icons.add),
                  label: const Text('Add grade'),
                ),
                if (_error != null)
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ),
          ),
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save & use')),
      ],
    );
  }
}
