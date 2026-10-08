import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/session.dart';
import 'theme.dart';

/// Rastgele eşleşme beklerken veya oda kodu paylaşılırken
class WaitingScreen extends StatelessWidget {
  final Session session;
  const WaitingScreen({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    final room = session.lobby == Lobby.room;
    final invite = session.lobby == Lobby.inviting ? session.outgoingInvite : null;
    final modeName = session.lobbyMode == 'coop' ? 'İşbirliği' : 'Rekabet';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              Text(modeName, style: const TextStyle(color: AppColors.textDim, letterSpacing: 1.5)),
              const SizedBox(height: 8),
              Text(
                invite != null
                    ? '${invite.other.name} bekleniyor'
                    : room
                    ? 'Arkadaşını bekliyorsun'
                    : 'Rakip aranıyor',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 32),
              if (room) ...[
                const Text('Bu kodu arkadaşına gönder', style: TextStyle(color: AppColors.textDim)),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: session.roomCode!));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kod kopyalandı')));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(18)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          session.roomCode ?? '',
                          style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 8),
                        ),
                        const SizedBox(width: 12),
                        const Icon(Icons.copy_rounded, color: AppColors.textDim),
                      ],
                    ),
                  ),
                ),
              ] else
                const SizedBox(width: 64, height: 64, child: CircularProgressIndicator(strokeWidth: 5)),
              if (!room)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text(
                    invite != null
                        ? 'Davetin gönderildi, cevap bekleniyor'
                        : 'Önce senin seviyene yakın oyuncular aranıyor',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textDim),
                  ),
                ),
              const Spacer(),
              OutlinedButton(onPressed: session.cancelLobby, child: const Text('Vazgeç')),
            ],
          ),
        ),
      ),
    );
  }
}
