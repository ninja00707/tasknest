import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tasknest/core/theme/color.dart';
import 'package:tasknest/core/theme/common_text_styles.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_bloc.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_event.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_state.dart';
import 'package:tasknest/presentation/ticket/model/ticketmodel.dart';

/// Filter-aware insights embedded inside the unified ticket command panel.
///
/// Closed by default. Every number comes from the same visibility predicate as
/// the ticket list, so the summary always matches the board.
class DepartmentInsightsSection extends StatefulWidget {
  final DashboardLoaded state;

  const DepartmentInsightsSection({super.key, required this.state});

  @override
  State<DepartmentInsightsSection> createState() =>
      _DepartmentInsightsSectionState();
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

bool _dateSelected(DashboardLoaded s, int? days) {
  if (days == null) {
    return s.filterCreatedFrom == null && s.filterCreatedTo == null;
  }
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final from = today.subtract(Duration(days: days - 1));
  return s.filterCreatedFrom == _ymd(from) && s.filterCreatedTo == _ymd(today);
}

class _DepartmentInsightsSectionState extends State<DepartmentInsightsSection> {
  // Closed by default — keeps the ticket board visible immediately.
  bool _expanded = false;
  bool _showAll = false;

  static const int _topCount = 8;

  DashboardEvent _filters(
    DashboardLoaded s, {
    bool changeDepartment = false,
    int? departmentId,
    bool changeDates = false,
    String? createdFrom,
    String? createdTo,
    bool changeOverdue = false,
    bool? overdueOnly,
  }) {
    return FilterTickets(
      status: s.filterStatus,
      priority: s.filterPriority,
      search: s.filterSearch,
      teamOnly: s.filterTeam,
      departmentId: changeDepartment ? departmentId : s.filterDepartmentId,
      clearDepartment: changeDepartment && departmentId == null,
      createdFrom: changeDates ? createdFrom : s.filterCreatedFrom,
      createdTo: changeDates ? createdTo : s.filterCreatedTo,
      clearDateRange: changeDates && createdFrom == null,
      overdueOnly: changeOverdue ? overdueOnly : s.filterOverdueOnly,
      clearOverdue: changeOverdue && overdueOnly == null,
    );
  }

