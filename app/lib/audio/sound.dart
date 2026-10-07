import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Sfx { diamondAppear, diamondCollect, lineClear }

const _sfxFiles = {
  Sfx.diamondAppear: 'audio/diamond_appear.wav',
  Sfx.diamondCollect: 'audio/diamond_collect.wav',
  Sfx.lineClear: 'audio/line_clear.wav',
};

/// Arka plan müziği + efektler. init() çağrılmazsa (ör. testlerde) hiçbir şey çalmaz.
class Sound extends ChangeNotifier with WidgetsBindingObserver {
  static final instance = Sound._();
  Sound._();

  bool musicOn = true;
  bool sfxOn = true;

  AudioPlayer? _music;
  final Map<Sfx, AudioPlayer> _sfx = {};
  bool _ready = false;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    musicOn = prefs.getBool('musicOn') ?? true;
    sfxOn = prefs.getBool('sfxOn') ?? true;
    try {
      // Müzik ve efektler birbirini susturmasın
      await AudioPlayer.global.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
      );
      _music = AudioPlayer()
        ..setReleaseMode(ReleaseMode.loop)
        ..setVolume(0.45);
      for (final e in _sfxFiles.entries) {
        final p = AudioPlayer()..setPlayerMode(PlayerMode.lowLatency);
        await p.setSource(AssetSource(e.value));
        await p.setReleaseMode(ReleaseMode.stop);
        _sfx[e.key] = p;
      }
      _ready = true;
      WidgetsBinding.instance.addObserver(this);
      if (musicOn) await _music!.play(AssetSource('audio/music.mp3'));
    } catch (e) {
      debugPrint('Ses başlatılamadı: $e');
    }
  }

  Future<void> play(Sfx s) async {
    if (!_ready || !sfxOn) return;
    final p = _sfx[s]!;
    try {
      await p.stop();
      await p.resume();
    } catch (_) {}
  }

  Future<void> setMusic(bool on) async {
    musicOn = on;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool('musicOn', on);
    if (!_ready) return;
    if (on) {
      await _music!.play(AssetSource('audio/music.mp3'));
    } else {
      await _music!.pause();
    }
  }

  Future<void> setSfx(bool on) async {
    sfxOn = on;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool('sfxOn', on);
  }

  /// Uygulama arka plana geçince müziği durdur, dönünce devam et
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_ready || !musicOn) return;
    if (state == AppLifecycleState.resumed) {
      _music!.resume();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _music!.pause();
    }
  }
}
