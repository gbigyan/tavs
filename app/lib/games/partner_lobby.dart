import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:game_core/game_core.dart';

import '../net/game_client.dart';
import '../net/server_url.dart';

/// The waiting room every two-player game starts in: room code, invite
/// link, who is here, and a start button once the partner arrives.
class PartnerLobby extends StatelessWidget {
  const PartnerLobby({
    super.key,
    required this.client,
    required this.title,
    required this.description,
  });

  final GameClient client;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = client.code ?? '';
    final me = client.playerId;
    final you = client.players.firstWhere(
      (p) => p.id == me,
      orElse: () => const PlayerInfo(id: '', name: 'You', connected: true),
    );
    final partner = partnerOf(client);
    final ready = partner != null && partner.connected;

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
        const SizedBox(height: 24),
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
                                  'Send it to your partner.')),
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
        ListTile(
          leading: const Icon(Icons.person),
          title: Text('${you.name} (you)'),
        ),
        ListTile(
          leading: partner == null
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(Icons.favorite,
                  color: partner.connected
                      ? theme.colorScheme.primary
                      : theme.disabledColor),
          title: Text(partner == null
              ? 'Waiting for your partner to join…'
              : partner.connected
                  ? partner.name
                  : '${partner.name} (reconnecting…)'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: ready ? () => client.sendAction({'type': 'start'}) : null,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          child: Text(ready ? 'Start' : 'Start when your partner is here'),
        ),
      ],
    );
  }
}

/// The other player in a two-player room, once they have joined.
PlayerInfo? partnerOf(GameClient client) {
  final players = (client.state['players'] as List? ?? const []);
  for (final p in client.players) {
    if (p.id != client.playerId && players.contains(p.id)) return p;
  }
  return null;
}
