import 'dart:convert';
import 'dart:html' as html;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tasknest/core/theme/color.dart';
import 'package:tasknest/core/theme/common_section_headers.dart';
import 'package:tasknest/domain/repositories_impl/ticket_impl/ticket_impl.dart';
import 'package:tasknest/injection.dart';
import 'package:tasknest/presentation/analytics/models/kpi_scorecard_model.dart';
import 'package:tasknest/presentation/login/models/user_model.dart';

/// Power BI–style KPI scorecard for managers, CEO and directors.
///
/// Shows an organisation/department view of every person in scope, their
/// composite score, grade, component breakdown, workload balance and
/// check-and-balance warnings. Self-contained: it loads
/// `GET /tickets/analytics/kpi` and keeps its own state so it can be dropped
/// anywhere without touching [DashboardBloc].
class KpiScorecardSection extends StatefulWidget {
  final UserModel user;

  const KpiScorecardSection({super.key, required this.user});

  @override
  State<KpiScorecardSection> createState() => _KpiScorecardSectionState();
}

class _KpiScorecardSectionState extends State<KpiScorecardSection> {
  static const _periods = <int>[30, 90, 365, 0];

  late Future<KpiScorecard> _future;
  int _days = 90;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _sort = 'rank';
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

  void _load({int? days}) {
    setState(() {
      if (days != null) _days = days;
      _visiblePeople = 25;
      _future = sl<TicketRepositoryImpl>().getKpiScorecard(days: _days);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CommaonSectionHeader(
          icon: Icons.emoji_events_rounded,
          title: 'KPI Scorecard',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _HeaderAction(
                icon: Icons.refresh_rounded,
                tooltip: 'Refresh scorecard',
                onTap: () => _load(),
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
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Period',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: ThemeColors.unifiedTextMuted,
              ),
            ),
            for (final days in _periods)
              _PeriodChip(
                label: _periodLabel(days),
                selected: _days == days,
                onTap: () => _load(days: days),
              ),
          ],
        ),
        FutureBuilder<KpiScorecard>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const _KpiLoading();
            }
            if (snapshot.hasError) {
              return _KpiError(
                message: _friendlyError(snapshot.error!),
                onRetry: () => _load(),
              );
            }
            final data = snapshot.data;
            if (data == null) {
              return _KpiError(
                message: 'No KPI data was returned by the server.',
                onRetry: () => _load(),
              );
            }
            return _KpiBody(
              data: data,
              query: _query,
              sort: _sort,
              visiblePeople: _visiblePeople,
              searchController: _searchController,
              onQueryChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
              onSortChanged: (value) => setState(() => _sort = value),
              onShowMore: () =>
                  setState(() => _visiblePeople = _visiblePeople + 25),
            );
          },
        ),
      ],
    );
  }

  void _exportCsv(KpiScorecard data) {
    final rows = <List<String>>[
      [
        'Rank',
        'Name',
        'Email',
        'Role',
        'Designation',
        'Department',
        'Score',
        'Grade',
        'Confidence',
        'Assigned',
        'Open',
        'In Progress',
        'Closed',
        'Overdue',
        'Stale',
        'Reopened',
        'Disputes Against',
        'Disputes Raised',
        'Created',
        'Completion %',
        'On-time %',
        'Avg Resolution (hours)',
        'Load Ratio',
        'Delivery',
        'On-time Score',
        'Speed',
        'Quality',
        'Load Balance',
        'Flags',
      ],
      ...data.people.map(
        (p) => [
          p.rank?.toString() ?? '',
          p.name,
          p.email,
          p.role,
          p.designation,
          p.departmentName,
          p.score?.toString() ?? '',
          p.grade,
          p.confidence,
          '${p.assignedTotal}',
          '${p.open}',
          '${p.inProgress}',
          '${p.closed}',
          '${p.overdue}',
          '${p.stale}',
          '${p.reopened}',
          '${p.disputesAgainst}',
          '${p.disputesRaised}',
          '${p.createdTotal}',
          (p.completionRate * 100).toStringAsFixed(0),
          p.onTimeRate == null
              ? ''
              : (p.onTimeRate! * 100).toStringAsFixed(0),
          p.avgResolutionHours.toStringAsFixed(1),
          p.loadRatio.toStringAsFixed(2),
          p.components?.delivery.toString() ?? '',
          p.components?.onTime.toString() ?? '',
          p.components?.speed.toString() ?? '',
          p.components?.quality.toString() ?? '',
          p.components?.balance.toString() ?? '',
          p.flags.map((f) => f.label).join(' | '),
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
      ..setAttribute('download', 'kpi-scorecard-$stamp.csv')
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(url);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Formatting / small helpers
// ─────────────────────────────────────────────────────────────────────────────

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

String _periodLabel(int days) {
  switch (days) {
    case 30:
      return '30d';
    case 90:
      return '90d';
    case 365:
      return '1y';
    default:
      return 'All';
  }
}

String _titleCase(String value) {
  if (value.isEmpty) return value;
  return value
      .split(RegExp(r'[\s_]+'))
      .where((p) => p.isNotEmpty)
      .map((p) => p[0].toUpperCase() + p.substring(1).toLowerCase())
      .join(' ');
}

String _fmtHours(double hours) {
  if (hours <= 0) return '—';
  if (hours < 24) return '${hours.toStringAsFixed(hours < 10 ? 1 : 0)}h';
  final days = hours / 24;
  return '${days.toStringAsFixed(days < 10 ? 1 : 0)}d';
}

String _pct(double? value) =>
    value == null ? '—' : '${(value * 100).round()}%';

Color _gradeColor(String grade) {
  switch (grade) {
    case 'Excellent':
      return ThemeColors.unifiedSuccess;
    case 'Good':
      return ThemeColors.unifiedInfo;
    case 'Fair':
      return ThemeColors.unifiedWarning;
    case 'Needs attention':
      return const Color(0xFFEF8A3C);
    case 'At risk':
      return ThemeColors.unifiedDanger;
    default:
      return ThemeColors.unifiedTextMuted;
  }
}

Color _scoreColor(int? score) {
  if (score == null) return ThemeColors.unifiedTextMuted;
  if (score >= 85) return ThemeColors.unifiedSuccess;
  if (score >= 70) return ThemeColors.unifiedInfo;
  if (score >= 55) return ThemeColors.unifiedWarning;
  if (score >= 40) return const Color(0xFFEF8A3C);
  return ThemeColors.unifiedDanger;
}

Color _severityColor(String severity) {
  switch (severity) {
    case 'high':
      return ThemeColors.unifiedDanger;
    case 'medium':
      return ThemeColors.unifiedWarning;
    default:
      return ThemeColors.unifiedInfo;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Header widgets
// ─────────────────────────────────────────────────────────────────────────────

class _PeriodChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? ThemeColors.unifiedPrimary
              : ThemeColors.unifiedBackground,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: selected
                ? ThemeColors.unifiedPrimary
                : ThemeColors.unifiedBorder.withValues(alpha: 0.8),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: selected
                ? Colors.white
                : ThemeColors.unifiedTextPrimary,
          ),
        ),
      ),
    );
  }
}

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

