import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/game_client.dart';
import '../net/server_url.dart';
import '../widgets/player_avatar.dart';
import 'kick.dart';

/// The waiting room for games with more than two players: room code,
/// invite link, everyone who has joined, optional game settings, and a
/// start button once at least two are here.
class GroupLobby extends StatelessWidget {
  const GroupLobby({
    super.key,
    required this.client,
    required this.title,
    required this.description,
    required this.maxPlayers,
    this.minPlayers = 2,
    required this.onStart,
    this.settings,
  });

  final GameClient client;
  final String title;
  final String description;
  final int maxPlayers;

  /// Connected players needed before the game can start.
  final int minPlayers;
  final VoidCallback onStart;

  /// Shown above the start button, e.g. how many turns each.
  final Widget? settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = client.code ?? '';
    final seated = ((client.state['players'] as List?) ?? const []).toSet();
    final players = [
      for (final p in client.players)
        if (seated.contains(p.id)) p,
    ];
    final connected = players.where((p) => p.connected).length;
    final ready = connected >= minPlayers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title,
            textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text(
          description,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text('Room code', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                SelectableText(
                  code,
                  style: theme.textTheme.displayMedium
                      ?.copyWith(letterSpacing: 8, fontWeight: FontWeight.w600),
                ),
                if (kIsWeb) ...[
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(
                          text: inviteLink(code, gameId: client.gameId)));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Invite link copied. '
                                  'Send it to everyone who is playing.')),
                        );
                      }
                    },
                    icon: const Icon(Icons.link),
                    label: const Text('Copy invite link'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('Players ${players.length} of $maxPlayers',
            style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final p in players)
              TweenAnimationBuilder<double>(
                key: ValueKey(p.id),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.elasticOut,
                builder: (context, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Chip(
                  avatar: PlayerAvatar(
                    id: p.id,
                    name: p.name,
                    size: 24,
                    dimmed: !p.connected,
                  ),
                  label: Text([
                    p.name,
                    if (p.id == players.first.id) '(host)',
                    if (p.id == client.playerId) '(you)',
                    if (!p.connected) '(reconnecting…)',
                  ].join(' ')),
                  // The host can remove anyone else.
                  onDeleted: client.isHost && p.id != client.playerId
                      ? () => confirmKick(context, client, p)
                      : null,
                  deleteButtonTooltipMessage: 'Remove ${p.name}',
                ),
              ),
            if (players.length < maxPlayers)
              Chip(
                avatar: const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                label: Text(players.length < minPlayers
                    ? 'Waiting for ${minPlayers - players.length} more…'
                    : 'Room for more'),
              ),
          ],
        ),
        if (settings != null) ...[
          const SizedBox(height: 20),
          settings!,
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: ready ? onStart : null,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          child: Text(ready
              ? 'Start with $connected players'
              : 'Needs at least $minPlayers players'),
        ),
      ],
    );
  }
}
