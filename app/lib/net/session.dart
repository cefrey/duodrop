import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../game/match_state.dart';
import 'social.dart';

export 'social.dart';

class UserInfo {
  final String id, displayName;
  final String? avatarUrl;
  final String friendCode;
  final int level, xp, xpNext, diamonds, games, wins, bestScore;
  UserInfo({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.friendCode = '',
    required this.level,
    required this.xp,
    required this.xpNext,
    this.diamonds = 0,
    this.games = 0,
    this.wins = 0,
    this.bestScore = 0,
  });
  factory UserInfo.fromJson(Map<String, dynamic> j) => UserInfo(
    id: j['id'] as String,
    displayName: j['displayName'] as String,
    avatarUrl: j['avatarUrl'] as String?,
    friendCode: j['friendCode'] as String? ?? '',
    level: j['level'] as int,
    xp: j['xp'] as int,
    xpNext: j['xpNext'] as int? ?? 100,
    diamonds: j['diamonds'] as int? ?? 0,
    games: j['games'] as int? ?? 0,
    wins: j['wins'] as int? ?? 0,
    bestScore: j['bestScore'] as int? ?? 0,
  );
}

/// idle: ana sayfa, queued: rastgele eşleşme, room: oda kodu, inviting: arkadaşın cevabı bekleniyor
enum Lobby { idle, queued, room, inviting }

/// Giriş, sunucu bağlantısı ve lobi durumu. Uygulamanın kökünde tek örnek.
class Session extends ChangeNotifier {
  /// Yayındaki sunucu. Kullanıcı değiştiremez; geliştirmede derlerken verilir:
  /// `flutter run --dart-define=SERVER_URL=http://127.0.0.1:8080` (scripts/dev-phone.sh)
  static const defaultServerUrl = String.fromEnvironment('SERVER_URL', defaultValue: 'https://karaokedi.com/duodrop');

  Session({this.serverUrl = defaultServerUrl});

  final String serverUrl;
  String? token;
  UserInfo? user;
  bool connected = false;
  Lobby lobby = Lobby.idle;
  String? roomCode;
  String lobbyMode = 'versus';
  MatchState? match;
  String? lastError;

  /// Hata olmayan bilgi mesajları (alt çubukta gösterilir)
  String? lastInfo;
  FriendsData? friends;

  /// Bize gelen, henüz cevaplanmamış maç daveti
  InviteInfo? incomingInvite;

  /// Bizim gönderdiğimiz, cevap bekleyen davet
  InviteInfo? outgoingInvite;

  WebSocketChannel? _ws;
  StreamSubscription? _sub;
  Timer? _reconnect;
  Timer? _ping;
  Timer? _wsTimeout;

  /// Bağlantı kuşağı: kapatılan bağlantının geç gelen olayları ve yoklama döngüsü kendini bitirir
  int _gen = 0;

