import 'package:flutter/material.dart';

import '../games/in_sync_view.dart';
import '../games/sketch_view.dart';
import '../games/who_view.dart';
import '../net/game_client.dart';

class RoomScreen extends StatelessWidget {
  const RoomScreen({super.key, required this.client, this.shareAddress});

  final GameClient client;

  /// Set when this device is the host: the address others should enter.
  final String? shareAddress;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: client,
      builder: (context, _) {
        final theme = Theme.of(context);
        final status = client.status;

        return Scaffold(
          appBar: AppBar(
            title: Text('Room ${client.code ?? ''}'),
            actions: [
              TextButton(
                onPressed: () async {
                  await client.leave();
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Leave'),
              ),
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
                  child: switch (client.gameId) {
                    'in_sync' => InSyncView(client: client),
                    'sketch' => SketchView(client: client),
                    'who_is_it' => WhoView(client: client),
                    _ => _CounterView(client: client),
                  },
                ),
              ],
            ),
          ),
        );
      },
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