  void _dispatch(BuildContext context, DashboardEvent event) {
    context.read<DashboardBloc>().add(event);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final insights = s.insights;
    final allRows = insights?.byDepartment ?? const <DepartmentTicketCount>[];
    final visibleRows = _showAll ? allRows : allRows.take(_topCount).toList();
    final subtitle = insights == null
        ? 'Summary unavailable on this server version'
        : '${insights.departmentCount} sender departments · ${insights.total} tickets';
    final showPill = MediaQuery.of(context).size.width >= 620;

    return Container(
      decoration: BoxDecoration(
        color: ThemeColors.unifiedInputBg.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _expanded = !_expanded),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                ThemeColors.unifiedAccent,
                                ThemeColors.unifiedSecondary,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: ThemeColors.unifiedAccent.withValues(
                                  alpha: 0.22,
                                ),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.insights_rounded,
                            size: 17,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Department insights',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: ThemeColors.unifiedTextPrimary,
                                  letterSpacing: -0.1,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (showPill && insights != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: ThemeColors.unifiedSurface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: ThemeColors.unifiedBorder.withValues(alpha: 0.8),
                      ),
                    ),
                    child: Text(
                      '${insights.departmentCount} depts · ${insights.total}',
                      style: AppTextStyles.label.copyWith(
                        fontSize: 10.5,
                        color: ThemeColors.unifiedAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                if (showPill) const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Refresh summary',
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  color: ThemeColors.unifiedTextMuted,
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      _dispatch(context, const RefreshTicketInsights()),
                ),
                IconButton(
                  tooltip: _expanded ? 'Collapse insights' : 'Expand insights',
                  icon: AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                    ),
                  ),
                  color: ThemeColors.unifiedTextMuted,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
              ],
            ),
          ),
          if (s.insightsLoading)
            const LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: Colors.transparent,
              color: ThemeColors.unifiedAccent,
            ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 1, color: ThemeColors.unifiedBorder),
                      _SummaryTiles(insights: insights),
                      _ControlRow(state: s, filters: _filters, dispatch: _dispatch),
                      if (insights != null && allRows.isNotEmpty) ...[
                        _DepartmentBars(
                          insights: insights,
                          rows: visibleRows,
                          selectedId: s.filterDepartmentId,
                          onSelect: (id) => _dispatch(
                            context,
                            _filters(s, changeDepartment: true, departmentId: id),
                          ),
                        ),
                        if (allRows.length > _topCount)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    setState(() => _showAll = !_showAll),
                                icon: Icon(
                                  _showAll
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  _showAll
                                      ? 'Show top $_topCount only'
                                      : 'Show all ${allRows.length} departments',
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: ThemeColors.unifiedAccent,
                                  side: BorderSide(
                                    color: ThemeColors.unifiedAccent.withValues(
                                      alpha: 0.3,
                                    ),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ] else
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                          child: Text(
                            insights == null
                                ? 'Summary is unavailable on this server version.'
                                : 'No tickets match the current filters.',
                            style: AppTextStyles.bodySmallMuted,
                          ),
                        ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

// ── Summary numbers ─────────────────────────────────────────────────────────
class _SummaryTiles extends StatelessWidget {
  final TicketInsights? insights;

  const _SummaryTiles({required this.insights});

  @override
  Widget build(BuildContext context) {
    final i = insights;
    final tiles = <(String, String, Color, IconData)>[
      ('TOTAL', '${i?.total ?? 0}', ThemeColors.unifiedPrimary, Icons.confirmation_number_rounded),
      ('SENDER DEPTS', '${i?.departmentCount ?? 0}', ThemeColors.unifiedAccent, Icons.domain_rounded),
      ('OPEN', '${i?.open ?? 0}', ThemeColors.statusOpenFg, Icons.radio_button_unchecked_rounded),
      ('IN PROGRESS', '${i?.inProgress ?? 0}', ThemeColors.statusProgressFg, Icons.autorenew_rounded),
      ('CLOSED', '${i?.closed ?? 0}', ThemeColors.statusDoneFg, Icons.task_alt_rounded),
      ('OVERDUE', '${i?.overdue ?? 0}', ThemeColors.unifiedDanger, Icons.warning_amber_rounded),
      ('URGENT', '${i?.urgent ?? 0}', ThemeColors.priorityUrgentFg, Icons.priority_high_rounded),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final available = constraints.maxWidth - 24;
        final crossCount = available >= 900 ? 4 : available >= 580 ? 3 : 2;
        final tileWidth = ((available - spacing * (crossCount - 1)) / crossCount)
            .clamp(100.0, 190.0)
            .toDouble();

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: tiles
                .map(
                  (tile) => SizedBox(
                    width: tileWidth,
                    child: _SummaryTile(
                      label: tile.$1,
                      value: tile.$2,
                      color: tile.$3,
                      icon: tile.$4,
                    ),
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }
}

class _SummaryTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData icon;

  const _SummaryTile({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 62,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.16)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: color,
                    height: 1,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(icon, size: 17, color: color.withValues(alpha: 0.65)),
        ],
      ),
    );
  }
}

// ── Quick filters ───────────────────────────────────────────────────────────
typedef _FilterBuilder =
    DashboardEvent Function(
      DashboardLoaded s, {
      bool changeDepartment,
      int? departmentId,
      bool changeDates,
      String? createdFrom,
      String? createdTo,
      bool changeOverdue,
      bool? overdueOnly,
    });

typedef _Dispatch = void Function(BuildContext context, DashboardEvent event);

class _ControlRow extends StatelessWidget {
  final DashboardLoaded state;
  final _FilterBuilder filters;
  final _Dispatch dispatch;

  const _ControlRow({
    required this.state,
    required this.filters,
    required this.dispatch,
  });

  @override
  Widget build(BuildContext context) {
    final s = state;

    // Keep a department selected from the ranked bars visible in the dropdown
    // even when it is missing from the departments list.
    final deptItems = <DropdownMenuItem<int?>>[
      const DropdownMenuItem<int?>(
        value: null,
        child: Text('All sender departments'),
      ),
    ];
    for (final d in s.departments) {
      deptItems.add(
        DropdownMenuItem<int?>(
          value: d.id,
          child: Text(
            d.code.isEmpty ? d.name : '${d.code} · ${d.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
    final selectedDeptMissing =
        s.filterDepartmentId != null &&
        !s.departments.any((d) => d.id == s.filterDepartmentId);
    if (selectedDeptMissing) {
      final matches =
          s.insights?.byDepartment
              .where((d) => d.id == s.filterDepartmentId)
              .toList() ??
          const <DepartmentTicketCount>[];
      final name = matches.isNotEmpty
          ? matches.first.name
          : 'Department #${s.filterDepartmentId}';
      deptItems.add(
        DropdownMenuItem<int?>(
          value: s.filterDepartmentId,
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
    }

    final dateChips = <({int? days, String label, IconData icon})>[
      (days: null, label: 'All dates', icon: Icons.date_range_rounded),
      (days: 1, label: 'Today', icon: Icons.today_rounded),
      (days: 7, label: 'Last 7 days', icon: Icons.calendar_view_week_rounded),
      (days: 30, label: 'Last 30 days', icon: Icons.calendar_month_rounded),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _InlineLabel('QUICK FILTERS'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: ThemeColors.unifiedSurface,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: ThemeColors.unifiedBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.account_tree_rounded,
                      size: 15,
                      color: ThemeColors.unifiedAccent,
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 190,
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int?>(
                          value: s.filterDepartmentId,
                          items: deptItems,
                          isDense: true,
                          isExpanded: true,
                          iconSize: 16,
                          style: AppTextStyles.bodyMedium,
                          onChanged: (value) => dispatch(
                            context,
                            filters(
                              s,
                              changeDepartment: true,
                              departmentId: value,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              ...dateChips.map((chip) {
                final active = _dateSelected(s, chip.days);
                return _QuickChip(
                  label: chip.label,
                  icon: chip.icon,
                  active: active,
                  onTap: () {
                    if (chip.days == null) {
                      dispatch(
                        context,
                        filters(
                          s,
                          changeDates: true,
                          createdFrom: null,
                          createdTo: null,
                        ),
                      );
                      return;
                    }
                    final now = DateTime.now();
                    final today = DateTime(now.year, now.month, now.day);
                    final from = today.subtract(
                      Duration(days: chip.days! - 1),
                    );
                    dispatch(
                      context,
                      filters(
                        s,
                        changeDates: true,
                        createdFrom: _ymd(from),
                        createdTo: _ymd(today),
                      ),
                    );
                  },
                );
              }),
              _QuickChip(
                label: 'Overdue only',
                icon: Icons.warning_amber_rounded,
                active: s.filterOverdueOnly,
                color: ThemeColors.unifiedDanger,
                onTap: () => dispatch(
                  context,
                  filters(
                    s,
                    changeOverdue: true,
                    overdueOnly: s.filterOverdueOnly ? null : true,
                  ),
                ),
              ),
              if (s.hasActiveFilters || s.filterTeam)
                InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () =>
                      dispatch(context, const FilterTickets(clearFilters: true)),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    decoration: BoxDecoration(
                      color: ThemeColors.unifiedDanger.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: ThemeColors.unifiedDanger.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(
                          Icons.filter_alt_off_rounded,
                          size: 14,
                          color: ThemeColors.unifiedDanger,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Clear all',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: ThemeColors.unifiedDanger,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InlineLabel extends StatelessWidget {
  final String label;

  const _InlineLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: AppTextStyles.label.copyWith(
            fontSize: 10,
            color: ThemeColors.unifiedAccent,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Divider(height: 1, color: ThemeColors.unifiedBorder),
        ),
      ],
    );
  }
}

class _QuickChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool active;
  final Color color;
  final VoidCallback onTap;

  const _QuickChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.icon,
    this.color = ThemeColors.unifiedPrimary,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: 0.12)
              : ThemeColors.unifiedSurface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active
                ? color.withValues(alpha: 0.45)
                : ThemeColors.unifiedBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 13,
                color: active ? color : ThemeColors.unifiedTextMuted,
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? color : ThemeColors.unifiedTextMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Ranked sender departments ───────────────────────────────────────────────
class _DepartmentBars extends StatelessWidget {
  final TicketInsights insights;
  final List<DepartmentTicketCount> rows;
  final int? selectedId;
  final void Function(int?) onSelect;

  const _DepartmentBars({
    required this.insights,
    required this.rows,
    required this.selectedId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final max = insights.byDepartment.fold<int>(
      0,
      (m, r) => r.total > m ? r.total : m,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Tickets by sender department',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: ThemeColors.unifiedTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Tap a row to filter the board',
                      style: AppTextStyles.micro,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: ThemeColors.unifiedPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  '${rows.length} shown',
                  style: AppTextStyles.label.copyWith(
                    fontSize: 10,
                    color: ThemeColors.unifiedPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...rows.asMap().entries.map((entry) {
            final rank = entry.key + 1;
            final row = entry.value;
            final selected = selectedId == row.id;
            final color = selected
                ? ThemeColors.unifiedPrimary
                : ThemeColors.unifiedAccent;

            return AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(
                color: selected
                    ? ThemeColors.unifiedPrimary.withValues(alpha: 0.08)
                    : ThemeColors.unifiedSurface.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: selected
                      ? ThemeColors.unifiedPrimary.withValues(alpha: 0.32)
                      : ThemeColors.unifiedBorder.withValues(alpha: 0.45),
                ),
              ),
              child: InkWell(
                onTap: () => onSelect(selected ? null : row.id),
                borderRadius: BorderRadius.circular(6),
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          '$rank',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      flex: 3,
                      fit: FlexFit.tight,
                      child: Tooltip(
                        message:
                            '${row.name} · open ${row.open} · overdue ${row.overdue}',
                        child: Text(
                          row.code.isEmpty ? row.name : '${row.code} · ${row.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodySmallMuted.copyWith(
                            fontSize: 11.5,
                            fontWeight: selected ? FontWeight.w800 : null,
                            color: selected ? color : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      flex: 4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: max == 0 ? 0 : row.total / max,
                          minHeight: 7,
                          backgroundColor: color.withValues(alpha: 0.10),
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 32,
                      child: Text(
                        '${row.total}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.check_rounded, size: 14, color: color),
                    ],
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
