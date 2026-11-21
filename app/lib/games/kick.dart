import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../net/game_client.dart';

/// Asks the host to confirm, then removes [player] from the room.
Future<void> confirmKick(
  BuildContext context,
  GameClient client,
  PlayerInfo player,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Remove ${player.name}?'),
      content: Text('${player.name} will be taken out of this game and '
          'cannot rejoin it.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (ok == true) client.kick(player.id);
}
