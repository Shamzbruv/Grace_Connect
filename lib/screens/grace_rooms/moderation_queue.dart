import 'package:flutter/material.dart';
import '../../services/grace_rooms_service.dart';

class ModerationQueue extends StatefulWidget {
  const ModerationQueue({super.key, required this.service});
  final GraceRoomsService service;
  @override
  State<ModerationQueue> createState() => _ModerationQueueState();
}

class _ModerationQueueState extends State<ModerationQueue> {
  late Future<List<Map>> items = widget.service.queue();
  bool busy = false;
  void refresh() => setState(() => items = widget.service.queue());
  Future<void> decide(Map row, String action) async {
    if (busy) return;
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text(switch (action) {
                  'approve' => 'Allow this post?',
                  'remove' => 'Remove this post?',
                  _ => 'Suspend the author across all Grace Rooms?'
                }),
                content: const Text(
                    'This decision will be logged. Check for personal details, abuse, safety risks and solicitation.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Confirm'))
                ]));
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.service.decide(row['id'] as String, action);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not apply decision. Refresh and try again.')));
      }
    } finally {
      if (mounted) {
        busy = false;
        refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Room review'), actions: [
        IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: busy ? null : refresh)
      ]),
      body: SafeArea(
          child: FutureBuilder<List<Map>>(
              future: items,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(child: Text('Review unavailable.'));
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = snapshot.requireData;
                if (rows.isEmpty) {
                  return const Center(
                      child: Text('No posts waiting for review.'));
                }
                return ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      return Card(
                          margin: const EdgeInsets.all(12),
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                        widget.service
                                                .fallbackRoom(row['room'])
                                                ?.title ??
                                            'Grace Room',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium),
                                    Text((row['reasons'] as List?)
                                            ?.join(' · ') ??
                                        'Awaiting approval'),
                                    const Divider(),
                                    Text(row['body'] as String),
                                    const SizedBox(height: 12),
                                    Wrap(children: [
                                      for (final a in [
                                        'approve',
                                        'remove',
                                        'suspend'
                                      ])
                                        TextButton(
                                            onPressed: busy
                                                ? null
                                                : () => decide(row, a),
                                            child: Text(switch (a) {
                                              'approve' => 'Approve',
                                              'remove' => 'Remove',
                                              _ => 'Suspend author'
                                            }))
                                    ])
                                  ])));
                    });
              })));
}
