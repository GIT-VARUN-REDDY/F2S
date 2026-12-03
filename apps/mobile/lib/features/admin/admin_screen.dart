import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

/// Mobile Moderator & Platform Analytics dashboard (for `user.role == 'admin'`).
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.appState});
  final AppState appState;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  Map<String, dynamic>? _analytics;
  List<Map<String, dynamic>> _verifications = const [];
  List<Map<String, dynamic>> _reports = const [];
  bool _loading = true;
  String? _busyId;
  String? _error;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _loadAll();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) => _loadAnalytics());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadAnalytics() async {
    try {
      final a = await ApiClient.adminAnalytics();
      if (mounted) setState(() => _analytics = a);
    } catch (_) {}
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ApiClient.adminAnalytics(),
        ApiClient.adminVerifications(),
        ApiClient.adminReports(),
      ]);
      if (!mounted) return;
      setState(() {
        _analytics = results[0] as Map<String, dynamic>;
        _verifications = results[1] as List<Map<String, dynamic>>;
        _reports = results[2] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _reviewVerification(String userId, bool approve) async {
    setState(() => _busyId = userId);
    try {
      await ApiClient.adminReviewVerification(userId, approve);
      if (!mounted) return;
      setState(() => _verifications = _verifications.where((v) => (v['user'] as Map?)?['id'] != userId).toList());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approve ? 'Verification approved.' : 'Verification rejected.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _reviewReport(String id, bool hideTarget) async {
    setState(() => _busyId = id);
    try {
      await ApiClient.adminReviewReport(id, hideTarget);
      if (!mounted) return;
      setState(() => _reports = _reports.where((r) => r['id'] != id).toList());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(hideTarget ? 'Report reviewed & user hidden from Discover.' : 'Report marked reviewed.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  String _retention(Map<String, dynamic>? bucket) {
    final eligible = (bucket?['eligible'] as num?)?.toInt() ?? 0;
    final returned = (bucket?['returned'] as num?)?.toInt() ?? 0;
    if (eligible <= 0) return 'N/A';
    return '${((returned * 100) / eligible).toStringAsFixed(1)}% ($returned/$eligible)';
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Scaffold(
      body: LiquidBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: Row(
                  children: [
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text('Moderator', style: Theme.of(context).textTheme.headlineMedium),
                    ),
                    IconButton(onPressed: _loadAll, icon: const Icon(Icons.refresh_rounded)),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: PairzeeDotLoader(label: 'Loading moderation queues'))
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: c.ink2)),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadAll,
                            child: ListView(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                              children: [
                                if (_analytics != null) ...[
                                  Text('Platform activity', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: [
                                      _StatChip(label: 'Live', value: '${_analytics!['liveUsers'] ?? 0}', color: c.tide),
                                      _StatChip(label: 'Joined', value: '${_analytics!['totalUsers'] ?? 0}', color: c.ember),
                                      _StatChip(label: '7d new', value: '${_analytics!['newUsers'] ?? 0}', color: c.cross),
                                      _StatChip(label: 'Today', value: '${_analytics!['activeToday'] ?? 0}', color: c.ink),
                                      _StatChip(label: 'Opens', value: '${_analytics!['opens'] ?? 0}', color: c.ink2),
                                      _StatChip(label: 'D1', value: _retention(_analytics!['day1'] as Map<String, dynamic>?), color: c.tide),
                                      _StatChip(label: 'D7', value: _retention(_analytics!['day7'] as Map<String, dynamic>?), color: c.cross),
                                    ],
                                  ),
                                  const SizedBox(height: 20),
                                ],
                                Text('Verifications (${_verifications.length})', style: Theme.of(context).textTheme.titleLarge),
                                const SizedBox(height: 8),
                                if (_verifications.isEmpty)
                                  LiquidGlassCard(
                                    padding: const EdgeInsets.all(16),
                                    child: Text('No pending selfie verifications.', style: TextStyle(color: c.ink2)),
                                  )
                                else
                                  ..._verifications.map((item) {
                                    final u = (item['user'] as Map<String, dynamic>?) ?? const {};
                                    final uid = '${u['id'] ?? ''}';
                                    final selfieUrl = item['selfieUrl'] as String?;
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: LiquidGlassCard(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text('${u['name'] ?? 'User'} · ${u['city'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                            if (selfieUrl != null && selfieUrl.isNotEmpty) ...[
                                              const SizedBox(height: 10),
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(14),
                                                child: Image.network(selfieUrl, height: 180, width: double.infinity, fit: BoxFit.cover),
                                              ),
                                            ],
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton(
                                                    onPressed: _busyId == uid ? null : () => _reviewVerification(uid, false),
                                                    child: const Text('Reject'),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: PairzeeGradientButton(
                                                    height: 42,
                                                    label: 'Approve',
                                                    loading: _busyId == uid,
                                                    onPressed: () => _reviewVerification(uid, true),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                                const SizedBox(height: 18),
                                Text('Safety reports (${_reports.length})', style: Theme.of(context).textTheme.titleLarge),
                                const SizedBox(height: 8),
                                if (_reports.isEmpty)
                                  LiquidGlassCard(
                                    padding: const EdgeInsets.all(16),
                                    child: Text('No open safety reports.', style: TextStyle(color: c.ink2)),
                                  )
                                else
                                  ..._reports.map((rep) {
                                    final rid = '${rep['id'] ?? ''}';
                                    final reporter = rep['reporter'] as Map<String, dynamic>?;
                                    final target = rep['target'] as Map<String, dynamic>?;
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: LiquidGlassCard(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${target?['name'] ?? 'Unknown'} (${rep['reason'] ?? ''})',
                                              style: const TextStyle(fontWeight: FontWeight.w700),
                                            ),
                                            Text(
                                              'Reported by ${reporter?['name'] ?? 'Unknown'}',
                                              style: TextStyle(color: c.ink2, fontSize: 12),
                                            ),
                                            if ((rep['details'] as String?)?.isNotEmpty == true) ...[
                                              const SizedBox(height: 6),
                                              Text('${rep['details']}'),
                                            ],
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton(
                                                    onPressed: _busyId == rid ? null : () => _reviewReport(rid, false),
                                                    child: const Text('Mark reviewed'),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: FilledButton(
                                                    style: FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: c.isDark ? c.onAccent : Colors.white, backgroundBuilder: (_, __, child) => child!),
                                                    onPressed: _busyId == rid ? null : () => _reviewReport(rid, true),
                                                    child: const Text('Hide user'),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return LiquidGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: c.ink2)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color)),
        ],
      ),
    );
  }
}

