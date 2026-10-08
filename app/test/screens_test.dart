import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:duodrop/game/engine.dart';
import 'package:duodrop/game/match_state.dart';
import 'package:duodrop/net/session.dart';
import 'package:duodrop/ui/game_screen.dart';
import 'package:duodrop/ui/home_screen.dart';
import 'package:duodrop/ui/invite_banner.dart';
import 'package:duodrop/ui/theme.dart';

Map<String, dynamic> fakeStart({String mode = 'versus', int you = 0}) {
  final g = Game(1, mode: mode, diamondPermille: 1000);
  return {
    'matchId': 'm1',
    'mode': mode,
    'you': you,
    'players': [
      {'id': 'a', 'name': 'Ayşe', 'level': 3},
      {'id': 'b', 'name': 'Bora', 'level': 4},
    ],
    'state': {
      'board': g.boardString(),
      'gems': g.gemString(),
      'piece': g.piece.toJson(),
      'idx': g.pieceIndex,
      'active': g.activePlayer,
      'queue': g.queue.take(5).map((q) => q.toJson()).toList(),
      'scores': g.scores,
      'diamonds': g.diamonds,
      'combos': g.combos,
      'lines': 0,
      'gravityMs': 1000,
    },
  };
}

Future<void> pumpPhone(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: buildTheme(), home: w));
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('oyun ekranı taşmadan çizilir, sıradaki oyuncu hareket ettirebilir', (t) async {
    final sent = <Map<String, dynamic>>[];
    final s = Session()..token = 'x';
    s.match = MatchState(fakeStart(), sent.add);
    await pumpPhone(t, GameScreen(session: s));
    expect(find.text('Senin sıran! Elmaslı parça!'), findsOneWidget);

    final x0 = s.match!.piece.x;
    await t.tap(find.byIcon(Icons.chevron_left_rounded));
    await t.pump(const Duration(milliseconds: 100));
    expect(s.match!.piece.x, x0 - 1); // tahmin: anında hareket
    expect(sent.single['a'], 'L');
  });

  testWidgets('rakibin sırasında girdi gönderilmez', (t) async {
    final sent = <Map<String, dynamic>>[];
    final s = Session()..token = 'x';
    s.match = MatchState(fakeStart(you: 1), sent.add);
    await pumpPhone(t, GameScreen(session: s));
    expect(find.text('Rakibin sırası. Elmaslı parça!'), findsOneWidget);
    await t.tap(find.byIcon(Icons.chevron_left_rounded));
    await t.pump(const Duration(milliseconds: 100));
    expect(sent, isEmpty);
  });

  testWidgets('maç sonu ekranı', (t) async {
    final s = Session()..token = 'x';
    s.match = MatchState(fakeStart(mode: 'coop'), (_) {});
    s.match!.onMessage({
      't': 'gameOver',
      'reason': 'topout',
      'rewards': [
        {'score': 500, 'diamonds': 3},
        {'score': 500, 'diamonds': 3},
      ],
      'scores': [300, 200],
      'diamonds': [1, 2],
    });
    s.match!.onMessage({
      't': 'progress',
      'outcome': 'coop',
      'xpGained': 60,
      'levelBefore': 1,
      'user': {'level': 2, 'xp': 10, 'xpNext': 283},
    });
    await pumpPhone(t, GameScreen(session: s));
    expect(find.text('Birlikte 500 puan!'), findsOneWidget);
    expect(find.text('+3'), findsOneWidget);
    expect(find.text('+60 XP'), findsOneWidget);
    expect(find.text('LEVEL ATLADIN!  Lv 2'), findsOneWidget);
    expect(find.text('Bora adlı oyuncuyu ekle'), findsOneWidget);
  });

  testWidgets('ana sayfa sekmeleri', (t) async {
    final s = Session()
      ..token = 'x'
      ..user = UserInfo(
        id: 'u1',
        displayName: 'Ayşe',
        level: 3,
        xp: 120,
        xpNext: 520,
        diamonds: 7,
        games: 12,
        wins: 5,
        bestScore: 2400,
      );
    await pumpPhone(t, HomeScreen(session: s));
    expect(find.text('Hızlı Oyun'), findsOneWidget);
    await t.tap(find.text('Mağaza'));
    await t.pump();
    expect(find.text('Kahve'), findsOneWidget);
    s.friends = FriendsData.fromJson({
      'friendCode': 'DD-7K3P9Q',
      'friends': [
        {'id': 'f1', 'name': 'Cem', 'level': 2, 'status': 'offline'},
        {'id': 'f2', 'name': 'Deniz', 'level': 5, 'status': 'online'},
      ],
      'incoming': [
        {'id': 'f3', 'name': 'Ece', 'level': 1},
      ],
      'outgoing': [],
      'recent': [
        {'id': 'f2', 'name': 'Deniz', 'level': 5, 'relation': 'friends'},
        {'id': 'f4', 'name': 'Fatih', 'level': 7, 'relation': 'none'},
      ],
    });
    await t.tap(find.text('Arkadaşlar').last);
    await t.pump();
    expect(find.text('DD-7K3P9Q'), findsOneWidget);
    expect(find.text('İstekler (1)'), findsOneWidget);
    expect(find.text('Arkadaşlar (2)'), findsOneWidget);
    // çevrimiçi arkadaş üstte, sadece o davet edilebilir
    expect(t.getTopLeft(find.text('Deniz').first).dy, lessThan(t.getTopLeft(find.text('Cem')).dy));
    expect(find.text('Lv 5 · Çevrimiçi'), findsOneWidget);
    expect(find.text('Fatih'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('gelen davet bildirimi', (t) async {
    final s = Session()..token = 'x';
    s.incomingInvite = InviteInfo(
      'i1',
      'coop',
      const FriendEntry('f2', 'Deniz', 5),
      DateTime.now().add(const Duration(seconds: 30)),
    );
    await pumpPhone(
      t,
      Stack(
        children: [
          const Scaffold(),
          InviteBanner(session: s),
        ],
      ),
    );
    expect(find.text('Deniz'), findsOneWidget);
    expect(find.text('İşbirliği maçına davet ediyor'), findsOneWidget);
    await t.tap(find.byTooltip('Kabul et'));
    expect(s.incomingInvite, isNull);
  });
}
