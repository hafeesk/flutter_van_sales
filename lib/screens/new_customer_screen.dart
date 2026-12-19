import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'widgets.dart';

/// Add a new customer from the van. Works offline: the shop can be sold to
/// straight away and is created in ERPNext with the next sync.
/// Returns the customer name to use ('local:<id>' until it syncs).
class NewCustomerScreen extends StatefulWidget {
  final String initialName;
  const NewCustomerScreen({super.key, this.initialName = ''});
  @override
  State<NewCustomerScreen> createState() => _NewCustomerScreenState();
}

class _NewCustomerScreenState extends State<NewCustomerScreen> {
  late final _name = TextEditingController(text: widget.initialName);
  final _mobile = TextEditingController(), _trn = TextEditingController(), _address = TextEditingController(), _city = TextEditingController();
  final _license = TextEditingController();
  String _emirate = '';
  String? _trnError;
  static const emirates = ['Abu Dhabi', 'Ajman', 'Dubai', 'Fujairah', 'Ras Al Khaimah', 'Sharjah', 'Umm Al Quwain'];
  bool _busy = false;
  String? _nameError;

  Future<void> _save() async {
    final s = context.read<AppState>();
    final name = _name.text.trim();
    if (name.length < 2) return setState(() => _nameError = 'Enter the shop name');
    final trn = _trn.text.replaceAll(RegExp(r'\D'), '');
    if (trn.isNotEmpty && trn.length != 15) return setState(() => _trnError = 'A UAE TRN has 15 digits');
    setState(() => _trnError = null);
    final same = s.customers.where((c) => (c['customer_name'] ?? '').toString().toLowerCase() == name.toLowerCase());
    if (same.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Already in your list'),
          content: Text('"$name" is already a customer. Add another one with the same name?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), onPressed: () => Navigator.pop(ctx, true), child: const Text('Add anyway')),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() => _busy = true);
    final ref = await s.addCustomer(
        name: name, mobile: _mobile.text, taxId: trn, address: _address.text, city: _city.text, tradeLicense: _license.text, emirate: _emirate);
    if (mounted) Navigator.pop(context, ref);
  }

  Widget _field(TextEditingController c, String label, {String? hint, TextInputType? keys, IconData? icon, String? error, TextCapitalization caps = TextCapitalization.none}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: c,
          keyboardType: keys,
          textCapitalization: caps,
          style: const TextStyle(fontSize: 17),
          decoration: InputDecoration(labelText: label, hintText: hint, prefixIcon: icon == null ? null : Icon(icon), errorText: error),
          onChanged: error == null ? null : (_) => setState(() => _nameError = null),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('New customer', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _field(_name, 'Shop / customer name *', icon: Icons.storefront_outlined, error: _nameError, caps: TextCapitalization.words),
        _field(_mobile, 'Mobile', hint: 'e.g. 9xxxxxxx', keys: TextInputType.phone, icon: Icons.phone_outlined),
        _field(_trn, 'TRN / VAT number (15 digits)', keys: TextInputType.number, icon: Icons.receipt_long_outlined, error: _trnError),
        _field(_license, 'Trade licence number', icon: Icons.badge_outlined),
        _field(_address, 'Address', icon: Icons.place_outlined, caps: TextCapitalization.sentences),
        _field(_city, 'City / area', icon: Icons.location_city_outlined, caps: TextCapitalization.words),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            value: _emirate.isEmpty ? null : _emirate,
            decoration: const InputDecoration(labelText: 'Emirate', prefixIcon: Icon(Icons.map_outlined)),
            items: [for (final e in emirates) DropdownMenuItem(value: e, child: Text(e))],
            onChanged: (v) => setState(() => _emirate = v ?? ''),
          ),
        ),
        if (context.watch<AppState>().einvoiceOn)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('For UAE e-invoices the shop needs its TRN, trade licence, address and emirate.', style: TextStyle(fontSize: 13, color: AppColors.muted)),
          ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.accentBg, borderRadius: BorderRadius.circular(12)),
          child: Text(
            'Added to route ${s.territory.isEmpty ? '(default territory)' : s.territory}. '
            'You can sell to them now; ERPNext gets the customer with the next sync.',
            style: const TextStyle(fontSize: 13, color: Color(0xFF1E3A8A)),
          ),
        ),
      ]),
      bottomNavigationBar: BottomActions(children: [
        FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Save customer'),
        ),
      ]),
    );
  }
}
