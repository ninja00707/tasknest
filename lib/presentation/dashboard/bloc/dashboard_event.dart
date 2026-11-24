import 'package:equatable/equatable.dart';

abstract class DashboardEvent extends Equatable {
  const DashboardEvent();

  @override
  List<Object?> get props => [];
}

class LoadDashboard extends DashboardEvent {
  final int page;
  const LoadDashboard({this.page = 1});
  @override
  List<Object?> get props => [page];
}

class FilterTickets extends DashboardEvent {
  final String? status;
  final String? priority;
  final String? search;
  final bool? teamOnly;
  final int page;

  // ── New quick filters ────────────────────────────────────────
  final int? departmentId; // sender department (created_by_dept)
  final String? createdFrom; // yyyy-MM-dd
  final String? createdTo; // yyyy-MM-dd
  final bool? overdueOnly;
  final bool clearFilters; // explicit reset of every filter
  final bool clearStatus; // targeted reset (null alone means "keep existing")
  final bool clearPriority;
  final bool clearDepartment;
  final bool clearDateRange;
  final bool clearOverdue;

  const FilterTickets({
    this.status,
    this.priority,
    this.search,
    this.teamOnly,
    this.page = 1,
    this.departmentId,
    this.createdFrom,
    this.createdTo,
    this.overdueOnly,
    this.clearFilters = false,
    this.clearStatus = false,
    this.clearPriority = false,
    this.clearDepartment = false,
    this.clearDateRange = false,
    this.clearOverdue = false,
  });

  @override
  List<Object?> get props => [
        status,
        priority,
        search,
        teamOnly,
        page,
        departmentId,
        createdFrom,
        createdTo,
        overdueOnly,
        clearFilters,
        clearStatus,
        clearPriority,
        clearDepartment,
        clearDateRange,
        clearOverdue,
      ];
}

class LoadMoreTickets extends DashboardEvent {}

/// Re-fetch the summary numbers without touching the current filters.
class RefreshTicketInsights extends DashboardEvent {
  const RefreshTicketInsights();
}

class UpdateNotificationCount extends DashboardEvent {
  final int count;
  const UpdateNotificationCount(this.count);
  @override
  List<Object?> get props => [count];
}

class LoadManagerAnalytics extends DashboardEvent {
  final int departmentId;
  const LoadManagerAnalytics(this.departmentId);
  @override
  List<Object?> get props => [departmentId];
}

class LoadCeoAnalytics extends DashboardEvent {}

class ResetDashboardEvent extends DashboardEvent {}

class LoadTicketDetail extends DashboardEvent {
  final int ticketId;
  const LoadTicketDetail(this.ticketId);
  @override
  List<Object?> get props => [ticketId];
}

class ClearTicketDetail extends DashboardEvent {}

class ToggleSidebar extends DashboardEvent {}

class MarkVersionSeen extends DashboardEvent {}

class UpdateScreenSize extends DashboardEvent {
  final bool isWide;
  final double screenWidth;
  const UpdateScreenSize(this.isWide, this.screenWidth);
  @override
  List<Object?> get props => [isWide, screenWidth];
}

class PatchTicketOnDashboard extends DashboardEvent {
  final int ticketId;
  const PatchTicketOnDashboard(this.ticketId);
  @override
  List<Object?> get props => [ticketId];
}

class TicketCreatedOnDashboard extends DashboardEvent {
  final int ticketId;
  final int? parentTicketId;
  final List<int>? parentChain;
  const TicketCreatedOnDashboard(this.ticketId,
      {this.parentTicketId, this.parentChain});
  @override
  List<Object?> get props => [ticketId, parentTicketId, parentChain];
}

class PatchChildTicketOnDashboard extends DashboardEvent {
  final int ticketId;
  final Map<String, dynamic> ticketJson;
  const PatchChildTicketOnDashboard(this.ticketId, this.ticketJson);
  @override
  List<Object?> get props => [ticketId, ticketJson];
}
