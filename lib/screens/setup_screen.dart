import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/saved_login.dart';
import '../state/app_state.dart';
import 'widgets.dart';

/// Login with the same username/email and password as ERPNext.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _form = GlobalKey<FormState>();
  final _url = TextEditingController(text: 'https://');
  final _user = TextEditingController();
  final _pwd = TextEditingController();
  final _territory = TextEditingController();
  bool _busy = false, _hide = true, _remember = true, _hasSaved = false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final saved = await SavedLogin.load();
    if (!mounted) return;
    setState(() {
      _remember = saved.remember;
      _hasSaved = saved.hasSaved;
      if (saved.url.isNotEmpty) _url.text = saved.url;
      _user.text = saved.username;
      _pwd.text = saved.password;
      _territory.text = saved.territory;
    });
  }

  Future<void> _forget() async {
    await SavedLogin.forget();
    if (!mounted) return;
    setState(() {
      _hasSaved = false;
      _remember = false;
      _user.clear();
      _pwd.clear();
      _territory.clear();
    });
    toast(context, 'Saved login removed from this phone');
  }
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
      if (_remember) {
        await SavedLogin.save(url: _url.text, username: _user.text, password: _pwd.text, territory: _territory.text);
      } else {
        await SavedLogin.forget();
      }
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
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _remember,
                onChanged: (v) => setState(() => _remember = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Remember my login', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Saved safely on this phone — next time just tap Sign in'),
              ),
              const SizedBox(height: 12),
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _busy ? null : _login,
                child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Sign in'),
              ),
              if (_hasSaved)
                TextButton(
                  onPressed: _busy ? null : _forget,
                  child: const Text('Forget saved login'),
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
