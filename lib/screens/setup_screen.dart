import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/local_store.dart';
import '../state/app_state.dart';

/// Login with the same username/email and password as ERPNext.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _form = GlobalKey<FormState>();
  final _url = TextEditingController(text: LocalStore.settings.get('url', defaultValue: 'https://') as String);
  final _user = TextEditingController(text: LocalStore.settings.get('username', defaultValue: '') as String);
  final _pwd = TextEditingController();
  final _territory = TextEditingController();
  bool _busy = false, _hide = true;
  String? _error;

  Future<String?> _chooseVan(List<Map<String, dynamic>> profiles) => showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Choose your van', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            ...profiles.map((p) => ListTile(
                  leading: const Icon(Icons.local_shipping_outlined),
                  title: Text(p['name']),
                  subtitle: Text('${p['warehouse']} · ${p['company']}'),
                  onTap: () => Navigator.pop(context, p['name'] as String),
                )),
            const SizedBox(height: 8),
          ]),
        ),
      );

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().connect(
            url: _url.text,
            username: _user.text,
            password: _pwd.text,
            territory: _territory.text,
            chooseProfile: _chooseVan,
          );
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _req(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 24),
              Text('Van Sales', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Text('Sign in with your ERPNext account'),
              const SizedBox(height: 24),
              TextFormField(
                controller: _url,
                decoration: const InputDecoration(labelText: 'Site URL', hintText: 'https://erp.example.com'),
                keyboardType: TextInputType.url,
                validator: _req,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _user,
                decoration: const InputDecoration(labelText: 'Email or username'),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.username],
                validator: _req,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _pwd,
                obscureText: _hide,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(
                  labelText: 'Password',
                  suffixIcon: IconButton(
                    tooltip: _hide ? 'Show password' : 'Hide password',
                    icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _hide = !_hide),
                  ),
                ),
                validator: _req,
                onFieldSubmitted: (_) => _login(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _territory,
                decoration: const InputDecoration(labelText: 'Route territory (optional)', helperText: 'Only customers in this Territory appear on the route'),
              ),
              const SizedBox(height: 24),
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _busy ? null : _login,
                child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Sign in'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Your van is picked automatically from the POS Profiles assigned to you.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