// ─────────────────────────────────────────────────────────────────────────────
// Body
// ─────────────────────────────────────────────────────────────────────────────

class _KpiBody extends StatelessWidget {
  final KpiScorecard data;
  final String query;
  final String sort;
  final int visiblePeople;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSortChanged;
  final VoidCallback onShowMore;

  const _KpiBody({
    required this.data,
    required this.query,
    required this.sort,
    required this.visiblePeople,
    required this.searchController,
    required this.onQueryChanged,
    required this.onSortChanged,
    required this.onShowMore,
  });

  List<KpiPerson> _filtered() {
    final list = query.isEmpty
        ? [...data.people]
        : data.people.where((p) {
            final haystack = [
              p.name,
              p.email,
              p.designation,
              p.departmentName,
              p.role,
              p.grade,
              ...p.flags.map((f) => f.label),
            ].join(' ').toLowerCase();
            return haystack.contains(query);
          }).toList();

    int byScore(KpiPerson a, KpiPerson b) {
      final aScore = a.score ?? -1;
      final bScore = b.score ?? -1;
      return bScore.compareTo(aScore);
    }

    switch (sort) {
      case 'name':
        list.sort((a, b) => a.name.toLowerCase().compareTo(
              b.name.toLowerCase(),
            ));
        break;
      case 'assigned':
        list.sort((a, b) => b.assignedTotal.compareTo(a.assignedTotal));
        break;
      case 'overdue':
        list.sort((a, b) => b.overdue.compareTo(a.overdue));
        break;
      case 'score':
        list.sort(byScore);
        break;
      case 'rank':
      default:
        list.sort((a, b) {
          if (a.rank != null && b.rank != null) {
            return a.rank!.compareTo(b.rank!);
          }
          if (a.rank != null) return -1;
          if (b.rank != null) return 1;
          return byScore(a, b);
        });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final totals = data.totals;
    final filtered = _filtered();
    final shown = filtered.take(visiblePeople).toList();
    final scopeLabel = data.scope.orgWide
        ? 'Organisation-wide · ${totals.people} people'
        : 'Your department + direct reports · ${totals.people} people';

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final wide = width >= 980;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ScopeBanner(
              scopeLabel: scopeLabel,
              periodDays: data.periodDays,
              generatedAt: data.generatedAt,
              avgScore: totals.avgScore,
              rankedPeople: totals.rankedPeople,
            ),
            const SizedBox(height: 14),
            _OrgKpiGrid(totals: totals, width: width),
            const SizedBox(height: 18),
            _CheckBalanceCard(checkBalance: data.checkBalance, wide: wide),
            const SizedBox(height: 14),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: _LeaderboardCard(
                      highlights: data.checkBalance.topPerformers,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 4,
                    child: _DepartmentCard(
                      departments: data.departments,
                      totalPeople: totals.people,
                    ),
                  ),
                ],
              )
            else ...[
              _LeaderboardCard(
                highlights: data.checkBalance.topPerformers,
              ),
              const SizedBox(height: 14),
              _DepartmentCard(
                departments: data.departments,
                totalPeople: totals.people,
              ),
            ],
            const SizedBox(height: 14),
            _PeopleCard(
              allPeople: data.people,
              filtered: filtered,
              shown: shown,
              visiblePeople: visiblePeople,
              sort: sort,
              searchController: searchController,
              onQueryChanged: onQueryChanged,
              onSortChanged: onSortChanged,
              onShowMore: onShowMore,
              isWide: wide,
            ),
            const SizedBox(height: 14),
            _ScoringExplainer(weights: data.weights),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Scope banner
// ─────────────────────────────────────────────────────────────────────────────

class _ScopeBanner extends StatelessWidget {
  final String scopeLabel;
  final int periodDays;
  final DateTime? generatedAt;
  final int avgScore;
  final int rankedPeople;

