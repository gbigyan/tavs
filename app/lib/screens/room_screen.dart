import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../audio/sfx.dart';
import '../theme/brand.dart';
import '../widgets/player_avatar.dart';

import '../games/bagh_chal_view.dart';
import '../games/host_menu.dart';
import '../widgets/reactions.dart';
import '../games/hangman_view.dart';
import '../games/snakes_ladders_view.dart';
import '../games/in_sync_view.dart';
import '../games/most_likely_to_view.dart';
import '../games/odd_one_out_view.dart';
import '../games/sketch_view.dart';
import '../games/who_view.dart';
import '../net/game_client.dart';

class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key, required this.client, this.shareAddress});

  final GameClient client;

  /// Set when this device is the host: the address others should enter.
  final String? shareAddress;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    final shareAddress = widget.shareAddress;
    return ListenableBuilder(
      listenable: client,
      builder: (context, _) {
        final theme = Theme.of(context);
        final status = client.status;

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Leave the game',
              icon: const Icon(Icons.close_rounded),
              onPressed: () async {
                await client.leave();
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
            title: _RoomTitle(
              game: games[client.gameId]?.displayName ?? 'Tavs',
              code: client.code ?? '',
            ),
            actions: [
              if (client.inRoom) ReactButton(client: client),
              const MuteButton(),
              if (client.isHost && client.inRoom)
                HostGameMenu(client: client)
              else
                const SizedBox(width: 4),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (status == ConnectionStatus.reconnecting)
                  _Banner(
                    color: theme.colorScheme.tertiaryContainer,
                    text: 'Connection lost. Reconnecting…',
                  ),
                if (status == ConnectionStatus.closed)
                  _Banner(
                    color: theme.colorScheme.errorContainer,
                    text: client.error ?? 'Disconnected from the host',
                  ),
                if (shareAddress != null)
                  _Banner(
                    color: theme.colorScheme.secondaryContainer,
                    text: 'Others join with host $shareAddress '
                        'and code ${client.code}',
                  ),
                Expanded(
                  // Lets avatars tell apart players with the same initial.
                  child: PlayerRoster(
                    players: client.players,
                    child: ReactionLayer(
                      client: client,
                      // A new game gets a fresh view, not the old one's state.
                      child: KeyedSubtree(
                        key: ValueKey(client.gameId),
                        child: switch (client.gameId) {
                          'in_sync' => InSyncView(client: client),
                          'sketch' => SketchView(client: client),
                          'who_is_it' => WhoView(client: client),
                          'odd_one_out' => OddOneOutView(client: client),
                          'most_likely_to' => MostLikelyToView(client: client),
                          'bagh_chal' => BaghChalView(client: client),
                          'hangman' => HangmanView(client: client),
                          'snakes_ladders' => SnakesLaddersView(client: client),
                          _ => _CounterView(client: client),
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "Sketch It" over a small "Room ABCD" badge.
class _RoomTitle extends StatelessWidget {
  const _RoomTitle({required this.game, required this.code});

  final String game;
  final String code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(game, style: Brand.display(theme.textTheme.titleLarge, 600)),
        Text('Room $code',
            style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant, letterSpacing: 1.5)),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Text(text, textAlign: TextAlign.center),
    );
  }
}

/// The tap counter used to prove the multiplayer loop.
class _CounterView extends StatelessWidget {
  const _CounterView({required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = client.state['count'] as int? ?? 0;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in client.players)
                Chip(
                  avatar: Icon(
                    Icons.circle,
                    size: 12,
                    color: p.connected ? Colors.green : Colors.grey,
                  ),
                  label: Text(
                    p.id == client.playerId ? '${p.name} (you)' : p.name,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$count', style: theme.textTheme.displayLarge),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: client.inRoom
                      ? () => client.sendAction({'type': 'increment'})
                      : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(160, 64),
                  ),
                  child: const Text('+1'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
