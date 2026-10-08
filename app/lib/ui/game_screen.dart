import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound.dart';
import '../game/match_state.dart';
import '../net/session.dart';
import 'board_view.dart';
import 'theme.dart';

class GameScreen extends StatefulWidget {
  final Session session;
  const GameScreen({super.key, required this.session});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  int _lastLockAt = 0;
  int _lastIdx = -1;
  Timer? _later;

  @override
  void dispose() {
    _later?.cancel();
    super.dispose();
  }

  MatchState get m => widget.session.match!;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => _confirmLeave(),
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: m,
            builder: (context, _) {
              _feedback();
              return Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Column(
                      children: [
                        _topBar(),
                        const SizedBox(height: 8),
                        _turnBanner(),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Center(child: BoardView(m: m)),
                              ),
                              const SizedBox(width: 10),
                              _sidePanel(),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        _controls(),
                      ],
                    ),
                  ),
                  if (m.result != null) _gameOver(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Kilitlenme ve yeni parça olaylarında ses + titreşim
  void _feedback() {
    final l = m.lastLock;
    if (l != null && l.at != _lastLockAt) {
      _lastLockAt = l.at;
      if (l.cleared > 0) {
        // Gözler ıkındıktan sonra satır patladığı anda
        final mine = l.owner == m.you;
        _later = Timer(const Duration(milliseconds: squintMs), () {
          if (l.gems > 0) {
            Sound.instance.play(Sfx.diamondCollect);
            if (mine) HapticFeedback.heavyImpact();
          } else {
            Sound.instance.play(Sfx.lineClear);
            HapticFeedback.mediumImpact();
          }
        });
      }
    }
    // Elmaslı parça tahtaya ilk çıktığında
    if (m.idx != _lastIdx) {
      _lastIdx = m.idx;
      if (m.piece.diamond && m.result == null) Sound.instance.play(Sfx.diamondAppear);
    }
  }

  Widget _topBar() {
    return Row(
      children: [
        IconButton(onPressed: _confirmLeave, icon: const Icon(Icons.close_rounded)),
        Expanded(child: _playerCard(0)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Column(
            children: [
              Text(
                m.mode == 'coop' ? 'İŞBİRLİĞİ' : 'REKABET',
                style: const TextStyle(fontSize: 10, letterSpacing: 1.2, color: AppColors.textDim),
              ),
              if (m.mode == 'coop')
                Text(
                  '${m.scores[0] + m.scores[1]}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.gold),
                )
              else
                const Text('VS', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            ],
          ),
        ),
        Expanded(child: _playerCard(1)),
        ListenableBuilder(
          listenable: Sound.instance,
          builder: (context, _) {
            final on = Sound.instance.musicOn || Sound.instance.sfxOn;
            return IconButton(
              onPressed: () {
                Sound.instance.setMusic(!on);
                Sound.instance.setSfx(!on);
              },
              icon: Icon(on ? Icons.volume_up_rounded : Icons.volume_off_rounded),
            );
          },
        ),
      ],
    );
  }

  Widget _playerCard(int i) {
    final p = m.players[i];
    final active = m.active == i && m.result == null;
    final color = AppColors.player(i, m.you);
    final disconnected = i != m.you && !m.opponentConnected;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: active ? color.withValues(alpha: 0.18) : AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: active ? color : Colors.transparent, width: 2),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: color,
            child: Text(
              p.name.characters.first.toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.black, fontSize: 13),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  i == m.you ? 'Sen' : p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: disconnected ? AppColors.textDim : null,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      Text('${m.scores[i]}', style: const TextStyle(fontSize: 12, color: AppColors.gold)),
                      if (m.combos[i] >= 2) ...[
                        const SizedBox(width: 4),
                        Text(
                          '🔥${m.combos[i]} COMBO',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFFF8A3D)),
                        ),
                      ],
                      const SizedBox(width: 6),
                      const Icon(Icons.diamond, size: 12, color: AppColors.diamond),
                      Text('${m.diamonds[i]}', style: const TextStyle(fontSize: 12, color: AppColors.diamond)),
                      if (disconnected) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.wifi_off, size: 12, color: AppColors.textDim),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _turnBanner() {
    final mine = m.myTurn;
    final color = AppColors.player(m.active, m.you);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: mine ? 0.9 : 0.25),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.piece.diamond) ...[
              const Icon(Icons.diamond, color: AppColors.diamond, size: 18),
              const SizedBox(width: 6),
            ],
            Text(
              mine ? 'Senin sıran!${_pieceNote()}' : 'Rakibin sırası.${_pieceNote()}',
              style: TextStyle(fontWeight: FontWeight.w800, color: mine ? Colors.black : AppColors.text),
            ),
          ],
        ),
      ),
    );
  }

  String _pieceNote() {
    final p = m.piece;
    if (p.type == 'X') return ' Elmas joker!';
    return p.diamond ? ' Elmaslı parça!' : '';
  }

  Widget _sidePanel() {
    return SizedBox(
      width: 64,
      child: Column(
        children: [
          const Text('SIRADAKİ', style: TextStyle(fontSize: 9, letterSpacing: 1, color: AppColors.textDim)),
          const SizedBox(height: 6),
          for (var k = 0; k < 4 && k < m.queue.length; k++)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                // Bu parçayı kim yerleştirecek
                border: Border(left: BorderSide(color: AppColors.player((m.idx + 1 + k) % 2, m.you), width: 3)),
              ),
              child: MiniPiece(piece: m.queue[k], owner: (m.idx + 1 + k) % 2, you: m.you, size: k == 0 ? 52 : 44),
            ),
          const Spacer(),
          _stat('SATIR', '${m.lines}'),
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 9, letterSpacing: 1, color: AppColors.textDim)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      ],
    ),
  );

  Widget _controls() {
    final enabled = m.myTurn;
    Widget b(IconData icon, String a, {bool big = false}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: _HoldButton(
          enabled: enabled,
          repeat: a == 'L' || a == 'R' || a == 'SD',
          onPress: () => m.input(a),
          child: Icon(icon, size: big ? 30 : 26),
        ),
      ),
    );
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: enabled ? 1 : 0.35,
      child: Row(
        children: [
          b(Icons.rotate_left_rounded, 'CCW'),
          b(Icons.chevron_left_rounded, 'L', big: true),
          b(Icons.keyboard_arrow_down_rounded, 'SD', big: true),
          b(Icons.chevron_right_rounded, 'R', big: true),
          b(Icons.rotate_right_rounded, 'CW'),
          b(Icons.vertical_align_bottom_rounded, 'HD'),
        ],
      ),
    );
  }

  Widget _gameOver() {
    final r = m.result!;
    final mine = r.rewards[m.you];
    final String title;
    if (r.reason == 'leave' || r.reason == 'abandon') {
      title = r.quitter == m.you ? 'Maçtan ayrıldın' : 'Rakip maçtan ayrıldı';
    } else if (m.mode == 'coop') {
      title = 'Birlikte ${mine.score} puan!';
    } else {
      final a = r.rewards[m.you].score, b = r.rewards[m.opponent].score;
      title = a > b ? 'Kazandın!' : (a < b ? 'Kaybettin' : 'Berabere');
    }
    return Container(
      color: Colors.black.withValues(alpha: 0.7),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _reward(Icons.star_rounded, AppColors.gold, '+${mine.score}', 'puan'),
                  const SizedBox(width: 28),
                  _reward(Icons.diamond, AppColors.diamond, '+${mine.diamonds}', 'elmas'),
                ],
              ),
              const SizedBox(height: 20),
              _xpBar(),
              const SizedBox(height: 16),
              _addOpponent(),
              const SizedBox(height: 16),
              FilledButton(onPressed: widget.session.leaveMatch, child: const Text('Ana Sayfa')),
            ],
          ),
        ),
      ),
    );
  }

  /// Rakip henüz arkadaş değilse "Arkadaş ekle"
  Widget _addOpponent() {
    final opp = m.players[m.opponent];
    final rel = widget.session.friends?.relationOf(opp.id) ?? 'none';
    final (IconData icon, String label, VoidCallback? onTap) = switch (rel) {
      'friends' => (Icons.people_alt_rounded, '${opp.name} arkadaşın', null),
      'outgoing' => (Icons.schedule_rounded, 'İstek gönderildi', null),
      'incoming' => (
        Icons.person_add_alt_1_rounded,
        'İsteğini kabul et',
        () => widget.session.respondFriend(opp.id, true),
      ),
      _ => (Icons.person_add_alt_1_rounded, '${opp.name} adlı oyuncuyu ekle', () => widget.session.addFriend(opp.id)),
    };
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  /// Sunucu sonucu kaydedince gelen XP / level bilgisi
  Widget _xpBar() {
    final p = m.progress;
    if (p == null) {
      return const SizedBox(height: 44, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    return Column(
      children: [
        if (p.leveledUp)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'LEVEL ATLADIN!  Lv ${p.level}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.neon),
            ),
          ),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(6)),
              child: Text(
                'Lv ${p.level}',
                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: p.xp / p.xpNext),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: 8,
                    backgroundColor: AppColors.surfaceHi,
                    color: AppColors.gold,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '+${p.xpGained} XP',
              style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.gold),
            ),
          ],
        ),
      ],
    );
  }

  Widget _reward(IconData icon, Color color, String value, String label) => Column(
    children: [
      Icon(icon, color: color, size: 36),
      Text(
        value,
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color),
      ),
      Text(label, style: const TextStyle(color: AppColors.textDim)),
    ],
  );

  Future<void> _confirmLeave() async {
    if (m.result != null) return widget.session.leaveMatch();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Maçtan çıkılsın mı?'),
        content: Text(m.mode == 'versus' ? 'Rekabet modunda çıkarsan bu maçtan ödül alamazsın.' : 'Maç sona erecek.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Çık')),
        ],
      ),
    );
    if (ok == true) widget.session.leaveMatch();
  }
}

/// Basılı tutunca tekrar eden buton (sağ/sol/aşağı için)
class _HoldButton extends StatefulWidget {
  final bool enabled, repeat;
  final VoidCallback onPress;
  final Widget child;
  const _HoldButton({required this.enabled, required this.repeat, required this.onPress, required this.child});

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  bool _down = false;
  Timer? _timer;

  void _start() {
    if (!widget.enabled) return;
    setState(() => _down = true);
    widget.onPress();
    HapticFeedback.selectionClick();
    if (!widget.repeat) return;
    // 170 ms bekle, sonra her 50 ms'de tekrar et
    _timer = Timer(const Duration(milliseconds: 170), () {
      _timer = Timer.periodic(const Duration(milliseconds: 50), (_) => widget.onPress());
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    if (_down) setState(() => _down = false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _start(),
      onPointerUp: (_) => _stop(),
      onPointerCancel: (_) => _stop(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        height: 58,
        decoration: BoxDecoration(
          color: _down ? AppColors.surfaceHi : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.center,
        child: widget.child,
      ),
    );
  }
}
