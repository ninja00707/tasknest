import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tasknest/core/constant/common_status.dart';
import 'package:tasknest/core/constant/const_dep.dart';
import 'package:tasknest/core/constant/const_strings.dart';
import 'package:tasknest/core/theme/color.dart';
import 'package:tasknest/core/theme/common_text_styles.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_bloc.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_event.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_state.dart';
import 'package:tasknest/presentation/ticket/widgets/department_insights_strip.dart';

/// One unified command panel for the All Department Tickets board.
///
/// Search, status, team, priority and department insights all live inside this
/// single card. The insights accordion stays closed by default so the board is
/// visible immediately.
class FilterBarWidget extends StatefulWidget {
  final DashboardLoaded state;

  const FilterBarWidget({super.key, required this.state});

  @override
  State<FilterBarWidget> createState() => _FilterBarWidgetState();
}

class _FilterBarWidgetState extends State<FilterBarWidget> {
  late final TextEditingController _searchController;
  Timer? _searchDebounce;

  /// True while the user has typed something newer than the last query we
  /// dispatched. In that window the text field is the source of truth and
  /// server state must not overwrite it.
  bool _hasUnsentSearch = false;

  DashboardLoaded get s => widget.state;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: s.filterSearch ?? '');
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FilterBarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hasUnsentSearch) return;

    final next = s.filterSearch ?? '';
    if (_searchController.text != next) {
      // Clear filters changes search in the bloc; keep the field in sync.
      _searchController.text = next;
    }
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _hasUnsentSearch = true;

    // Debounce so typing "arsalan" sends one request for the whole word, not
    // seven concurrent requests whose responses can arrive out of order.
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final query = _searchController.text;
      _hasUnsentSearch = false;
      _dispatch(FilterTickets(search: query));
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _hasUnsentSearch = false;
    _searchController.clear();
    setState(() {});
    _dispatch(const FilterTickets(search: ''));
  }

  int get _activeFilterCount {
    var count = 0;
    if (s.filterStatus != null) count++;
    if (s.filterPriority != null) count++;
    if (s.filterTeam) count++;
    if (s.filterDepartmentId != null) count++;
    if (s.filterCreatedFrom != null || s.filterCreatedTo != null) count++;
    if (s.filterOverdueOnly) count++;
    final search = s.filterSearch;
    if (search != null && search.trim().isNotEmpty) count++;
    return count;
  }

  void _dispatch(DashboardEvent event) {
    context.read<DashboardBloc>().add(event);
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _activeFilterCount;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: ThemeColors.unifiedBorder.withValues(alpha: 0.65),
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0x140D2B1F),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Brand accent line — ties this panel visually to the header.
            const SizedBox(
              height: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      ThemeColors.unifiedPrimary,
                      ThemeColors.unifiedAccent,
                      ThemeColors.unifiedSecondary,
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PanelHeader(state: s, activeCount: activeCount),
                  const SizedBox(height: 14),
                  _SearchField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    onClear: _clearSearch,
                  ),
                  const SizedBox(height: 16),

                  _SectionLabel(
                    label: 'Status',
                    icon: Icons.dashboard_rounded,
                    trailing: 'Workflow state',
                  ),
                  const SizedBox(height: 8),
                  _StatusChips(state: s),

                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Expanded(
                        child: _SectionLabel(
                          label: 'Priority',
                          icon: Icons.flag_rounded,
                          trailing: 'Then narrow by urgency',
                        ),
                      ),
                      const SizedBox(width: 8),
                      _TeamToggle(state: s),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _PriorityDots(state: s),

                  const SizedBox(height: 12),
                  DepartmentInsightsSection(state: s),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Header ───────────────────────────────────────────────────────────────────
class _PanelHeader extends StatelessWidget {
  final DashboardLoaded state;
  final int activeCount;

  const _PanelHeader({required this.state, required this.activeCount});