  const _ScopeBanner({
    required this.scopeLabel,
    required this.periodDays,
    required this.generatedAt,
    required this.avgScore,
    required this.rankedPeople,
  });

  @override
  Widget build(BuildContext context) {
    final generated = generatedAt == null
        ? ''
        : ' · updated ${_two(generatedAt!.hour)}:${_two(generatedAt!.minute)}';
    final period = periodDays == 0 ? 'All-time' : 'Last $periodDays days';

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
            Icons.workspace_premium_rounded,
            size: 17,
            color: ThemeColors.unifiedPrimary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$scopeLabel · $period$generated',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: ThemeColors.unifiedTextPrimary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: ThemeColors.unifiedPrimary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'Avg score $avgScore · $rankedPeople ranked',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: ThemeColors.unifiedPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Organisational KPI grid
// ─────────────────────────────────────────────────────────────────────────────

class _OrgKpiGrid extends StatelessWidget {
  final KpiTotals totals;
  final double width;

  const _OrgKpiGrid({required this.totals, required this.width});

  @override
  Widget build(BuildContext context) {
    final items = <_KpiData>[
      _KpiData(
        'Average score',
        '${totals.avgScore}',
        Icons.speed_rounded,
        _scoreColor(totals.avgScore),
        '${totals.rankedPeople} ranked people',
      ),
      _KpiData(
        'People',
        '${totals.people}',
        Icons.groups_2_outlined,
        ThemeColors.unifiedInfo,
        '${totals.scoredPeople} scored',
      ),
      _KpiData(
        'Assigned',
        '${totals.assigned}',
        Icons.assignment_outlined,
        ThemeColors.unifiedPrimary,
        '${totals.created} created',
      ),
      _KpiData(
        'Completion',
        _pct(totals.completionRate),
        Icons.check_circle_outline_rounded,
        ThemeColors.unifiedSuccess,
        '${totals.closed} of ${totals.assigned} closed',
      ),
      _KpiData(
        'On-time',
        _pct(totals.onTimeRate),
        Icons.event_available_rounded,
        ThemeColors.unifiedSuccess,
        '${totals.dueDatedClosed} with due date',
      ),
      _KpiData(
        'Overdue',
        '${totals.overdue}',
        Icons.access_time_rounded,
        ThemeColors.unifiedDanger,
        '${totals.stale} stale >7d',
      ),
      _KpiData(
        'Disputes',
        '${totals.disputesAgainst}',
        Icons.gavel_rounded,
        ThemeColors.unifiedDanger,
        '${totals.disputesRaised} raised',
      ),
      _KpiData(
        'Avg resolution',
        _fmtHours(totals.avgResolutionHours),
        Icons.timelapse_rounded,
        ThemeColors.unifiedAccent,
        '${totals.reopened} reopened',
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
// Check & balance
// ─────────────────────────────────────────────────────────────────────────────

class _CheckBalanceCard extends StatelessWidget {
  final KpiCheckBalance checkBalance;
  final bool wide;

  const _CheckBalanceCard({required this.checkBalance, required this.wide});

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      _CheckList(
        title: 'Overloaded',
        icon: Icons.local_fire_department_rounded,
        color: ThemeColors.unifiedWarning,
        items: checkBalance.overloaded,
        empty: 'Load is balanced',
      ),
      _CheckList(
        title: 'Low load',
        icon: Icons.battery_2_bar_rounded,
        color: ThemeColors.unifiedInfo,
        items: checkBalance.underutilized,
        empty: 'Everyone has work',
      ),
      _CheckList(
        title: 'Disputed',
        icon: Icons.gavel_rounded,
        color: ThemeColors.unifiedDanger,
        items: checkBalance.disputed,
        empty: 'No disputes',
      ),
    ];

    final columns = wide ? 3 : 2;
    final hasSignals = checkBalance.overloaded.isNotEmpty ||
        checkBalance.underutilized.isNotEmpty ||
        checkBalance.disputed.isNotEmpty;

    return _ChartCard(
      icon: Icons.balance_rounded,
      title: 'Check & balance',
      subtitle:
          'Early warnings across workload balance and disputes',
      child: !hasSignals
          ? const _EmptyChart(
              message: 'No check-and-balance signals for this period.',
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final spacing = 12.0;
                final tileWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final card in cards)
                      SizedBox(width: tileWidth, child: card),
                  ],
                );
              },
            ),
    );
  }
}

class _CheckList extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<KpiHighlight> items;
  final String empty;

