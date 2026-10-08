import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../net/session.dart';
import 'theme.dart';

/// Arkadaş kodu, istekler, arkadaş listesi (çevrimiçi durumu + davet) ve son oynananlar
class FriendsTab extends StatefulWidget {
  final Session session;
  const FriendsTab({super.key, required this.session});

  @override
  State<FriendsTab> createState() => _FriendsTabState();
}

class _FriendsTabState extends State<FriendsTab> {
  final _code = TextEditingController();

  Session get s => widget.session;

  @override
  void initState() {
    super.initState();
    s.refreshFriends();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _add() {
    final c = _code.text.trim();
    if (c.isEmpty) return;
    s.addFriendByCode(c);
    _code.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final f = s.friends;
    if (f == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: () async => s.refreshFriends(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _myCode(f.friendCode),
          const SizedBox(height: 12),
          _addField(),
          if (f.incoming.isNotEmpty) ...[
            _section('İstekler', f.incoming.length),
            Card(
              child: Column(
                children: [
                  for (final u in f.incoming)
                    _tile(
                      u,
                      showStatus: false,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Reddet',
                            icon: const Icon(Icons.close_rounded, color: AppColors.textDim),
                            onPressed: () => s.respondFriend(u.id, false),
                          ),
                          IconButton.filled(
                            tooltip: 'Kabul et',
                            icon: const Icon(Icons.check_rounded),
                            onPressed: () => s.respondFriend(u.id, true),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          _section('Arkadaşlar', f.friends.length),
          if (f.friends.isEmpty)
            const _Empty('Henüz arkadaşın yok. Kodunu paylaş ya da maçta karşılaştığın oyuncuyu ekle.')
          else
            Card(
              child: Column(
                children: [
                  for (final u in f.friends)
                    _tile(
                      u,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(64, 36),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                              elevation: 0,
                            ),
                            onPressed: u.status == 'online' ? () => _invite(u) : null,
                            child: const Text('Oyna'),
                          ),
                          _menu(u),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (f.outgoing.isNotEmpty) ...[
            _section('Gönderilen istekler', f.outgoing.length),
            Card(
              child: Column(
                children: [
                  for (final u in f.outgoing)
                    _tile(
                      u,
                      showStatus: false,
                      trailing: TextButton(onPressed: () => s.removeFriend(u.id), child: const Text('Geri çek')),
                    ),
                ],
              ),
            ),
          ],
          _section('Son oynadıkların', null),
          if (f.recent.isEmpty)
            const _Empty('Maç oynadığın oyuncular burada görünür.')
          else
            Card(
              child: Column(
                children: [for (final u in f.recent) _tile(u, showStatus: false, trailing: _recentAction(u, f))],
              ),
            ),
        ],
      ),
    );
  }

  Widget _myCode(String code) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Arkadaş kodun', style: TextStyle(color: AppColors.textDim, fontSize: 12)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    code,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                      color: AppColors.neon,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Kopyala',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kod kopyalandı')));
            },
          ),
          IconButton(
            tooltip: 'Paylaş',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => SharePlus.instance.share(
              ShareParams(text: "DuoDrop'ta benimle oyna! Beni arkadaş olarak ekle, kodum: $code"),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _addField() => Row(
    children: [
      Expanded(
        child: TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.person_add_alt_1_outlined),
            hintText: 'Arkadaş kodu (DD-…)',
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
      const SizedBox(width: 8),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(72, 48), elevation: 0),
        onPressed: _add,
        child: const Text('Ekle'),
      ),
    ],
  );

  Widget _section(String title, int? count) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(
      count == null ? title : '$title ($count)',
      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.textDim, letterSpacing: 0.5),
    ),
  );

  Widget _tile(FriendEntry u, {required Widget trailing, bool showStatus = true}) {
    final (color, label) = switch (u.status) {
      'online' => (AppColors.neon, 'Çevrimiçi'),
      'playing' => (AppColors.gold, 'Maçta'),
      _ => (AppColors.textDim, 'Çevrimdışı'),
    };
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 12, right: 4),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            backgroundColor: AppColors.surfaceHi,
            child: Text(
              u.name.characters.first.toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.text),
            ),
          ),
          if (showStatus)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: 13,
                height: 13,
                decoration: BoxDecoration(
                  color: u.online ? color : AppColors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: u.online ? AppColors.surface : AppColors.textDim, width: 2),
                ),
              ),
            ),
        ],
      ),
      title: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        showStatus ? 'Lv ${u.level} · $label' : 'Lv ${u.level}',
        style: TextStyle(color: showStatus && u.online ? color : AppColors.textDim, fontSize: 12),
      ),
      trailing: trailing,
    );
  }

  Widget _recentAction(FriendEntry u, FriendsData f) => switch (f.relationOf(u.id)) {
    'friends' => const Padding(
      padding: EdgeInsets.only(right: 12),
      child: Icon(Icons.people_alt_rounded, color: AppColors.neon),
    ),
    'outgoing' => const Padding(
      padding: EdgeInsets.only(right: 12),
      child: Text('İstek gönderildi', style: TextStyle(color: AppColors.textDim, fontSize: 12)),
    ),
    'incoming' => TextButton(onPressed: () => s.respondFriend(u.id, true), child: const Text('Kabul et')),
    _ => IconButton(
      tooltip: 'Arkadaş ekle',
      icon: const Icon(Icons.person_add_alt_1_rounded, color: AppColors.neon),
      onPressed: () => s.addFriend(u.id),
    ),
  };

  Widget _menu(FriendEntry u) => PopupMenuButton<String>(
    icon: const Icon(Icons.more_vert, color: AppColors.textDim),
    onSelected: (v) async {
      final block = v == 'block';
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(block ? '${u.name} engellensin mi?' : '${u.name} arkadaşlıktan çıkarılsın mı?'),
          content: block ? const Text('Seni ekleyemez ve davet gönderemez.') : null,
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(block ? 'Engelle' : 'Çıkar')),
          ],
        ),
      );
      if (ok != true) return;
      block ? s.blockUser(u.id) : s.removeFriend(u.id);
    },
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'remove', child: Text('Arkadaşlıktan çıkar')),
      PopupMenuItem(value: 'block', child: Text('Engelle')),
    ],
  );

  Future<void> _invite(FriendEntry u) async {
    final mode = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${u.name} ile oyna', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(c, 'versus'),
                icon: const Icon(Icons.sports_mma_rounded),
                label: const Text('Rekabet'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(c, 'coop'),
                icon: const Icon(Icons.handshake_rounded),
                label: const Text('İşbirliği'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mode != null) s.inviteFriend(u.id, mode);
  }
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    child: Text(text, style: const TextStyle(color: AppColors.textDim)),
  );
}