  @override
  Widget build(BuildContext context) {
    final total = state.insights?.total;
    final pageNote = state.totalPages > 1
        ? ' · page ${state.currentPage}/${state.totalPages}'
        : '';

    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [ThemeColors.unifiedPrimary, ThemeColors.unifiedAccent],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: ThemeColors.unifiedPrimary.withValues(alpha: 0.22),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: const Icon(
            Icons.task_alt_rounded,
            size: 21,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                ConstStrings.tickets,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: ThemeColors.unifiedTextPrimary,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${state.tickets.length} loaded$pageNote',
                style: AppTextStyles.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (activeCount > 0) ...[
          InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => context.read<DashboardBloc>().add(
              const FilterTickets(clearFilters: true),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: ThemeColors.unifiedAccent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: ThemeColors.unifiedAccent.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.filter_alt_rounded,
                    size: 13,
                    color: ThemeColors.unifiedAccent,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '$activeCount active',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 10.5,
                      color: ThemeColors.unifiedAccent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        _CountPill(total: total, loaded: state.tickets.length),
      ],
    );
  }
}

class _CountPill extends StatelessWidget {
  final int? total;
  final int loaded;

  const _CountPill({required this.total, required this.loaded});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: ThemeColors.unifiedPrimary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: ThemeColors.unifiedPrimary.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.confirmation_number_rounded,
            size: 14,
            color: ThemeColors.unifiedPrimary,
          ),
          const SizedBox(width: 5),
          Text(
            '${total ?? loaded} total',
            style: AppTextStyles.label.copyWith(
              fontSize: 11,
              color: ThemeColors.unifiedPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Search ───────────────────────────────────────────────────────────────────
class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final hasText = controller.text.isNotEmpty;

    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search by ticket, person or department...',
        hintStyle: TextStyle(
          color: ThemeColors.unifiedTextMuted.withValues(alpha: 0.65),
          fontSize: 12.5,
        ),
        prefixIcon: const Padding(
          padding: EdgeInsets.only(left: 4, right: 8),
          child: Icon(
            Icons.search_rounded,
            size: 18,
            color: ThemeColors.unifiedTextMuted,
          ),
        ),
        suffixIcon: hasText
            ? IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 16),
                color: ThemeColors.unifiedTextMuted,
                onPressed: onClear,
              )
            : const SizedBox(width: 8),
        filled: true,
        fillColor: ThemeColors.unifiedInputBg,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: ThemeColors.unifiedBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: ThemeColors.unifiedBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: ThemeColors.unifiedPrimary,
            width: 1.5,
          ),
        ),
      ),
    );
  }
}

// ── Section label ────────────────────────────────────────────────────────────
class _SectionLabel extends StatelessWidget {
  final String label;
  final IconData icon;
  final String? trailing;

  const _SectionLabel({
    required this.label,
    required this.icon,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: ThemeColors.unifiedAccent),
        const SizedBox(width: 6),
        Text(
          label.toUpperCase(),
          style: AppTextStyles.label.copyWith(
            fontSize: 10.5,
            color: ThemeColors.unifiedAccent,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Text(trailing!, style: AppTextStyles.micro, maxLines: 1),
        ],
        const SizedBox(width: 10),
        const Expanded(
          child: Divider(height: 1, color: ThemeColors.unifiedBorder),
        ),
      ],
    );
  }
}

// ── Status chips ─────────────────────────────────────────────────────────────
class _StatusChips extends StatelessWidget {
  final DashboardLoaded state;

  const _StatusChips({required this.state});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(right: 4),
        itemCount: statuses.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final item = statuses[i];
          final active =
              (item.name == 'All' && state.filterStatus == null) ||
              item.name == state.filterStatus;

          return FilterChip(
            label: item.name == 'All'
                ? 'All'
                : CommonStatus.statusLabel(item.name),
            active: active,
            color: CommonStatus.ticketStatusColor(item.name),
            onTap: () => context.read<DashboardBloc>().add(
              FilterTickets(
                status: item.name == 'All' ? null : item.name,
                clearStatus: item.name == 'All',
                priority: state.filterPriority,
                teamOnly: state.filterTeam,
              ),
            ),
          );
        },
      ),
    );
  }
}

// ── Priority + My Team ───────────────────────────────────────────────────────
class _PriorityDots extends StatelessWidget {
  final DashboardLoaded state;