  const _CheckList({
    required this.title,
    required this.icon,
    required this.color,
    required this.items,
    required this.empty,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${items.length}',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          if (items.isEmpty)
            Text(
              empty,
              style: const TextStyle(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
                color: ThemeColors.unifiedTextMuted,
              ),
            )
          else
            for (final item in items.take(5)) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: ThemeColors.unifiedTextPrimary,
                            ),
                          ),
                          Text(
                            item.detail,
                            maxLines: 2,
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
              ),
            ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Leaderboard
// ─────────────────────────────────────────────────────────────────────────────

class _LeaderboardCard extends StatelessWidget {
  final List<KpiHighlight> highlights;

  const _LeaderboardCard({required this.highlights});

  @override
  Widget build(BuildContext context) {
    return _ChartCard(
      icon: Icons.military_tech_rounded,
      title: 'Top performers',
      subtitle: highlights.isEmpty
          ? 'No ranked people yet'
          : 'Highest composite scores this period',
      child: highlights.isEmpty
          ? const _EmptyChart(
              message: 'People need at least 3 assigned items to be ranked.',
            )
          : Column(
              children: [
                for (var i = 0; i < highlights.length; i++) ...[
                  _LeaderRow(
                    rank: i + 1,
                    highlight: highlights[i],
                  ),
                  if (i < highlights.length - 1)
                    Divider(
                      height: 16,
                      color: ThemeColors.unifiedBorder.withValues(alpha: 0.45),
                    ),
                ],
              ],
            ),
    );
  }
}

class _LeaderRow extends StatelessWidget {
  final int rank;
  final KpiHighlight highlight;

  const _LeaderRow({required this.rank, required this.highlight});