  /// WebSocket hiç kurulamadıysa (ör. paylaşımlı hosting iletmiyor) HTTP yoklamaya geçilir
  bool _useHttp = false;
  bool _wsWorked = false;
  final http.Client _http = http.Client();
  String? _sid;
  final List<Map<String, dynamic>> _outbox = [];
  bool _flushing = false;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    // Eski sürümler sunucu adresini kaydediyordu; artık adres sabit. Başka sunucudan kalan
    // token burada geçersizse ilk bağlantıda 401 alınır ve giriş ekranına dönülür.
    await prefs.remove('serverUrl');
    token = prefs.getString('token');
    if (token != null) _connect();
    notifyListeners();
  }

  Future<void> devLogin(String name) async {
    final res = await http.post(
      Uri.parse('$serverUrl/auth/dev'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({'name': name}),
    );
    if (res.statusCode != 200) throw Exception('Giriş başarısız (${res.statusCode})');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    token = j['token'] as String;
    user = UserInfo.fromJson(j['user'] as Map<String, dynamic>);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', token!);
    _connect();
    notifyListeners();
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    token = null;
    user = null;
    match = null;
    friends = null;
    incomingInvite = null;
    outgoingInvite = null;
    lobby = Lobby.idle;
    _closeSocket();
    notifyListeners();
  }

  void quickPlay(String mode) => _sendLobby({'t': 'queue', 'mode': mode}, mode);
  void createRoom(String mode) => _sendLobby({'t': 'createRoom', 'mode': mode}, mode);
  void joinRoom(String code) => send({'t': 'joinRoom', 'code': code.trim().toUpperCase()});

  void cancelLobby() {
    send({'t': lobby == Lobby.inviting ? 'inviteCancel' : 'cancelQueue'});
    lobby = Lobby.idle;
    roomCode = null;
    outgoingInvite = null;
    notifyListeners();
  }

  // --- Arkadaşlar
  void refreshFriends() => send({'t': 'friends'});
  void addFriendByCode(String code) => send({'t': 'friendAdd', 'code': code.trim()});
  void addFriend(String userId) => send({'t': 'friendAdd', 'userId': userId});
  void respondFriend(String userId, bool accept) => send({'t': 'friendRespond', 'userId': userId, 'accept': accept});
  void removeFriend(String userId) => send({'t': 'friendRemove', 'userId': userId});
  void blockUser(String userId) => send({'t': 'block', 'userId': userId});

  // --- Davetler
  void inviteFriend(String userId, String mode) {
    lobbyMode = mode;
    send({'t': 'invite', 'userId': userId, 'mode': mode});
  }

  void respondInvite(bool accept) {
    final inv = incomingInvite;
    if (inv == null) return;
    send({'t': 'inviteRespond', 'id': inv.id, 'accept': accept});
    incomingInvite = null;
    notifyListeners();
  }

  void leaveMatch() {
    if (match?.result == null) send({'t': 'leave'});
    match = null;
    notifyListeners();
  }

  void clearError() => lastError = null;
  void clearInfo() => lastInfo = null;

  void send(Map<String, dynamic> m) {
    if (!_useHttp) return _ws?.sink.add(jsonEncode(m));
    if (_sid == null) return;
    _outbox.add(m);
    _flush();
  }

  void _sendLobby(Map<String, dynamic> m, String mode) {
    lobbyMode = mode;
    send(m);
  }

  void _connect() {
    _closeSocket();
    final gen = _gen;
    if (_useHttp) {
      _pollLoop(gen);
      return;
    }
    final wsUrl = serverUrl.replaceFirst(RegExp(r'^http'), 'ws');
    final ch = WebSocketChannel.connect(Uri.parse('$wsUrl/ws?token=$token'));
    _ws = ch;
    ch.ready.catchError((_) {}); // hata stream'den de gelir; burada yakalanmazsa "Unhandled Exception" basar
    _sub = ch.stream.listen(
      (data) => _onMessage(jsonDecode(data as String) as Map<String, dynamic>),
      onDone: () => _onWsEnded(gen),
      onError: (_) => _onWsEnded(gen),
    );
    _ping = Timer.periodic(const Duration(seconds: 20), (_) => send({'t': 'ping'}));
    _wsTimeout = Timer(const Duration(seconds: 5), () {
      if (gen == _gen && !connected) _onWsEnded(gen);
    });
  }

  /// WebSocket kapandı. Bu sunucuda hiç kurulamadıysa HTTP yoklamaya geç, yoksa normal yeniden bağlan.
  void _onWsEnded(int gen) {
    if (gen != _gen) return;
    if (_wsWorked || token == null) {
      _onClosed();
      return;
    }
    _useHttp = true;
    _connect();
  }

  /// HTTP yoklama bağlantısı (protocol.md, "HTTP yoklama"): aç, sonra sunucu mesajlarını sürekli çek
  Future<void> _pollLoop(int gen) async {
    try {
      final res = await _http
          .post(Uri.parse('$serverUrl/rt/open'), headers: {'authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 10));
      if (gen != _gen) return;
      if (res.statusCode != 200) return _onClosed();
      _sid = (jsonDecode(res.body) as Map<String, dynamic>)['sid'] as String;
      while (gen == _gen) {
        final res = await _http
            .post(Uri.parse('$serverUrl/rt/poll'), headers: {'x-sid': _sid!})
            .timeout(const Duration(seconds: 30));
        if (gen != _gen) return;
        if (res.statusCode != 200) break;
        for (final m in (jsonDecode(res.body) as Map<String, dynamic>)['msgs'] as List) {
          if (gen != _gen) return; // ör. 'replaced' ile oturum kapandı
          _onMessage(m as Map<String, dynamic>);
        }
      }
    } catch (_) {
      // ağ hatası: aşağıda yeniden bağlanılır
    }
    if (gen == _gen) _onClosed();
  }

  /// Bekleyen mesajları sırayla gönderir (aynı anda tek istek, sıra bozulmasın)
  Future<void> _flush() async {
    if (_flushing) return;
    _flushing = true;
    final gen = _gen;
    while (_outbox.isNotEmpty && gen == _gen && _sid != null) {
      final n = _outbox.length < 50 ? _outbox.length : 50;
      final batch = _outbox.sublist(0, n);
      _outbox.removeRange(0, n);
      try {
        final res = await _http
            .post(
              Uri.parse('$serverUrl/rt/send'),
              headers: {'x-sid': _sid!, 'content-type': 'application/json'},
              body: jsonEncode({'msgs': batch}),
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 410) break; // bağlantı kapandı; yoklama döngüsü yeniden bağlanır
      } catch (_) {
        break;
      }
    }
    _flushing = false;
  }

  void _closeSocket() {
    _gen++;
    _reconnect?.cancel();
    _ping?.cancel();
    _wsTimeout?.cancel();
    _sub?.cancel();
    _ws?.sink.close();
    _ws = null;
    _sid = null;
    _outbox.clear();
    connected = false;
  }

  Future<void> _onClosed() async {
    connected = false;
    _ping?.cancel();
    notifyListeners();
    if (token == null) return;
    // Oturum geçersizse (ör. sunucu kullanıcıyı tanımıyor) giriş ekranına dön
    try {
      final res = await http
          .get(Uri.parse('$serverUrl/me'), headers: {'authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 3));
      if (res.statusCode == 401) return await logout();
    } catch (_) {
      // sunucuya ulaşılamıyor: aşağıda tekrar denenecek
    }
    // Kısa süreli kopmalarda maçı kaybetmemek için otomatik yeniden bağlan
    if (token != null) _reconnect = Timer(const Duration(seconds: 2), _connect);
  }

  InviteInfo _invite(Map<String, dynamic> m, dynamic who) => InviteInfo(
    m['id'] as String,
    m['mode'] as String,
    FriendEntry.fromJson(who as Map<String, dynamic>),
    DateTime.now().add(Duration(milliseconds: m['ttlMs'] as int? ?? 30000)),
  );

  void _onMessage(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'hello':
        connected = true;
        _wsTimeout?.cancel();
        if (!_useHttp) _wsWorked = true;
        user = UserInfo.fromJson(m['user'] as Map<String, dynamic>);
      case 'queued':
        lobby = Lobby.queued;
      case 'roomCreated':
        lobby = Lobby.room;
        roomCode = m['code'] as String;
      case 'matchStart':
        lobby = Lobby.idle;
        roomCode = null;
        incomingInvite = null;
        outgoingInvite = null;
        if (match != null && match!.matchId == m['matchId']) {
          match!.restart(m); // yeniden bağlanma
        } else {
          match = MatchState(m, send);
        }
      case 'error':
        lastError = m['msg'] as String?;
        if (m['code'] == 'replaced') {
          // Başka cihaz bağlandı: kayıtlı token da silinir, yoksa uygulama yeniden açılınca
          // tekrar bağlanıp diğer cihazı düşürür ve iki cihaz birbirini atıp durur
          logout();
          return;
        }
      case 'friends':
        friends = FriendsData.fromJson(m);
      case 'presence':
        friends = friends?.withPresence(m['userId'] as String, m['status'] as String);
      case 'friendResult':
        lastInfo = m['msg'] as String?;
      case 'friendRequest':
        lastInfo = '${(m['from'] as Map)['name']} sana arkadaşlık isteği gönderdi';
      case 'invite':
        incomingInvite = _invite(m, m['from']);
      case 'inviteSent':
        outgoingInvite = _invite(m, m['to']);
        lobbyMode = m['mode'] as String;
        lobby = Lobby.inviting;
      case 'inviteEnded':
        final id = m['id'];
        if (incomingInvite?.id == id) incomingInvite = null;
        final out = outgoingInvite;
        if (out?.id == id) {
          outgoingInvite = null;
          if (lobby == Lobby.inviting) lobby = Lobby.idle;
          lastInfo = switch (m['reason']) {
            'declined' => '${out!.other.name} daveti reddetti',
            'expired' => '${out!.other.name} cevap vermedi',
            'unavailable' => '${out!.other.name} şu an oynayamıyor',
            _ => null,
          };
        }
      case 'progress':
        // maç sonu: yeni level/XP/elmas bakiyesi
        user = UserInfo.fromJson(m['user'] as Map<String, dynamic>);
        match?.onMessage(m);
      case 'pong':
        return;
      default:
        match?.onMessage(m);
        return;
    }
    notifyListeners();
  }
}
