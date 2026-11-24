import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_bloc.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_event.dart';
import 'package:tasknest/presentation/dashboard/bloc/dashboard_state.dart';
import 'package:tasknest/presentation/login/models/user_model.dart';
import 'package:tasknest/presentation/ticket/widgets/filter_bar_widget.dart';
import 'package:tasknest/presentation/ticket/widgets/kanban_board_widget.dart';

class TicketListView extends StatelessWidget {
  final DashboardLoaded state;
  final UserModel user;

  const TicketListView({super.key, required this.state, required this.user});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        FilterBarWidget(state: state),
        KanbanBoard(state: state, user: user),
        _LoadMoreFooter(state: state),
      ],
    );
  }
}

/// Shows how many pages are loaded and lets the user fetch the next page
/// explicitly. Automatic near-bottom loading still happens via the board and
/// the outer scroll listener; this is a visible safety net and progress cue.
class _LoadMoreFooter extends StatelessWidget {
  final DashboardLoaded state;

  const _LoadMoreFooter({required this.state});

  @override
  Widget build(BuildContext context) {
    final hasMore = state.currentPage < state.totalPages;
    if (!hasMore && !state.isLoadingMore) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Center(
        child: state.isLoadingMore
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : OutlinedButton.icon(
                onPressed: () => context.read<DashboardBloc>().add(
                  LoadMoreTickets(),
                ),
                icon: const Icon(Icons.expand_more_rounded, size: 17),
                label: Text(
                  'Load more tickets · page ${state.currentPage} of ${state.totalPages}',
                ),
              ),
      ),
    );
  }
}
