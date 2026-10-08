import 'package:flutter/material.dart';

import '../audio/sound.dart';
import '../net/session.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  final Session session;
  const HomeScreen({super.key, required this.session});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      _PlayTab(session: widget.session),
      const _FriendsTab(),
      const _ShopTab(),
      _ProfileTab(session: widget.session),
    ];
    return Scaffold(
      body: SafeArea(child: pages[_tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        backgroundColor: AppColors.surface,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.sports_esports_outlined),
            selectedIcon: Icon(Icons.sports_esports),
            label: 'Oyna',
          ),
          NavigationDestination(icon: Icon(Icons.group_outlined), selectedIcon: Icon(Icons.group), label: 'Arkadaşlar'),
          NavigationDestination(
            icon: Icon(Icons.card_giftcard_outlined),
            selectedIcon: Icon(Icons.card_giftcard),
            label: 'Mağaza',
          ),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profil'),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final Session session;
  const _Header({required this.session});

  @override
  Widget build(BuildContext context) {
    final u = session.user;
    final level = u?.level ?? 1;
    final xp = u?.xp ?? 0;
    final need = u?.xpNext ?? 100;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: AppColors.players[0],
              child: Text(
                (u?.displayName ?? '?').characters.first.toUpperCase(),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.black),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(u?.displayName ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(6)),
                        child: Text(
                          'Lv $level',
                          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 11),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: xp / need,
                            minHeight: 6,
                            backgroundColor: AppColors.surfaceHi,
                            color: AppColors.gold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('$xp/$need', style: const TextStyle(fontSize: 10, color: AppColors.textDim)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: AppColors.surfaceHi, borderRadius: BorderRadius.circular(20)),
              child: Row(
                children: [
                  const Icon(Icons.diamond, color: AppColors.diamond, size: 18),
                  const SizedBox(width: 4),
                  Text('${u?.diamonds ?? 0}', style: const TextStyle(fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayTab extends StatefulWidget {
  final Session session;
  const _PlayTab({required this.session});

  @override
  State<_PlayTab> createState() => _PlayTabState();
}

class _PlayTabState extends State<_PlayTab> {
  String _mode = 'versus';

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Header(session: s),
        const SizedBox(height: 28),
        const Center(
          child: Text('DUODROP', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 3)),
        ),
        const Center(
          child: Text('Tek tahta · iki oyuncu · sırayla', style: TextStyle(color: AppColors.textDim)),
        ),
        const SizedBox(height: 28),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'versus', label: Text('Rekabet'), icon: Icon(Icons.bolt)),
            ButtonSegment(value: 'coop', label: Text('İşbirliği'), icon: Icon(Icons.handshake)),
          ],
          selected: {_mode},
          onSelectionChanged: (v) => setState(() => _mode = v.first),
        ),
        const SizedBox(height: 8),
        Text(
          _mode == 'versus'
              ? 'Satırı silen puanı alır. Elmaslı karenin satırını silen elması alır.'
              : 'Puanlar ve elmaslar ortak havuzda toplanır, ikiniz de alırsınız.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textDim, fontSize: 13),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: s.connected ? () => s.quickPlay(_mode) : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Hızlı Oyun'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: s.connected ? () => s.createRoom(_mode) : null,
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('Oda Kur'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: s.connected ? _join : null,
                icon: const Icon(Icons.login),
                label: const Text('Koda Katıl'),
              ),
            ),
          ],
        ),
        if (!s.connected)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 8),
                Flexible(
                  child: Text('Sunucuya bağlanılıyor...', style: TextStyle(color: AppColors.textDim)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _join() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Oda kodu'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          maxLength: 6,
          style: const TextStyle(fontSize: 24, letterSpacing: 6, fontWeight: FontWeight.w800),
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Katıl')),
        ],
      ),
    );
    if (code != null && code.trim().length == 6) widget.session.joinRoom(code);
  }
}

class _ComingSoon extends StatelessWidget {
  final IconData icon;
  final String title, text;
  final Widget? child;
  const _ComingSoon({required this.icon, required this.title, required this.text, this.child});

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
      const SizedBox(height: 16),
      ?child,
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, color: AppColors.textDim),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, style: const TextStyle(color: AppColors.textDim)),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _FriendsTab extends StatelessWidget {
  const _FriendsTab();

  @override
  Widget build(BuildContext context) => _ComingSoon(
    icon: Icons.schedule,
    title: 'Arkadaşlar',
    text: 'Yakında: arkadaş ekleme, çevrimiçi durumu, maça davet etme.',
    child: Column(
      children: [
        TextField(
          enabled: false,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Kullanıcı adı veya arkadaş kodu',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ],
    ),
  );
}

class _ShopTab extends StatelessWidget {
  const _ShopTab();

  static const gifts = [
    ('☕', 'Kahve', 5),
    ('🍵', 'Çay', 5),
    ('🔥', 'Alevli Meyve', 25),
    ('🌹', 'Gül', 10),
    ('🎂', 'Pasta', 50),
    ('👑', 'Taç', 200),
  ];

  @override
  Widget build(BuildContext context) => _ComingSoon(
    icon: Icons.schedule,
    title: 'Hediyeler',
    text:
        'Yakında: elmasla hediye alıp maçta rakibine ya da arkadaşına göndermek. '
        'Elmaslar günlük girişten, puan eşiklerinden ve elmaslı parçalardan kazanılır.',
    child: GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      children: [
        for (final (emoji, name, price) in gifts)
          Card(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 36)),
                  const SizedBox(height: 4),
                  Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.diamond, size: 13, color: AppColors.diamond),
                      Text(' $price', style: const TextStyle(color: AppColors.diamond, fontSize: 13)),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _ProfileTab extends StatelessWidget {
  final Session session;
  const _ProfileTab({required this.session});

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _Header(session: session),
      const SizedBox(height: 16),
      _Stats(user: session.user),
      const SizedBox(height: 16),
      Card(
        child: Column(
          children: [
            const ListTile(leading: Icon(Icons.history), title: Text('Maç geçmişi'), subtitle: Text('Yakında')),
            const ListTile(
              leading: Icon(Icons.inventory_2_outlined),
              title: Text('Envanter'),
              subtitle: Text('Yakında'),
            ),
            ListenableBuilder(
              listenable: Sound.instance,
              builder: (context, _) => Column(
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.music_note_outlined),
                    title: const Text('Müzik'),
                    value: Sound.instance.musicOn,
                    onChanged: Sound.instance.setMusic,
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.graphic_eq),
                    title: const Text('Ses efektleri'),
                    value: Sound.instance.sfxOn,
                    onChanged: Sound.instance.setSfx,
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Sunucu'),
              subtitle: Text(session.serverUrl),
            ),
            ListTile(leading: const Icon(Icons.logout), title: const Text('Çıkış yap'), onTap: session.logout),
          ],
        ),
      ),
    ],
  );
}

class _Stats extends StatelessWidget {
  final UserInfo? user;
  const _Stats({required this.user});

  @override
  Widget build(BuildContext context) {
    final u = user;
    final games = u?.games ?? 0, wins = u?.wins ?? 0;
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.neon),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textDim)),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [stat('$games', 'Maç'), stat('$wins', 'Galibiyet'), stat('${u?.bestScore ?? 0}', 'En iyi skor')],
        ),
      ),
    );
  }
}
