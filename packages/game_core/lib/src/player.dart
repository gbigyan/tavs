/// Public view of a player in a room. Never includes the reconnect token.
class PlayerInfo {
  const PlayerInfo({
    required this.id,
    required this.name,
    required this.connected,
  });

  factory PlayerInfo.fromJson(Map<String, Object?> json) => PlayerInfo(
        id: json['id'] as String,
        name: json['name'] as String,
        connected: json['connected'] as bool,
      );

  final String id;
  final String name;
  final bool connected;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'connected': connected,
      };
}
