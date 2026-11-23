import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../net/game_client.dart';
import '../theme/brand.dart';
import 'catalog.dart';

/// The host's menu in the room's top bar: start this game over, or switch
/// everyone to another game without leaving the room.
class HostGameMenu extends StatelessWidget {
  const HostGameMenu({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Game options',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (choice) => switch (choice) {
        'restart' => _restart(context),
        _ => _pickGame(context),
      },
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'restart',
          child: ListTile(
            leading: Icon(Icons.restart_alt_rounded),
            title: Text('Restart this game'),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'switch',
          child: ListTile(
            leading: Icon(Icons.swap_horiz_rounded),
            title: Text('Switch game'),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  Future<void> _restart(BuildContext context) async {
    final id = client.gameId;
    if (id == null) return;
    final ok = await _confirm(
      context,
      title: 'Restart ${games[id]?.displayName ?? 'the game'}?',
      body: 'Everyone goes back to the start, and this game\'s scores are '
          'lost.',
      action: 'Restart',
    );
    if (ok) client.switchGame(id);
  }

  Future<void> _pickGame(BuildContext context) async {
    final seated = client.players.length;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final theme = Theme.of(context);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.8),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text('Switch everyone to…',
                    textAlign: TextAlign.center,
                    style: Brand.display(theme.textTheme.titleLarge, 700)),
                const SizedBox(height: 4),
                Text('Everyone stays in the room.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                for (final g in availableGames)
                  Builder(builder: (context) {
                    final rules = g.rules!;
                    final current = g.id == client.gameId;
                    final fits = seated <= rules.maxPlayers;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        enabled: fits && !current,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                        tileColor: theme.colorScheme.surfaceContainerHighest,
                        leading:
                            Text(g.emoji, style: const TextStyle(fontSize: 28)),
                        title: Text(g.name),
                        subtitle: Text(current
                            ? 'Playing now'
                            : fits
                                ? g.players
                                : 'Up to ${rules.maxPlayers} players: you '
                                    'have $seated'),
                        onTap: () => Navigator.pop(context, g.id),
                      ),
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !context.mounted) return;
    final ok = await _confirm(
      context,
      title: 'Switch to ${games[picked]?.displayName ?? picked}?',
      body: 'The current game ends for everyone and its scores are lost.',
      action: 'Switch',
    );
    if (ok) client.switchGame(picked);
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String action,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }
}