  @override
  Widget build(BuildContext context) {
    final colors = <Color>[
      const Color(0xFFD4A017),
      const Color(0xFF9AA4B2),
      const Color(0xFFB87333),
    ];
    final color =
        rank <= 3 ? colors[rank - 1] : ThemeColors.unifiedTextMuted;

    return Row(
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '$rank',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                highlight.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: ThemeColors.unifiedTextPrimary,
                ),
              ),
              Text(
                highlight.detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10,
                  color: ThemeColors.unifiedTextMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _ScoreGauge(score: highlight.score, grade: highlight.grade, size: 36),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Department roll-up
// ─────────────────────────────────────────────────────────────────────────────

class _DepartmentCard extends StatelessWidget {
  final List<KpiDepartment> departments;
  final int totalPeople;

  const _DepartmentCard({
    required this.departments,
    required this.totalPeople,
  });

  @override
  Widget build(BuildContext context) {
    final sorted = [...departments]
      ..sort((a, b) => (b.score ?? -1).compareTo(a.score ?? -1));
    final shown = sorted.take(10).toList();
    final maxAssigned = shown.isEmpty
        ? 1
        : shown.map((d) => d.assigned).reduce(math.max);

    return _ChartCard(
      icon: Icons.account_tree_rounded,
      title: 'Department roll-up',
      subtitle: departments.isEmpty
          ? 'No departments in scope'
          : 'Top ${shown.length} of ${departments.length} departments · $totalPeople people',
      child: departments.isEmpty
          ? const _EmptyChart(message: 'No department data available.')
          : Column(
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  _DepartmentRow(dept: shown[i], maxAssigned: maxAssigned),
                  if (i < shown.length - 1)
                    Divider(
                      height: 14,
                      color: ThemeColors.unifiedBorder.withValues(alpha: 0.4),
                    ),
                ],
              ],
            ),
    );
  }
}

class _DepartmentRow extends StatelessWidget {
  final KpiDepartment dept;
  final int maxAssigned;

  const _DepartmentRow({required this.dept, required this.maxAssigned});

