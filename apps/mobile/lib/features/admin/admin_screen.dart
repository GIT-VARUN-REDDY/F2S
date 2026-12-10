import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/media_decode.dart';
import '../../theme/pairzee_theme.dart';

/// Mobile Moderator & Platform Analytics dashboard (for `user.role == 'admin'`).
class AdminScreen extends StatefulWidget {
  const AdminScreen({
    super.key,
    required this.appState,
    this.readAnalytics = ApiClient.adminAnalytics,
    this.readVerifications = ApiClient.adminVerifications,
    this.readReports = ApiClient.adminReports,
  });

  final AppState appState;
  final Future<Map<String, dynamic>> Function() readAnalytics;
  final Future<List<Map<String, dynamic>>> Function() readVerifications;
  final Future<List<Map<String, dynamic>>> Function() readReports;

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
    _refreshTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _loadAnalytics());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadAnalytics() async {
    try {
      final a = await widget.readAnalytics();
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
        widget.readAnalytics(),
        widget.readVerifications(),
        widget.readReports(),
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
      setState(() => _verifications = _verifications
          .where((v) => (v['user'] as Map?)?['id'] != userId)
          .toList());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                approve ? 'Verification approved.' : 'Verification rejected.')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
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
        SnackBar(
            content: Text(hideTarget
                ? 'Report reviewed & user hidden from Discover.'
                : 'Report marked reviewed.')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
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
              LiquidGlassCard(
                strong: true,
                radius: 22,
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_rounded)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text('Moderator',
                          style: Theme.of(context).textTheme.headlineMedium),
                    ),
                    IconButton(
                        tooltip: 'Refresh moderator dashboard',
                        onPressed: _loading ? null : _loadAll,
                        icon: const Icon(Icons.refresh_rounded)),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: PairzeeDotLoader(
                            label: 'Loading moderation queues'))
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: _QueueNote(
                                icon: Icons.cloud_off_outlined,
                                title: 'Could not load the dashboard.',
                                caption: 'Check your connection and try again.',
                                action: OutlinedButton(
                                  onPressed: _loadAll,
                                  child: const Text('Try again'),
                                ),
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadAll,
                            child: ListView(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                              children: [
                                if (_analytics != null) ...[
                                  const _DashboardHeading(
                                    title: 'Platform activity',
                                    icon: Icons.insights_rounded,
                                  ),
                                  const SizedBox(height: 10),
                                  LayoutBuilder(builder: (context, limits) {
                                    final scale =
                                        MediaQuery.textScalerOf(context)
                                            .scale(14);
                                    final cellWidth =
                                        limits.maxWidth >= 272 && scale < 20
                                            ? (limits.maxWidth - 10) / 2
                                            : limits.maxWidth;
                                    return Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: [
                                        for (final (label, value, icon) in [
                                          (
                                            'Live users',
                                            '${_analytics!['liveUsers'] ?? 0}',
                                            Icons.sensors_rounded
                                          ),
                                          (
                                            'Total joined',
                                            '${_analytics!['totalUsers'] ?? 0}',
                                            Icons.people_outline_rounded
                                          ),
                                          (
                                            'New this week',
                                            '${_analytics!['newUsers'] ?? 0}',
                                            Icons.person_add_alt_outlined
                                          ),
                                          (
                                            'Active today',
                                            '${_analytics!['activeToday'] ?? 0}',
                                            Icons.today_outlined
                                          ),
                                          (
                                            'App opens',
                                            '${_analytics!['opens'] ?? 0}',
                                            Icons.open_in_new_rounded
                                          ),
                                          (
                                            'Day 1 retention',
                                            _retention(_analytics!['day1']
                                                as Map<String, dynamic>?),
                                            Icons.repeat_rounded
                                          ),
                                          (
                                            'Day 7 retention',
                                            _retention(_analytics!['day7']
                                                as Map<String, dynamic>?),
                                            Icons.update_rounded
                                          ),
                                        ])
                                          SizedBox(
                                              width: cellWidth,
                                              child: _StatChip(
                                                  label: label,
                                                  value: value,
                                                  icon: icon)),
                                      ],
                                    );
                                  }),
                                  const SizedBox(height: 22),
                                ],
                                _DashboardHeading(
                                  title: 'Verifications',
                                  count: _verifications.length,
                                  icon: Icons.verified_user_outlined,
                                ),
                                const SizedBox(height: 8),
                                if (_verifications.isEmpty)
                                  const _QueueNote(
                                    icon: Icons.verified_user_outlined,
                                    title: 'No pending selfie verifications.',
                                  )
                                else
                                  ..._verifications.map((item) {
                                    final u = (item['user']
                                            as Map<String, dynamic>?) ??
                                        const {};
                                    final uid = '${u['id'] ?? ''}';
                                    final selfieUrl =
                                        item['selfieUrl'] as String?;
                                    return Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 10),
                                      child: LiquidGlassCard(
                                        padding: const EdgeInsets.all(14),
                                        strong: true,
                                        radius: 22,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text('${u['name'] ?? 'User'}',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleMedium),
                                            if (u['city'] is String &&
                                                (u['city'] as String)
                                                    .trim()
                                                    .isNotEmpty)
                                              Text(u['city'] as String,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall),
                                            if (selfieUrl != null &&
                                                selfieUrl.isNotEmpty) ...[
                                              const SizedBox(height: 10),
                                              ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                child: Image.network(
                                                  selfieUrl,
                                                  height: 180,
                                                  width: double.infinity,
                                                  fit: BoxFit.contain,
                                                  cacheWidth: mediaDecodeWidth(
                                                      context, 340),
                                                  errorBuilder: (_, __, ___) =>
                                                      const Padding(
                                                    padding: EdgeInsets.all(12),
                                                    child: Text(
                                                        'Selfie could not be displayed.'),
                                                  ),
                                                ),
                                              ),
                                            ],
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton(
                                                    onPressed: _busyId == uid
                                                        ? null
                                                        : () =>
                                                            _reviewVerification(
                                                                uid, false),
                                                    child: const Text('Reject'),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: PairzeeGradientButton(
                                                    height: 48,
                                                    label: 'Approve',
                                                    loading: _busyId == uid,
                                                    onPressed: () =>
                                                        _reviewVerification(
                                                            uid, true),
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
                                _DashboardHeading(
                                  title: 'Safety reports',
                                  count: _reports.length,
                                  icon: Icons.flag_outlined,
                                ),
                                const SizedBox(height: 8),
                                if (_reports.isEmpty)
                                  const _QueueNote(
                                    icon: Icons.flag_outlined,
                                    title: 'No open safety reports.',
                                  )
                                else
                                  ..._reports.map((rep) {
                                    final rid = '${rep['id'] ?? ''}';
                                    final reporter = rep['reporter']
                                        as Map<String, dynamic>?;
                                    final target =
                                        rep['target'] as Map<String, dynamic>?;
                                    return Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 10),
                                      child: LiquidGlassCard(
                                        padding: const EdgeInsets.all(14),
                                        strong: true,
                                        radius: 22,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${target?['name'] ?? 'Unknown'} (${rep['reason'] ?? ''})',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium,
                                            ),
                                            Text(
                                              'Reported by ${reporter?['name'] ?? 'Unknown'}',
                                              style: TextStyle(
                                                  color: c.ink2, fontSize: 12),
                                            ),
                                            if ((rep['details'] as String?)
                                                    ?.isNotEmpty ==
                                                true) ...[
                                              const SizedBox(height: 6),
                                              Text('${rep['details']}'),
                                            ],
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton(
                                                    onPressed: _busyId == rid
                                                        ? null
                                                        : () => _reviewReport(
                                                            rid, false),
                                                    child: const Text(
                                                        'Mark reviewed'),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: FilledButton(
                                                    style:
                                                        FilledButton.styleFrom(
                                                            backgroundColor:
                                                                c.danger,
                                                            foregroundColor: c
                                                                    .isDark
                                                                ? c.onAccent
                                                                : Colors.white,
                                                            backgroundBuilder:
                                                                (_, __, child) =>
                                                                    child!),
                                                    onPressed: _busyId == rid
                                                        ? null
                                                        : () => _reviewReport(
                                                            rid, true),
                                                    child:
                                                        const Text('Hide user'),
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

class _DashboardHeading extends StatelessWidget {
  const _DashboardHeading(
      {required this.title, required this.icon, this.count});
  final String title;
  final int? count;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Semantics(
      header: true,
      child: Row(
        children: [
          Icon(icon, color: c.ink2, size: 20),
          const SizedBox(width: 8),
          Expanded(
              child:
                  Text(title, style: Theme.of(context).textTheme.titleLarge)),
          if (count != null) ...[
            const SizedBox(width: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFBE0F1), Color(0xFFDDC9FC)],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.edge),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Text('$count',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: const Color(0xFF492A56),
                          fontWeight: FontWeight.w700,
                        )),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QueueNote extends StatelessWidget {
  const _QueueNote(
      {required this.icon, required this.title, this.caption, this.action});
  final IconData icon;
  final String title;
  final String? caption;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return LiquidGlassCard(
      padding: const EdgeInsets.all(16),
      radius: 20,
      strong: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 21, color: c.isDark ? c.ember : c.activePillInk),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                if (caption != null) ...[
                  const SizedBox(height: 4),
                  Text(caption!, style: Theme.of(context).textTheme.bodySmall),
                ],
                if (action != null) ...[
                  const SizedBox(height: 10),
                  action!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip(
      {required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 21,
      strong: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFBE2F2), Color(0xFFD9C3FB)],
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xBFFFFFFF)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Icon(icon, color: const Color(0xFF492A56), size: 17),
            ),
          ),
          const SizedBox(height: 7),
          Text(value, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 3),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