  const _PriorityDots({required this.state});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(right: 4),
        itemCount: priorities.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: PriorityDot(
                label: 'All',
                active: state.filterPriority == null,
                color: ThemeColors.unifiedTextMuted,
                onTap: () => context.read<DashboardBloc>().add(
                  FilterTickets(
                    status: state.filterStatus,
                    priority: null,
                    clearPriority: true,
                    teamOnly: state.filterTeam,
                  ),
                ),
              ),
            );
          }

          final priority = priorities[i - 1];
          final active = priority.name == state.filterPriority;
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: PriorityDot(
              label: priority.name[0].toUpperCase() + priority.name.substring(1),
              active: active,
              color: CommonStatus.ticketPriorityColor(priority.name),
              onTap: () => context.read<DashboardBloc>().add(
                FilterTickets(
                  status: state.filterStatus,
                  priority: priority.name,
                  teamOnly: state.filterTeam,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TeamToggle extends StatelessWidget {
  final DashboardLoaded state;

  const _TeamToggle({required this.state});

  @override
  Widget build(BuildContext context) {
    final active = state.filterTeam;

    return GestureDetector(
      onTap: () => context.read<DashboardBloc>().add(
        FilterTickets(
          status: state.filterStatus,
          priority: state.filterPriority,
          teamOnly: !active,
        ),
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          gradient: active
              ? const LinearGradient(
                  colors: [Color(0xFF0EA5E9), Color(0xFF06B6D4)],
                )
              : null,
          color: active ? null : ThemeColors.unifiedBackground,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? const Color(0x000EA5E9)
                : ThemeColors.unifiedBorder,
            width: 1.4,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: const Color(0xFF0EA5E9).withValues(alpha: 0.28),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.groups_rounded,
              size: 14,
              color: active ? Colors.white : ThemeColors.unifiedTextMuted,
            ),
            const SizedBox(width: 5),
            Text(
              ConstStrings.myTeam,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: active ? Colors.white : ThemeColors.unifiedTextMuted,
              ),
            ),
            if (active) ...[
              const SizedBox(width: 4),
              const Icon(
                Icons.check_circle_rounded,
                size: 12,
                color: Colors.white,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Pagination Button (kept for other ticket views) ─────────────────────────
class PageBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool disabled;
  final VoidCallback onTap;

  const PageBtn({
    super.key,
    required this.icon,
    required this.label,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = disabled
        ? ThemeColors.unifiedTextMuted.withValues(alpha: 0.3)
        : ThemeColors.unifiedPrimary;
    return GestureDetector(
      onTap: disabled ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: disabled
              ? ThemeColors.unifiedBackground
              : ThemeColors.unifiedSurface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: disabled
                ? ThemeColors.unifiedBorder.withValues(alpha: 0.5)
                : ThemeColors.unifiedPrimary.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Status filter chip ───────────────────────────────────────────────────────
class FilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final Color color;
  final VoidCallback onTap;

  const FilterChip({
    super.key,
    required this.label,
    required this.active,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          gradient: active
              ? LinearGradient(
                  colors: [color, color.withValues(alpha: 0.78)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          color: active ? null : ThemeColors.unifiedBackground,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? color.withValues(alpha: 0)
                : ThemeColors.unifiedBorder.withValues(alpha: 0.85),
            width: 1.3,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.22),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (active)
              const Icon(Icons.check_rounded, size: 12, color: Colors.white)
            else
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: 5),
            Text(
              label.toUpperCase(),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w700,
                color: active ? Colors.white : ThemeColors.unifiedTextMuted,
                letterSpacing: 0.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Priority dot ─────────────────────────────────────────────────────────────
class PriorityDot extends StatelessWidget {
  final String label;
  final bool active;
  final Color color;
  final VoidCallback onTap;

  const PriorityDot({
    super.key,
    required this.label,
    required this.active,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: 0.12)
              : ThemeColors.unifiedBackground,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? color : ThemeColors.unifiedBorder,
            width: 1.4,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.18),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: active ? color : ThemeColors.unifiedTextMuted,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                color: active ? color : ThemeColors.unifiedTextMuted,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}