  @override
  Widget build(BuildContext context) {
    final name = dept.departmentName.trim().isEmpty
        ? 'Unassigned'
        : dept.departmentName.trim();
    final barShare =
        maxAssigned == 0 ? 0.0 : (dept.assigned / maxAssigned).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: ThemeColors.unifiedTextPrimary,
                ),
              ),
            ),
            Text(
              '${dept.people}p',
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: ThemeColors.unifiedTextMuted,
              ),
            ),
            const SizedBox(width: 8),
            if (dept.overdue > 0) ...[
              _Pill(
                label: '${dept.overdue} overdue',
                color: ThemeColors.unifiedDanger,
              ),
              const SizedBox(width: 6),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: _scoreColor(dept.score).withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                dept.score?.toString() ?? '—',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: _scoreColor(dept.score),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: barShare,
            minHeight: 5,
            backgroundColor: ThemeColors.unifiedBackground,
            valueColor: AlwaysStoppedAnimation<Color>(
              _scoreColor(dept.score),
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '${dept.assigned} assigned · ${(dept.completionRate * 100).round()}% done'
          ' · ${_pct(dept.onTimeRate)} on-time'
          ' · ${dept.disputes} disputes',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 9.5,
            color: ThemeColors.unifiedTextMuted,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// People scorecards
// ─────────────────────────────────────────────────────────────────────────────

class _PeopleCard extends StatelessWidget {
  final List<KpiPerson> allPeople;
  final List<KpiPerson> filtered;
  final List<KpiPerson> shown;
  final int visiblePeople;
  final String sort;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSortChanged;
  final VoidCallback onShowMore;
  final bool isWide;

  const _PeopleCard({
    required this.allPeople,
    required this.filtered,
    required this.shown,
    required this.visiblePeople,
    required this.sort,
    required this.searchController,
    required this.onQueryChanged,
    required this.onSortChanged,
    required this.onShowMore,
    required this.isWide,
  });

  @override
  Widget build(BuildContext context) {
    final remaining = filtered.length - shown.length;

    return _ChartCard(
      icon: Icons.badge_outlined,
      title: 'Individual scorecards',
      subtitle:
          '${filtered.length} of ${allPeople.length} people · score, grade, components and flags',
      trailing: SizedBox(
        width: isWide ? 330 : 170,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: searchController,
                onChanged: onQueryChanged,
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search people, grade, flag…',
                  hintStyle: const TextStyle(fontSize: 11.5),
                  prefixIcon: const Icon(Icons.search_rounded, size: 16),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  filled: true,
                  fillColor: ThemeColors.unifiedBackground,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: BorderSide(
                      color:
                          ThemeColors.unifiedBorder.withValues(alpha: 0.8),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: BorderSide(
                      color:
                          ThemeColors.unifiedBorder.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ),
            ),
            if (isWide) ...[
              const SizedBox(width: 8),
              _SortDropdown(value: sort, onChanged: onSortChanged),
            ],
          ],
        ),
      ),
      child: allPeople.isEmpty
          ? const _EmptyChart(message: 'No active people found in scope.')
          : filtered.isEmpty
              ? const _EmptyChart(message: 'No people match your search.')
              : Column(
                  children: [
                    if (!isWide) ...[
                      Align(
                        alignment: Alignment.centerRight,
                        child: _SortDropdown(
                          value: sort,
                          onChanged: onSortChanged,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    for (var i = 0; i < shown.length; i++) ...[
                      _PersonCard(
                        person: shown[i],
                        onTap: () => _PersonDetailDialog.show(
                          context,
                          shown[i],
                        ),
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
                          icon: const Icon(
                            Icons.expand_more_rounded,
                            size: 17,
                          ),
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

class _SortDropdown extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const _SortDropdown({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedBackground,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.8),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: ThemeColors.unifiedTextPrimary,
          ),
          items: const [
            DropdownMenuItem(value: 'rank', child: Text('Rank')),
            DropdownMenuItem(value: 'score', child: Text('Score')),
            DropdownMenuItem(value: 'assigned', child: Text('Workload')),
            DropdownMenuItem(value: 'overdue', child: Text('Overdue')),
            DropdownMenuItem(value: 'name', child: Text('Name')),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  final KpiPerson person;
  final VoidCallback onTap;

  const _PersonCard({required this.person, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (person.designation.trim().isNotEmpty) person.designation.trim(),
      if (person.departmentName.trim().isNotEmpty)
        person.departmentName.trim(),
      if (person.role.trim().isNotEmpty) _titleCase(person.role),
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            ThemeColors.unifiedPrimary
                                .withValues(alpha: 0.16),
                            ThemeColors.unifiedSecondary
                                .withValues(alpha: 0.12),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: ThemeColors.unifiedBorder
                              .withValues(alpha: 0.7),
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
                    if (person.rank != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        '#${person.rank}',
                        style: const TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: ThemeColors.unifiedTextMuted,
                        ),
                      ),
                    ],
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
                          const SizedBox(width: 7),
                          _GradePill(grade: person.grade),
                          if (!person.isRanked) ...[
                            const SizedBox(width: 6),
                            _Pill(
                              label: 'small sample',
                              color: ThemeColors.unifiedTextMuted,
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
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _MetricChip(
                            'Assigned',
                            person.assignedTotal,
                            ThemeColors.unifiedPrimary,
                          ),
                          _MetricChip(
                            'Closed',
                            person.closed,
                            ThemeColors.unifiedSuccess,
                          ),
                          if (person.overdue > 0)
                            _MetricChip(
                              'Overdue',
                              person.overdue,
                              ThemeColors.unifiedDanger,
                            ),
                          if (person.disputesAgainst > 0)
                            _MetricChip(
                              'Disputes',
                              person.disputesAgainst,
                              ThemeColors.unifiedDanger,
                            ),
                          _Pill(
                            label:
                                'load ${person.loadRatio.toStringAsFixed(1)}x',
                            color: person.loadRatio > 1.4
                                ? ThemeColors.unifiedWarning
                                : person.loadRatio < 0.5
                                    ? ThemeColors.unifiedInfo
                                    : ThemeColors.unifiedTextMuted,
                          ),
                        ],
                      ),
                      if (person.flags.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: [
                            for (final flag in person.flags)
                              _Pill(
                                label: flag.label,
                                color: _severityColor(flag.severity),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _ScoreGauge(
                  score: person.score,
                  grade: person.grade,
                  size: 44,
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: ThemeColors.unifiedTextMuted,
                ),
              ],
            ),
            if (person.components != null) ...[
              const SizedBox(height: 9),
              _ComponentBars(components: person.components!),
            ],
          ],
        ),
      ),
    );
  }
}

class _ComponentBars extends StatelessWidget {
  final KpiComponents components;

  const _ComponentBars({required this.components});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final entry in components.entries) ...[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w600,
                          color: ThemeColors.unifiedTextMuted,
                        ),
                      ),
                    ),
                    Text(
                      '${entry.value}',
                      style: const TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: ThemeColors.unifiedTextMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: (entry.value / 100).clamp(0.0, 1.0),
                    minHeight: 4,
                    backgroundColor: ThemeColors.unifiedBackground,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      _scoreColor(entry.value),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (entry.key != components.entries.last.key)
            const SizedBox(width: 8),
        ],
      ],
    );
  }
}

class _ScoreGauge extends StatelessWidget {
  final int? score;
  final String grade;
  final double size;

