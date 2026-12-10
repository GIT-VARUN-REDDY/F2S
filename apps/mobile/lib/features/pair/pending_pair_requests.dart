import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

Future<void> showPendingPairRequests(BuildContext context, AppState appState) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => PendingPairRequests(appState: appState),
    );

/// A live request is its own record; it can outlast the inbox alert.
class PendingPairRequests extends StatefulWidget {
  const PendingPairRequests({
    super.key,
    required this.appState,
    this.loadRequests = ApiClient.pairRequests,
    this.acceptRequest = ApiClient.acceptPairRequest,
    this.declineRequest = ApiClient.declinePairRequest,
  });

  final AppState appState;
  final Future<List<Map<String, dynamic>>> Function() loadRequests;
  final Future<Object?> Function(String, String) acceptRequest;
  final Future<void> Function(String) declineRequest;

  @override
  State<PendingPairRequests> createState() => _PendingPairRequestsState();
}

class _PendingPairRequestsState extends State<PendingPairRequests> {
  late final String? _account = widget.appState.user?.id;
  late Future<List<Map<String, dynamic>>> _pending = widget.loadRequests();
  String? _responding;
  String? _error;

  bool get _sameAccount =>
      _account != null && widget.appState.user?.id == _account;

  Future<void> _respond(String id, bool accept) async {
    if (_responding != null || !_sameAccount) return;
    setState(() {
      _responding = id;
      _error = null;
    });
    try {
      if (accept) {
        await widget.acceptRequest(id, _account!);
        if (!_sameAccount || !mounted) return;
        await widget.appState.refreshSession();
        if (!_sameAccount || !mounted) return;
        if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
      } else {
        await widget.declineRequest(id);
        if (!_sameAccount || !mounted) return;
        setState(() => _pending = widget.loadRequests());
      }
    } catch (_) {
      if (_sameAccount && mounted) {
        setState(() => _error = 'Couldn’t respond to this request. Try again.');
      }
    } finally {
      if (mounted) setState(() => _responding = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (context, _) {
        if (!_sameAccount) return const SizedBox.shrink();
        return SafeArea(
          top: false,
          child: LiquidGlassCard(
            solid: true,
            margin: const EdgeInsets.all(8),
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * .64,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text('Pending pair requests',
                            style: Theme.of(context).textTheme.titleLarge)),
                    IconButton(
                      tooltip: 'Close requests',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ]),
                  if (_error case final message?) Text(message),
                  Expanded(
                      child: FutureBuilder(
                    future: _pending,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: PairzeeDotLoader());
                      }
                      if (snapshot.hasError) {
                        return Center(
                            child: TextButton(
                          onPressed: () =>
                              setState(() => _pending = widget.loadRequests()),
                          child: const Text('Retry loading requests'),
                        ));
                      }
                      final requests = (snapshot.data ?? [])
                          .where((r) =>
                              r['direction'] == 'incoming' && r['id'] is String)
                          .toList();
                      if (requests.isEmpty) {
                        return const Center(
                            child: Text('No pending requests.'));
                      }
                      return ListView.separated(
                        itemCount: requests.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final row = requests[index];
                          final id = row['id'] as String;
                          final other = row['user'];
                          final name = other is Map && other['name'] is String
                              ? other['name'] as String
                              : 'Pairzee member';
                          final note = row['message'];
                          return LiquidGlassCard(
                            radius: 18,
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                if (note is String && note.isNotEmpty)
                                  Text(note),
                                const SizedBox(height: 6),
                                Wrap(spacing: 8, children: [
                                  TextButton(
                                    onPressed: _responding != null
                                        ? null
                                        : () => _respond(id, false),
                                    child: const Text('Decline'),
                                  ),
                                  OutlinedButton(
                                    onPressed: _responding != null
                                        ? null
                                        : () => _respond(id, true),
                                    child: const Text('Accept'),
                                  ),
                                ]),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  )),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
