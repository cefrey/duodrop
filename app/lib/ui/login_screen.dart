import 'package:flutter/material.dart';

import '../net/session.dart';
import 'theme.dart';

class LoginScreen extends StatefulWidget {
  final Session session;
  const LoginScreen({super.key, required this.session});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 40),
            const _Logo(),
            const SizedBox(height: 12),
            const Center(
              child: Text('DUODROP', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: 3)),
            ),
            const Center(
              child: Text('Tek tahta · iki oyuncu', style: TextStyle(color: AppColors.textDim)),
            ),
            // MVP: isimle giriş. Google girişi (sunucuda /auth/google hazır) client ID'ler ayarlanınca eklenecek.
            const SizedBox(height: 48),
            TextField(
              controller: _name,
              decoration: _input('İsmin', Icons.person_outline),
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _login(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _login,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Oyna'),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _input(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );

  Future<void> _login() async {
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Bir isim yaz');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.devLogin(_name.text.trim());
    } catch (e) {
      if (mounted) setState(() => _error = 'Sunucuya ulaşılamadı, internet bağlantını kontrol et');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    // İki oyuncunun renklerinde iki parça
    Widget sq(Color c) => Container(
      width: 26,
      height: 26,
      margin: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(6)),
    );
    final a = AppColors.players[0], b = AppColors.players[1];
    return Center(
      child: Column(
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [sq(a), sq(a), sq(a), sq(b)]),
          Row(mainAxisSize: MainAxisSize.min, children: [const SizedBox(width: 30), sq(a), sq(b), sq(b)]),
        ],
      ),
    );
  }
}
