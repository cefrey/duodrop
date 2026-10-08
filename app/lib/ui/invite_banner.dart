import 'dart:async';

import 'package:flutter/material.dart';

import '../net/session.dart';
import 'theme.dart';

/// Arkadaştan gelen maç daveti: ekranın üstünde, süre çubuğuyla
class InviteBanner extends StatefulWidget {
  final Session session;
  const InviteBanner({super.key, required this.session});

  @override
  State<InviteBanner> createState() => _InviteBannerState();
}

class _InviteBannerState extends State<InviteBanner> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 200), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.session.incomingInvite!;
    final left = inv.expiresAt.difference(DateTime.now()).inMilliseconds.clamp(0, 30000);
    return Positioned(
      left: 12,
      right: 12,
      top: MediaQuery.paddingOf(context).top + 8,
      child: Material(
        color: AppColors.surfaceHi,
        elevation: 12,
        shadowColor: AppColors.neon,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.neon, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
              child: Row(
                children: [
                  const Icon(Icons.sports_esports_rounded, color: AppColors.neon, size: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          inv.other.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                        Text(
                          '${inv.modeName} maçına davet ediyor',
                          style: const TextStyle(color: AppColors.textDim, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reddet',
                    icon: const Icon(Icons.close_rounded, color: AppColors.textDim),
                    onPressed: () => widget.session.respondInvite(false),
                  ),
                  IconButton.filled(
                    tooltip: 'Kabul et',
                    icon: const Icon(Icons.check_rounded),
                    onPressed: () => widget.session.respondInvite(true),
                  ),
                ],
              ),
            ),
            LinearProgressIndicator(
              value: left / 30000,
              minHeight: 3,
              backgroundColor: Colors.transparent,
              color: AppColors.neon,
            ),
          ],
        ),
      ),
    );
  }
}
