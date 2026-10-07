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
  late final _url = TextEditingController(text: widget.session.serverUrl);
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
            const SizedBox(height: 48),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black87),
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Google girişi, Google Cloud client ID\'leri ayarlanınca açılacak.')),
              ),
              icon: const Text(
                'G',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF4285F4)),
              ),
              label: const Text('Google ile giriş yap'),
            ),
            const SizedBox(height: 28),
            const Row(
              children: [
                Expanded(child: Divider()),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('geliştirici girişi', style: TextStyle(color: AppColors.textDim, fontSize: 12)),
                ),
                Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: _input('Oyuncu adı', Icons.person_outline),
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _login(),
            ),
            const SizedBox(height: 12),
            TextField(controller: _url, decoration: _input('Sunucu adresi', Icons.dns_outlined)),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: _busy ? null : _login,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Giriş'),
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
      await widget.session.devLogin(_name.text.trim(), _url.text);
    } catch (e) {
      if (mounted) setState(() => _error = 'Sunucuya ulaşılamadı: $e');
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
