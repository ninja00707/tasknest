import 'dart:convert';
import 'dart:html' as html;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tasknest/core/theme/color.dart';
import 'package:tasknest/core/theme/common_section_headers.dart';
import 'package:tasknest/domain/repositories_impl/ticket_impl/ticket_impl.dart';
import 'package:tasknest/injection.dart';
import 'package:tasknest/presentation/analytics/models/team_analytics_model.dart';
import 'package:tasknest/presentation/login/models/user_model.dart';

/// Power BI–style team performance dashboard for managers, CEO and developer.
///
/// The whole section is self-contained: it loads `GET /tickets/analytics/team`
/// on first build, keeps its own loading/error state, and never replaces the
/// main dashboard state. Because it reads from the repository directly it can
/// be dropped anywhere without touching [DashboardBloc].
class TeamAnalyticsSection extends StatefulWidget {
  final UserModel user;

  const TeamAnalyticsSection({super.key, required this.user});

  @override
  State<TeamAnalyticsSection> createState() => _TeamAnalyticsSectionState();
}

class _TeamAnalyticsSectionState extends State<TeamAnalyticsSection> {
  late Future<TeamAnalytics> _future;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  int _visiblePeople = 25;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _load() {
    setState(() {
      _future = sl<TicketRepositoryImpl>().getTeamAnalytics();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CommaonSectionHeader(
          icon: Icons.insights_rounded,
          title: 'Team Performance',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _HeaderAction(
                icon: Icons.refresh_rounded,
                tooltip: 'Refresh analytics',
                onTap: _load,
              ),
              const SizedBox(width: 8),
              _HeaderAction(
                icon: Icons.download_rounded,
                tooltip: 'Export as CSV',
                label: 'Export',
                onTap: () async {
                  try {
                    _exportCsv(await _future);
                  } catch (_) {
                    // Nothing to export while loading / on error.
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FutureBuilder<TeamAnalytics>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const _AnalyticsLoading();
            }
            if (snapshot.hasError) {
              return _AnalyticsError(
                message: _friendlyError(snapshot.error!),
                onRetry: _load,
              );
            }
            final data = snapshot.data;
            if (data == null) {
              return _AnalyticsError(
                message: 'No analytics were returned by the server.',
                onRetry: _load,
              );
            }
            return _AnalyticsBody(
              data: data,
              user: widget.user,
              query: _query,
              visiblePeople: _visiblePeople,
              searchController: _searchController,
              onQueryChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
              onShowMore: () =>
                  setState(() => _visiblePeople = _visiblePeople + 25),
            );
          },
        ),
      ],
    );
  }

  void _exportCsv(TeamAnalytics data) {
    final rows = <List<String>>[
      [
        'Name',
        'Email',
        'Role',
        'Designation',
        'Department',
        'Assigned',
        'Open',
        'In Progress',
        'Closed',
        'Overdue',
        'Urgent',
        'High Priority',
        'Created',
        'Completion %',
        'On-time %',
        'Avg Resolution (hours)',
      ],
      ...data.people.map(
        (p) => [
          p.name,
          p.email,
          p.role,
          p.designation,
          p.departmentName,
          '${p.assignedTotal}',
          '${p.open}',
          '${p.inProgress}',
          '${p.closed}',
          '${p.overdue}',
          '${p.urgent}',
          '${p.highPriority}',
          '${p.createdTotal}',
          (p.completionRate * 100).toStringAsFixed(0),
          (p.onTimeRate * 100).toStringAsFixed(0),
          p.avgResolutionHours.toStringAsFixed(1),
        ],
      ),
    ];

    final csv = rows.map((row) => row.map(_csvCell).join(',')).join('\r\n');
    final bytes = utf8.encode('\uFEFF$csv');
    final blob = html.Blob([bytes], 'text/csv;charset=utf-8');
    final url = html.Url.createObjectUrlFromBlob(blob);
    final now = DateTime.now();
    final stamp =
        '${now.year}${_two(now.month)}${_two(now.day)}-${_two(now.hour)}${_two(now.minute)}';
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', 'team-performance-$stamp.csv')
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(url);
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

String _csvCell(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

String _friendlyError(Object error) {
  var text = error.toString();
  for (final prefix in const [
    'Exception: ',
    'DioException [bad response]: ',
    'DioException [connection error]: ',
  ]) {
    if (text.startsWith(prefix)) text = text.substring(prefix.length);
  }
  if (text.length > 220) text = '${text.substring(0, 220)}…';
  return text;
}

// ─────────────────────────────────────────────────────────────────────────────
// Body
// ─────────────────────────────────────────────────────────────────────────────

class _AnalyticsBody extends StatelessWidget {
  final TeamAnalytics data;
  final UserModel user;
  final String query;
  final int visiblePeople;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onShowMore;

  const _AnalyticsBody({
    required this.data,
    required this.user,
    required this.query,
    required this.visiblePeople,
    required this.searchController,
    required this.onQueryChanged,
    required this.onShowMore,
  });

  @override
  Widget build(BuildContext context) {
    final totals = data.totals;
    final scopeLabel = data.scope.orgWide
        ? 'Organisation-wide · ${totals.people} people'
        : 'Your department + direct reports · ${totals.people} people';

    final filtered = query.isEmpty
        ? data.people
        : data.people.where((p) {
            final haystack = [
              p.name,
              p.email,
              p.designation,
              p.departmentName,
              p.role,
            ].join(' ').toLowerCase();
            return haystack.contains(query);
          }).toList();

    final shown = filtered.take(visiblePeople).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final wide = width >= 900;
        final veryWide = width >= 1180;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ScopeBanner(scopeLabel: scopeLabel, generatedAt: data.generatedAt),
            const SizedBox(height: 14),
            _KpiGrid(totals: totals, width: width),
            const SizedBox(height: 18),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: _WorkloadCard(
                      people: data.people,
                      totalPeople: totals.people,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 3,
                    child: _StatusCard(totals: totals),
                  ),
                ],
              )
            else ...[
              _WorkloadCard(
                people: data.people,
                totalPeople: totals.people,
              ),
              const SizedBox(height: 14),
              _StatusCard(totals: totals),
            ],
            const SizedBox(height: 14),
            _TrendCard(trend: data.trend, wide: veryWide),
            const SizedBox(height: 20),
            _PeopleCard(
              people: data.people,
              filtered: filtered,
              shown: shown,
              visiblePeople: visiblePeople,
              searchController: searchController,
              onQueryChanged: onQueryChanged,
              onShowMore: onShowMore,
              isWide: wide,
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Header / scope
// ─────────────────────────────────────────────────────────────────────────────

class _HeaderAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final String? label;
  final VoidCallback onTap;

  const _HeaderAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: label == null ? 8 : 10,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: ThemeColors.unifiedBackground,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: ThemeColors.unifiedBorder.withValues(alpha: 0.8),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: ThemeColors.unifiedTextPrimary),
              if (label != null) ...[
                const SizedBox(width: 5),
                Text(
                  label!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: ThemeColors.unifiedTextPrimary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ScopeBanner extends StatelessWidget {
  final String scopeLabel;
  final DateTime? generatedAt;

  const _ScopeBanner({required this.scopeLabel, this.generatedAt});

  @override
  Widget build(BuildContext context) {
    final generated = generatedAt == null
        ? ''
        : ' · updated ${_two(generatedAt!.hour)}:${_two(generatedAt!.minute)}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            ThemeColors.unifiedPrimary.withValues(alpha: 0.08),
            ThemeColors.unifiedSecondary.withValues(alpha: 0.06),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.8),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.auto_graph_rounded,
            size: 17,
            color: ThemeColors.unifiedPrimary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$scopeLabel$generated',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: ThemeColors.unifiedTextPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// KPI grid
// ─────────────────────────────────────────────────────────────────────────────

class _KpiGrid extends StatelessWidget {
  final TeamTotals totals;
  final double width;

  const _KpiGrid({required this.totals, required this.width});

  @override
  Widget build(BuildContext context) {
    final items = <_KpiData>[
      _KpiData(
        'People',
        '${totals.people}',
        Icons.groups_2_outlined,
        ThemeColors.unifiedInfo,
        'in scope',
      ),
      _KpiData(
        'Assigned',
        '${totals.assigned}',
        Icons.assignment_outlined,
        ThemeColors.unifiedPrimary,
        '${totals.created} created',
      ),
      _KpiData(
        'Open',
        '${totals.open}',
        Icons.radio_button_unchecked_rounded,
        ThemeColors.unifiedInfo,
        'not started',
      ),
      _KpiData(
        'In Progress',
        '${totals.inProgress}',
        Icons.autorenew_rounded,
        ThemeColors.unifiedWarning,
        'being worked',
      ),
      _KpiData(
        'Closed',
        '${totals.closed}',
        Icons.check_circle_outline_rounded,
        ThemeColors.unifiedSuccess,
        '${(totals.completionRate * 100).toStringAsFixed(0)}% completion',
      ),
      _KpiData(
        'Overdue',
        '${totals.overdue}',
        Icons.access_time_rounded,
        ThemeColors.unifiedDanger,
        'past due date',
      ),
      _KpiData(
        'Urgent',
        '${totals.urgent}',
        Icons.warning_amber_rounded,
        ThemeColors.unifiedDanger,
        '${totals.highPriority} high priority',
      ),
      _KpiData(
        'Avg Resolution',
        _hours(totals.avgResolutionHours),
        Icons.speed_rounded,
        ThemeColors.unifiedAccent,
        'across closed work',
      ),
    ];

    final columns = width >= 1180
        ? 4
        : width >= 820
            ? 4
            : width >= 520
                ? 2
                : 1;
    final spacing = columns == 1 ? 0.0 : 10.0;
    final tileWidth = (width - spacing * (columns - 1)) / columns;

    return Wrap(
      spacing: spacing,
      runSpacing: 10,
      children: [
        for (final item in items)
          SizedBox(
            width: tileWidth,
            child: _KpiTile(data: item),
          ),
      ],
    );
  }
}

class _KpiData {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String hint;

  const _KpiData(this.label, this.value, this.icon, this.color, this.hint);
}

class _KpiTile extends StatelessWidget {
  final _KpiData data;

  const _KpiTile({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedSurface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.7),
        ),
        boxShadow: [
          BoxShadow(
            color: ThemeColors.unifiedTextPrimary.withValues(alpha: 0.035),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: data.color.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(data.icon, size: 17, color: data.color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  data.label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: ThemeColors.unifiedTextMuted,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  data.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: ThemeColors.unifiedTextPrimary,
                  ),
                ),
                Text(
                  data.hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: ThemeColors.unifiedTextMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Workload card (stacked horizontal bars)
// ─────────────────────────────────────────────────────────────────────────────

class _WorkloadCard extends StatelessWidget {
  final List<PersonPerformance> people;
  final int totalPeople;

  const _WorkloadCard({required this.people, required this.totalPeople});

  @override
  Widget build(BuildContext context) {
    final ranked = people.where((p) => p.assignedTotal > 0).toList()
      ..sort((a, b) => b.assignedTotal.compareTo(a.assignedTotal));
    final top = ranked.take(12).toList();
    final maxTotal = top.isEmpty
        ? 1
        : top.map((p) => p.assignedTotal).reduce(math.max);

    return _ChartCard(
      icon: Icons.stacked_bar_chart_rounded,
      title: 'Workload by person',
      subtitle: ranked.isEmpty
          ? 'No assigned work yet'
          : 'Top ${top.length} of $totalPeople people · stacked by state',
      trailing: _Legend(
        entries: [
          _LegendEntry('Open', ThemeColors.unifiedInfo),
          _LegendEntry('Progress', ThemeColors.unifiedWarning),
          _LegendEntry('Closed', ThemeColors.unifiedSuccess),
        ],
      ),
      child: top.isEmpty
          ? const _EmptyChart(message: 'No assigned tickets or tasks in scope.')
          : Column(
              children: [
                for (final person in top) ...[
                  _WorkloadRow(person: person, maxTotal: maxTotal),
                  const SizedBox(height: 9),
                ],
              ],
            ),
    );
  }
}

class _WorkloadRow extends StatelessWidget {
  final PersonPerformance person;
  final int maxTotal;

  const _WorkloadRow({required this.person, required this.maxTotal});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 118,
          child: Text(
            person.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ThemeColors.unifiedTextPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final full = constraints.maxWidth;
              final scale = full / maxTotal;
              final openW = person.open * scale;
              final progW = person.inProgress * scale;
              final closedW = person.closed * scale;
              return Container(
                height: 12,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: ThemeColors.unifiedBackground,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    if (openW > 0)
                      Container(
                        width: openW,
                        color: ThemeColors.unifiedInfo,
                      ),
                    if (progW > 0)
                      Container(
                        width: progW,
                        color: ThemeColors.unifiedWarning,
                      ),
                    if (closedW > 0)
                      Container(
                        width: closedW,
                        color: ThemeColors.unifiedSuccess,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 38,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                '${person.assignedTotal}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: ThemeColors.unifiedTextPrimary,
                ),
              ),
              if (person.overdue > 0) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: '${person.overdue} overdue',
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: ThemeColors.unifiedDanger,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Status donut
// ─────────────────────────────────────────────────────────────────────────────

class _StatusCard extends StatelessWidget {
  final TeamTotals totals;

  const _StatusCard({required this.totals});

  @override
  Widget build(BuildContext context) {
    final segments = <_DonutSegment>[
      _DonutSegment('Open', totals.open.toDouble(), ThemeColors.unifiedInfo),
      _DonutSegment(
        'In Progress',
        totals.inProgress.toDouble(),
        ThemeColors.unifiedWarning,
      ),
      _DonutSegment(
        'Closed',
        totals.closed.toDouble(),
        ThemeColors.unifiedSuccess,
      ),
    ];
    final total = segments.fold<double>(0, (sum, s) => sum + s.value);

    return _ChartCard(
      icon: Icons.donut_large_rounded,
      title: 'State mix',
      subtitle: '${totals.assigned} work items in scope',
      child: Row(
        children: [
          SizedBox(
            width: 132,
            height: 132,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: const Size.square(132),
                  painter: _DonutPainter(segments: segments, total: total),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${totals.assigned}',
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: ThemeColors.unifiedTextPrimary,
                      ),
                    ),
                    const Text(
                      'assigned',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: ThemeColors.unifiedTextMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final segment in segments) ...[
                  _DonutLegendRow(
                    segment: segment,
                    total: total,
                    overdue: segment.label == 'Overdue',
                  ),
                  const SizedBox(height: 7),
                ],
                if (totals.overdue > 0) ...[
                  const SizedBox(height: 1),
                  _Pill(
                    label: '${totals.overdue} overdue · counted in open/progress',
                    color: ThemeColors.unifiedDanger,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DonutSegment {
  final String label;
  final double value;
  final Color color;

  const _DonutSegment(this.label, this.value, this.color);
}

class _DonutPainter extends CustomPainter {
  final List<_DonutSegment> segments;
  final double total;

  _DonutPainter({required this.segments, required this.total});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 17.0;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: (math.min(size.width, size.height) - stroke) / 2,
    );
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = ThemeColors.unifiedBackground;

    canvas.drawCircle(rect.center, rect.width / 2, base);

    if (total <= 0) return;

    var start = -math.pi / 2;
    const gap = 0.035;
    for (final segment in segments) {
      if (segment.value <= 0) continue;
      final sweep = (segment.value / total) * math.pi * 2;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = segment.color;
      final drawSweep = math.max(sweep - gap, 0.001);
      canvas.drawArc(rect, start + gap / 2, drawSweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.total != total ||
      oldDelegate.segments != segments;
}

class _DonutLegendRow extends StatelessWidget {
  final _DonutSegment segment;
  final double total;
  final bool overdue;

  const _DonutLegendRow({
    required this.segment,
    required this.total,
    required this.overdue,
  });

  @override
  Widget build(BuildContext context) {
    final share = total <= 0 ? 0 : (segment.value / total * 100);
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: segment.color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            segment.label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ThemeColors.unifiedTextPrimary,
            ),
          ),
        ),
        Text(
          '${segment.value.toInt()}',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: overdue ? ThemeColors.unifiedDanger : ThemeColors.unifiedTextPrimary,
          ),
        ),
        const SizedBox(width: 5),
        SizedBox(
          width: 34,
          child: Text(
            '${share.toStringAsFixed(0)}%',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 10,
              color: ThemeColors.unifiedTextMuted,
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 8-week trend
// ─────────────────────────────────────────────────────────────────────────────

class _TrendCard extends StatelessWidget {
  final List<TrendPoint> trend;
  final bool wide;

  const _TrendCard({required this.trend, required this.wide});

  @override
  Widget build(BuildContext context) {
    final maxValue = trend.isEmpty
        ? 1
        : trend
            .map((t) => math.max(t.created, t.closed))
            .reduce(math.max);

    return _ChartCard(
      icon: Icons.timeline_rounded,
      title: 'Created vs closed trend',
      subtitle: trend.isEmpty
          ? 'No trend data available'
          : 'Last ${trend.length} weeks · peak ${maxValue == 0 ? 0 : maxValue} items/week',
      trailing: _Legend(
        entries: [
          _LegendEntry('Created', ThemeColors.unifiedSecondary),
          _LegendEntry('Closed', ThemeColors.unifiedSuccess),
        ],
      ),
      child: trend.isEmpty
          ? const _EmptyChart(message: 'Trend needs at least one week of data.')
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                children: [
                  SizedBox(
                    height: wide ? 170 : 140,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _TrendPainter(trend: trend, maxValue: maxValue),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final point in trend)
                          Text(
                            _weekLabel(point.weekStart),
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: ThemeColors.unifiedTextMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<TrendPoint> trend;
  final int maxValue;

  _TrendPainter({required this.trend, required this.maxValue});

  @override
  void paint(Canvas canvas, Size size) {
    const top = 8.0;
    const bottom = 10.0;
    final chartHeight = size.height - top - bottom;
    final maxY = math.max(maxValue, 1);

    final gridPaint = Paint()
      ..color = ThemeColors.unifiedBorder.withValues(alpha: 0.45)
      ..strokeWidth = 1;

    for (var i = 0; i <= 3; i++) {
      final y = top + chartHeight * (i / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    double xFor(int i) {
      if (trend.length <= 1) return size.width / 2;
      return i * (size.width / (trend.length - 1));
    }

    double yFor(int value) =>
        top + chartHeight - (value / maxY) * chartHeight;

    void drawSeries(int Function(TrendPoint) value, Color color) {
      final line = Paint()
        ..color = color
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final path = Path();
      for (var i = 0; i < trend.length; i++) {
        final x = xFor(i);
        final y = yFor(value(trend[i]));
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, line);

      final fill = Paint()
        ..color = color.withValues(alpha: 0.08)
        ..style = PaintingStyle.fill;
      final area = Path.from(path)
        ..lineTo(xFor(trend.length - 1), top + chartHeight)
        ..lineTo(xFor(0), top + chartHeight)
        ..close();
      canvas.drawPath(area, fill);

      final dot = Paint()..color = color;
      for (var i = 0; i < trend.length; i++) {
        canvas.drawCircle(
          Offset(xFor(i), yFor(value(trend[i]))),
          3,
          dot,
        );
      }
    }

    drawSeries((p) => p.created, ThemeColors.unifiedSecondary);
    drawSeries((p) => p.closed, ThemeColors.unifiedSuccess);
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.trend != trend || oldDelegate.maxValue != maxValue;
}

String _weekLabel(DateTime? date) {
  if (date == null) return '';
  return '${_two(date.month)}/${_two(date.day)}';
}

// ─────────────────────────────────────────────────────────────────────────────
// People list
// ─────────────────────────────────────────────────────────────────────────────

class _PeopleCard extends StatelessWidget {
  final List<PersonPerformance> people;
  final List<PersonPerformance> filtered;
  final List<PersonPerformance> shown;
  final int visiblePeople;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onShowMore;
  final bool isWide;

  const _PeopleCard({
    required this.people,
    required this.filtered,
    required this.shown,
    required this.visiblePeople,
    required this.searchController,
    required this.onQueryChanged,
    required this.onShowMore,
    required this.isWide,
  });

  @override
  Widget build(BuildContext context) {
    final remaining = filtered.length - shown.length;

    return _ChartCard(
      icon: Icons.people_alt_outlined,
      title: 'Individual scorecards',
      subtitle:
          '${filtered.length} of ${people.length} people · ranked by assigned work',
      trailing: SizedBox(
        width: isWide ? 250 : 170,
        child: TextField(
          controller: searchController,
          onChanged: onQueryChanged,
          style: const TextStyle(fontSize: 12),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search people…',
            hintStyle: const TextStyle(fontSize: 11.5),
            prefixIcon: const Icon(Icons.search_rounded, size: 16),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            filled: true,
            fillColor: ThemeColors.unifiedBackground,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(
                color: ThemeColors.unifiedBorder.withValues(alpha: 0.8),
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(
                color: ThemeColors.unifiedBorder.withValues(alpha: 0.8),
              ),
            ),
          ),
        ),
      ),
      child: people.isEmpty
          ? const _EmptyChart(message: 'No active people found in scope.')
          : filtered.isEmpty
              ? const _EmptyChart(message: 'No people match your search.')
              : Column(
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      _PersonRow(
                        person: shown[i],
                        rank: people.indexOf(shown[i]) + 1,
                        onTap: () => _PersonDetailDialog.show(context, shown[i]),
                      ),
                      if (i < shown.length - 1)
                        Divider(
                          height: 18,
                          color: ThemeColors.unifiedBorder
                              .withValues(alpha: 0.45),
                        ),
                    ],
                    if (remaining > 0) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: onShowMore,
                          icon: const Icon(Icons.expand_more_rounded, size: 17),
                          label: Text(
                            'Show $remaining more '
                            '($visiblePeople of ${filtered.length})',
                            style: const TextStyle(fontSize: 12),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ThemeColors.unifiedPrimary,
                            side: BorderSide(
                              color: ThemeColors.unifiedPrimary
                                  .withValues(alpha: 0.35),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  final PersonPerformance person;
  final int rank;
  final VoidCallback onTap;

  const _PersonRow({
    required this.person,
    required this.rank,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final completion = (person.completionRate * 100).round();
    final subtitle = [
      if (person.designation.trim().isNotEmpty) person.designation.trim(),
      if (person.departmentName.trim().isNotEmpty) person.departmentName.trim(),
      if (person.role.trim().isNotEmpty) _titleCase(person.role),
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    ThemeColors.unifiedPrimary.withValues(alpha: 0.16),
                    ThemeColors.unifiedSecondary.withValues(alpha: 0.12),
                  ],
                ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: ThemeColors.unifiedBorder.withValues(alpha: 0.7),
                ),
              ),
              child: Text(
                person.initials,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: ThemeColors.unifiedTextPrimary,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '#$rank',
              style: const TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                color: ThemeColors.unifiedTextMuted,
              ),
            ),
          ],
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: ThemeColors.unifiedTextPrimary,
                      ),
                    ),
                  ),
                  if (person.overdue > 0) ...[
                    const SizedBox(width: 7),
                    _Pill(
                      label: '${person.overdue} overdue',
                      color: ThemeColors.unifiedDanger,
                    ),
                  ],
                  if (person.urgent > 0) ...[
                    const SizedBox(width: 6),
                    _Pill(
                      label: '${person.urgent} urgent',
                      color: ThemeColors.unifiedDanger,
                    ),
                  ],
                ],
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: ThemeColors.unifiedTextMuted,
                  ),
                ),
              ],
              const SizedBox(height: 7),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  _MetricChip('Assigned', person.assignedTotal,
                      ThemeColors.unifiedPrimary),
                  _MetricChip('Open', person.open, ThemeColors.unifiedInfo),
                  _MetricChip('Progress', person.inProgress,
                      ThemeColors.unifiedWarning),
                  _MetricChip('Closed', person.closed,
                      ThemeColors.unifiedSuccess),
                  _MetricChip(
                    'Created',
                    person.createdTotal,
                    ThemeColors.unifiedSecondary,
                  ),
                  _MetricChip(
                    'Avg',
                    person.avgResolutionHours > 0
                        ? _hours(person.avgResolutionHours)
                        : '—',
                    ThemeColors.unifiedAccent,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: person.completionRate,
                        minHeight: 6,
                        backgroundColor: ThemeColors.unifiedBackground,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          completion >= 70
                              ? ThemeColors.unifiedSuccess
                              : completion >= 40
                                  ? ThemeColors.unifiedWarning
                                  : ThemeColors.unifiedInfo,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$completion% done',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: ThemeColors.unifiedTextMuted,
                    ),
                  ),
                  if (person.closed > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${(person.onTimeRate * 100).round()}% on time',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: ThemeColors.unifiedTextMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        const Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: ThemeColors.unifiedTextMuted,
        ),
      ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Per-person drill-down
// ─────────────────────────────────────────────────────────────────────────────

class _PersonDetailDialog extends StatelessWidget {
  final PersonPerformance person;

  const _PersonDetailDialog({required this.person});

  static Future<void> show(BuildContext context, PersonPerformance person) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: _PersonDetailDialog(person: person),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final completion = (person.completionRate * 100).round();
    final onTime = (person.onTimeRate * 100).round();
    final subtitle = [
      if (person.designation.trim().isNotEmpty) person.designation.trim(),
      if (person.departmentName.trim().isNotEmpty) person.departmentName.trim(),
      if (person.role.trim().isNotEmpty) _titleCase(person.role),
    ].join(' · ');

    final kpis = <_KpiData>[
      _KpiData('Assigned', '${person.assignedTotal}', Icons.assignment_outlined,
          ThemeColors.unifiedPrimary, 'total work'),
      _KpiData('Open', '${person.open}', Icons.radio_button_unchecked_rounded,
          ThemeColors.unifiedInfo, 'not started'),
      _KpiData('In Progress', '${person.inProgress}', Icons.autorenew_rounded,
          ThemeColors.unifiedWarning, 'being worked'),
      _KpiData('Closed', '${person.closed}', Icons.check_circle_outline_rounded,
          ThemeColors.unifiedSuccess, '$completion% completion'),
      _KpiData('Overdue', '${person.overdue}', Icons.access_time_rounded,
          ThemeColors.unifiedDanger, 'past due'),
      _KpiData('Urgent', '${person.urgent}', Icons.warning_amber_rounded,
          ThemeColors.unifiedDanger, '${person.highPriority} high'),
      _KpiData('Created', '${person.createdTotal}', Icons.add_task_rounded,
          ThemeColors.unifiedSecondary, 'raised by them'),
      _KpiData(
          'Avg Resolution',
          person.avgResolutionHours > 0
              ? _hours(person.avgResolutionHours)
              : '—',
          Icons.speed_rounded,
          ThemeColors.unifiedAccent,
          'per closed item'),
      _KpiData('On-time', person.closed > 0 ? '$onTime%' : '—',
          Icons.event_available_rounded, ThemeColors.unifiedSuccess,
          'met due date'),
    ];

    return Container(
      constraints: BoxConstraints(
        maxWidth: 600,
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.8),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 26,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        ThemeColors.unifiedPrimary.withValues(alpha: 0.18),
                        ThemeColors.unifiedSecondary.withValues(alpha: 0.14),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: ThemeColors.unifiedBorder.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Text(
                    person.initials,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: ThemeColors.unifiedTextPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        person.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: ThemeColors.unifiedTextPrimary,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 11,
                            color: ThemeColors.unifiedTextMuted,
                          ),
                        ),
                      ],
                      if (person.email.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          person.email,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: ThemeColors.unifiedTextMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, size: 19),
                  color: ThemeColors.unifiedTextMuted,
                  tooltip: 'Close',
                ),
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                const columns = 3;
                const spacing = 8.0;
                final width =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final kpi in kpis)
                      SizedBox(width: width, child: _KpiTile(data: kpi)),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            const Text(
              'WORK MIX',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: ThemeColors.unifiedTextMuted,
              ),
            ),
            const SizedBox(height: 7),
            LayoutBuilder(
              builder: (context, constraints) {
                final total = math.max(person.assignedTotal, 1);
                final scale = constraints.maxWidth / total;
                return Container(
                  height: 16,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: ThemeColors.unifiedBackground,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      if (person.open > 0)
                        Container(
                          width: person.open * scale,
                          color: ThemeColors.unifiedInfo,
                        ),
                      if (person.inProgress > 0)
                        Container(
                          width: person.inProgress * scale,
                          color: ThemeColors.unifiedWarning,
                        ),
                      if (person.closed > 0)
                        Container(
                          width: person.closed * scale,
                          color: ThemeColors.unifiedSuccess,
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 12,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _Legend(
                  entries: [
                    _LegendEntry('Open ${person.open}', ThemeColors.unifiedInfo),
                    _LegendEntry(
                        'Progress ${person.inProgress}',
                        ThemeColors.unifiedWarning),
                    _LegendEntry(
                        'Closed ${person.closed}',
                        ThemeColors.unifiedSuccess),
                  ],
                ),
                if (person.overdue > 0)
                  _Pill(
                    label: '${person.overdue} overdue',
                    color: ThemeColors.unifiedDanger,
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _DialogBar(
              label: 'Completion',
              value: person.completionRate,
              valueLabel: '$completion%',
              color: ThemeColors.unifiedSuccess,
            ),
            const SizedBox(height: 10),
            _DialogBar(
              label: 'On-time delivery',
              value: person.onTimeRate,
              valueLabel: person.closed > 0 ? '$onTime%' : '—',
              color: ThemeColors.unifiedInfo,
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: ThemeColors.unifiedBackground,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: ThemeColors.unifiedBorder.withValues(alpha: 0.6),
                ),
              ),
              child: const Text(
                'Counts combine main ticket assignments, sub-department tasks '
                'and project tasks assigned to this person.',
                style: TextStyle(
                  fontSize: 10,
                  color: ThemeColors.unifiedTextMuted,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogBar extends StatelessWidget {
  final String label;
  final double value;
  final String valueLabel;
  final Color color;

  const _DialogBar({
    required this.label,
    required this.value,
    required this.valueLabel,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 118,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ThemeColors.unifiedTextPrimary,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: ThemeColors.unifiedBackground,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 42,
          child: Text(
            valueLabel,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricChip extends StatelessWidget {
  final String label;
  final Object value;
  final Color color;

  const _MetricChip(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(6),
      ),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: color.withValues(alpha: 0.95),
              ),
            ),
            TextSpan(
              text: '$value',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;

  const _Pill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared chrome
// ─────────────────────────────────────────────────────────────────────────────

class _ChartCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final Widget child;

  const _ChartCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedSurface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.7),
        ),
        boxShadow: [
          BoxShadow(
            color: ThemeColors.unifiedTextPrimary.withValues(alpha: 0.035),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: ThemeColors.unifiedPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(
                  icon,
                  size: 15,
                  color: ThemeColors.unifiedPrimary,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.1,
                        color: ThemeColors.unifiedTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 10,
                        color: ThemeColors.unifiedTextMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: 13),
          child,
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final List<_LegendEntry> entries;

  const _Legend({required this.entries});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 9,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      children: [
        for (final entry in entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: entry.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                entry.label,
                style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  color: ThemeColors.unifiedTextMuted,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _LegendEntry {
  final String label;
  final Color color;

  const _LegendEntry(this.label, this.color);
}

class _EmptyChart extends StatelessWidget {
  final String message;

  const _EmptyChart({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 18),
      alignment: Alignment.center,
      child: Text(
        message,
        style: const TextStyle(
          fontSize: 11.5,
          color: ThemeColors.unifiedTextMuted,
        ),
      ),
    );
  }
}

class _AnalyticsLoading extends StatelessWidget {
  const _AnalyticsLoading();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 34),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedSurface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.7),
        ),
      ),
      child: const Column(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: ThemeColors.unifiedPrimary,
            ),
          ),
          SizedBox(height: 10),
          Text(
            'Crunching team performance…',
            style: TextStyle(
              fontSize: 11.5,
              color: ThemeColors.unifiedTextMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _AnalyticsError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _AnalyticsError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedSurface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: ThemeColors.unifiedDanger.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: ThemeColors.unifiedDanger,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Could not load team analytics',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ThemeColors.unifiedTextPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: ThemeColors.unifiedTextMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(
              foregroundColor: ThemeColors.unifiedDanger,
              side: BorderSide(
                color: ThemeColors.unifiedDanger.withValues(alpha: 0.4),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Retry', style: TextStyle(fontSize: 11.5)),
          ),
        ],
      ),
    );
  }
}

String _hours(double value) {
  if (value <= 0) return '—';
  if (value < 24) return '${value.toStringAsFixed(1)}h';
  final days = value / 24;
  return '${days.toStringAsFixed(days >= 10 ? 0 : 1)}d';
}

String _titleCase(String value) {
  if (value.isEmpty) return value;
  return value[0].toUpperCase() + value.substring(1);
}