  const _ScoreGauge({
    required this.score,
    required this.grade,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final color = _scoreColor(score);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: CircularProgressIndicator(
              value: score == null ? 0 : (score! / 100).clamp(0.0, 1.0),
              strokeWidth: size >= 40 ? 4 : 3.4,
              backgroundColor: ThemeColors.unifiedBackground,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          Text(
            score?.toString() ?? '—',
            style: TextStyle(
              fontSize: size >= 40 ? 13 : 11,
              fontWeight: FontWeight.w800,
              color: score == null ? ThemeColors.unifiedTextMuted : color,
            ),
          ),
        ],
      ),
    );
  }
}

class _GradePill extends StatelessWidget {
  final String grade;

  const _GradePill({required this.grade});

  @override
  Widget build(BuildContext context) {
    final color = _gradeColor(grade);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        grade,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  final String label;
  final int value;
  final Color color;

  const _MetricChip(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Text(
        '$label $value',
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Per-person drill-down
// ─────────────────────────────────────────────────────────────────────────────

class _PersonDetailDialog extends StatelessWidget {
  final KpiPerson person;

  const _PersonDetailDialog({required this.person});

  static Future<void> show(BuildContext context, KpiPerson person) {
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
    final subtitle = [
      if (person.designation.trim().isNotEmpty) person.designation.trim(),
      if (person.departmentName.trim().isNotEmpty)
        person.departmentName.trim(),
      if (person.role.trim().isNotEmpty) _titleCase(person.role),
    ].join(' · ');

    final metrics = <_KpiData>[
      _KpiData('Assigned', '${person.assignedTotal}',
          Icons.assignment_outlined, ThemeColors.unifiedPrimary, 'total work'),
      _KpiData('Open', '${person.open}',
          Icons.radio_button_unchecked_rounded, ThemeColors.unifiedInfo,
          'not started'),
      _KpiData('In Progress', '${person.inProgress}',
          Icons.autorenew_rounded, ThemeColors.unifiedWarning, 'being worked'),
      _KpiData('Closed', '${person.closed}',
          Icons.check_circle_outline_rounded, ThemeColors.unifiedSuccess,
          '${_pct(person.completionRate)} done'),
      _KpiData('Overdue', '${person.overdue}', Icons.access_time_rounded,
          ThemeColors.unifiedDanger, 'past due'),
      _KpiData('Stale', '${person.stale}', Icons.hourglass_bottom_rounded,
          ThemeColors.unifiedWarning, 'untouched >7d'),
      _KpiData('Disputes', '${person.disputesAgainst}', Icons.gavel_rounded,
          ThemeColors.unifiedDanger, '${person.disputesRaised} raised'),
      _KpiData('Reopened', '${person.reopened}', Icons.replay_rounded,
          ThemeColors.unifiedWarning, 'reopened work'),
      _KpiData('Created', '${person.createdTotal}', Icons.add_task_rounded,
          ThemeColors.unifiedSecondary, 'raised by them'),
      _KpiData('On-time', _pct(person.onTimeRate),
          Icons.event_available_rounded, ThemeColors.unifiedSuccess,
          '${person.dueDatedClosed} due-dated'),
      _KpiData(
          'Avg resolution',
          _fmtHours(person.avgResolutionHours),
          Icons.speed_rounded,
          ThemeColors.unifiedAccent,
          'per closed item'),
      _KpiData('Load', '${person.loadRatio.toStringAsFixed(1)}x',
          Icons.balance_rounded, ThemeColors.unifiedInfo, 'vs team average'),
    ];

    return Container(
      constraints: BoxConstraints(
        maxWidth: 640,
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
                  width: 50,
                  height: 50,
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
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              person.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                                color: ThemeColors.unifiedTextPrimary,
                              ),
                            ),
                          ),
                          if (person.rank != null) ...[
                            const SizedBox(width: 8),
                            _Pill(
                              label: 'Rank #${person.rank}',
                              color: ThemeColors.unifiedPrimary,
                            ),
                          ],
                        ],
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
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _GradePill(grade: person.grade),
                          _Pill(
                            label:
                                '${person.confidence} confidence',
                            color: person.confidence == 'high'
                                ? ThemeColors.unifiedSuccess
                                : person.confidence == 'medium'
                                    ? ThemeColors.unifiedInfo
                                    : ThemeColors.unifiedTextMuted,
                          ),
                          if (person.atRisk)
                            _Pill(
                              label: 'At risk',
                              color: ThemeColors.unifiedDanger,
                            ),
                          if (!person.isRanked)
                            _Pill(
                              label: 'Small sample',
                              color: ThemeColors.unifiedTextMuted,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _ScoreGauge(
                  score: person.score,
                  grade: person.grade,
                  size: 58,
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (person.components != null) ...[
              const Text(
                'SCORE BREAKDOWN',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: ThemeColors.unifiedTextMuted,
                ),
              ),
              const SizedBox(height: 8),
              _ComponentBars(components: person.components!),
              const SizedBox(height: 18),
            ],
            const Text(
              'WORKLOAD & QUALITY',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: ThemeColors.unifiedTextMuted,
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 520 ? 4 : 2;
                final spacing = 8.0;
                final tileWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final metric in metrics)
                      SizedBox(
                        width: tileWidth,
                        child: _MiniMetric(data: metric),
                      ),
                  ],
                );
              },
            ),
            if (person.flags.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'FLAGS',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: ThemeColors.unifiedTextMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final flag in person.flags)
                    _Pill(
                      label: flag.label,
                      color: _severityColor(flag.severity),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  final _KpiData data;

  const _MiniMetric({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedBackground,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(data.icon, size: 12, color: data.color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: ThemeColors.unifiedTextMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            data.value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: ThemeColors.unifiedTextPrimary,
            ),
          ),
          Text(
            data.hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 8.5,
              color: ThemeColors.unifiedTextMuted,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Scoring explainer
// ─────────────────────────────────────────────────────────────────────────────

class _ScoringExplainer extends StatelessWidget {
  final KpiWeights weights;

  const _ScoringExplainer({required this.weights});

  @override
  Widget build(BuildContext context) {
    return _ChartCard(
      icon: Icons.info_outline_rounded,
      title: 'How scoring works',
      subtitle:
          'Composite 0–100 score · only people with 3+ assigned items are ranked',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _Pill(
                label: 'Delivery ${weights.delivery}%',
                color: ThemeColors.unifiedPrimary,
              ),
              _Pill(
                label: 'On-time ${weights.onTime}%',
                color: ThemeColors.unifiedSuccess,
              ),
              _Pill(
                label: 'Speed ${weights.speed}%',
                color: ThemeColors.unifiedAccent,
              ),
              _Pill(
                label: 'Quality ${weights.quality}%',
                color: ThemeColors.unifiedSecondary,
              ),
              _Pill(
                label: 'Load balance ${weights.balance}%',
                color: ThemeColors.unifiedInfo,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: const [
              _GradeBand(label: 'Excellent ≥ 85', grade: 'Excellent'),
              _GradeBand(label: 'Good ≥ 70', grade: 'Good'),
              _GradeBand(label: 'Fair ≥ 55', grade: 'Fair'),
              _GradeBand(
                label: 'Needs attention ≥ 40',
                grade: 'Needs attention',
              ),
              _GradeBand(label: 'At risk < 40', grade: 'At risk'),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'On-time is measured only against items that actually had a due '
            'date. Load balance compares a person\'s assigned work with the '
            'team average, so both overload and idle capacity are flagged. '
            'Open, overdue and stale figures are current snapshots; closed, '
            'created and dispute figures follow the selected period.',
            style: TextStyle(
              fontSize: 10.5,
              height: 1.45,
              color: ThemeColors.unifiedTextMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _GradeBand extends StatelessWidget {
  final String label;
  final String grade;

  const _GradeBand({required this.label, required this.grade});

  @override
  Widget build(BuildContext context) {
    final color = _gradeColor(grade);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared chart card / empty / loading / error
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.7),
        ),
        boxShadow: [
          BoxShadow(
            color: ThemeColors.unifiedTextPrimary.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: ThemeColors.unifiedPrimary),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: ThemeColors.unifiedTextPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: ThemeColors.unifiedTextMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 10),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _EmptyChart extends StatelessWidget {
  final String message;

  const _EmptyChart({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ThemeColors.unifiedBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 11,
          color: ThemeColors.unifiedTextMuted,
        ),
      ),
    );
  }
}

class _KpiLoading extends StatelessWidget {
  const _KpiLoading();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 54),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: const [
          SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.6),
          ),
          SizedBox(height: 12),
          Text(
            'Building KPI scorecard…',
            style: TextStyle(
              fontSize: 12,
              color: ThemeColors.unifiedTextMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _KpiError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedDanger.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ThemeColors.unifiedDanger.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: ThemeColors.unifiedDanger,
              ),
              const SizedBox(width: 8),
              const Text(
                'Could not load the KPI scorecard',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ThemeColors.unifiedDanger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: const TextStyle(
              fontSize: 11,
              color: ThemeColors.unifiedTextMuted,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Retry', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
