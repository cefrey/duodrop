/// Arkadaş listesindeki bir oyuncu
class FriendEntry {
  final String id, name;
  final int level;

  /// 'online' | 'playing' | 'offline' (bekleyen isteklerde boş)
  final String status;

  /// Son oynadıklarda: 'friends' | 'outgoing' | 'incoming' | 'none'
  final String relation;

  const FriendEntry(this.id, this.name, this.level, {this.status = 'offline', this.relation = 'friends'});

  factory FriendEntry.fromJson(Map<String, dynamic> j) => FriendEntry(
    j['id'] as String,
    j['name'] as String,
    j['level'] as int,
    status: j['status'] as String? ?? 'offline',
    relation: j['relation'] as String? ?? 'friends',
  );

  FriendEntry withStatus(String s) => FriendEntry(id, name, level, status: s, relation: relation);

  bool get online => status != 'offline';
}

class FriendsData {
  final String friendCode;
  final List<FriendEntry> friends, incoming, outgoing, recent;

  const FriendsData(this.friendCode, this.friends, this.incoming, this.outgoing, this.recent);

  factory FriendsData.fromJson(Map<String, dynamic> j) {
    List<FriendEntry> list(String k) =>
        (j[k] as List? ?? const []).map((e) => FriendEntry.fromJson(e as Map<String, dynamic>)).toList();
    final friends = list('friends')
      // çevrimiçi olanlar üstte
      ..sort((a, b) => (b.online ? 1 : 0) - (a.online ? 1 : 0));
    return FriendsData(j['friendCode'] as String, friends, list('incoming'), list('outgoing'), list('recent'));
  }

  /// Çevrimiçi durumu değişince listeyi günceller
  FriendsData withPresence(String userId, String status) {
    List<FriendEntry> upd(List<FriendEntry> l) => [for (final f in l) f.id == userId ? f.withStatus(status) : f];
    final friends = upd(this.friends)..sort((a, b) => (b.online ? 1 : 0) - (a.online ? 1 : 0));
    return FriendsData(friendCode, friends, incoming, outgoing, upd(recent));
  }

  /// Bu kullanıcıyla ilişki ('friends' | 'outgoing' | 'incoming' | 'none')
  String relationOf(String userId) {
    if (friends.any((f) => f.id == userId)) return 'friends';
    if (outgoing.any((f) => f.id == userId)) return 'outgoing';
    if (incoming.any((f) => f.id == userId)) return 'incoming';
    return 'none';
  }
}

/// Maç daveti (gelen ya da giden)
class InviteInfo {
  final String id, mode;
  final FriendEntry other;
  final DateTime expiresAt;
  InviteInfo(this.id, this.mode, this.other, this.expiresAt);

  String get modeName => mode == 'coop' ? 'İşbirliği' : 'Rekabet';
}
