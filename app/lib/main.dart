import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'audio/sound.dart';
import 'net/session.dart';
import 'ui/game_screen.dart';
import 'ui/home_screen.dart';
import 'ui/invite_banner.dart';
import 'ui/login_screen.dart';
import 'ui/theme.dart';
import 'ui/waiting_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final session = Session();
  await session.load();
  Sound.instance.init(); // beklemeden: müzik yüklenirken arayüz açılsın
  runApp(DuoDropApp(session: session));
}

class DuoDropApp extends StatelessWidget {
  final Session session;
  const DuoDropApp({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DuoDrop',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final Widget screen;
          if (session.token == null) {
            screen = LoginScreen(session: session);
          } else if (session.match != null) {
            screen = GameScreen(key: ValueKey(session.match!.matchId), session: session);
          } else if (session.lobby != Lobby.idle) {
            screen = WaitingScreen(session: session);
          } else {
            screen = HomeScreen(session: session);
          }
          return _ErrorListener(
            session: session,
            child: Stack(
              children: [
                screen,
                if (session.incomingInvite != null && session.match == null)
                  InviteBanner(key: ValueKey(session.incomingInvite!.id), session: session),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Sunucudan gelen hata ve bilgi mesajlarını alt bilgi çubuğunda gösterir
class _ErrorListener extends StatelessWidget {
  final Session session;
  final Widget child;
  const _ErrorListener({required this.session, required this.child});

  @override
  Widget build(BuildContext context) {
    final err = session.lastError ?? session.lastInfo;
    if (err != null) {
      session.clearError();
      session.clearInfo();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(err)));
      });
    }
    return child;
  }
}
