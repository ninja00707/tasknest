/// Models for the manager / CEO team performance dashboard.
///
/// The backend endpoint `GET /tickets/analytics/team` returns one row per
/// active person in the caller's scope (own department + direct reports for a
/// manager, company/org wide for CEO/developer) together with the 8-week
/// created-vs-closed trend.
library;

int _asInt(dynamic value) => int.tryParse('$value') ?? 0;

double _asDouble(dynamic value) => double.tryParse('$value') ?? 0.0;

DateTime? _asDate(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}

class TeamAnalytics {
  final DateTime? generatedAt;
  final TeamScope scope;
  final TeamTotals totals;
  final List<PersonPerformance> people;
  final List<TrendPoint> trend;

  const TeamAnalytics({
    required this.generatedAt,
    required this.scope,
    required this.totals,
    required this.people,
    required this.trend,
  });

  factory TeamAnalytics.fromJson(Map<String, dynamic> json) {
    final people = (json['people'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => PersonPerformance.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final trend = (json['trend'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => TrendPoint.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    return TeamAnalytics(
      generatedAt: _asDate(json['generatedAt']),
      scope: TeamScope.fromJson(
        json['scope'] is Map
            ? Map<String, dynamic>.from(json['scope'] as Map)
            : const {},
      ),
      totals: TeamTotals.fromJson(
        json['totals'] is Map
            ? Map<String, dynamic>.from(json['totals'] as Map)
            : const {},
      ),
      people: people,
      trend: trend,
    );
  }
}

class TeamScope {
  final bool orgWide;
  final int? departmentId;

  const TeamScope({required this.orgWide, this.departmentId});

  factory TeamScope.fromJson(Map<String, dynamic> json) => TeamScope(
        orgWide: json['orgWide'] == true,
        departmentId: json['departmentId'] == null
            ? null
            : _asInt(json['departmentId']),
      );
}

class TeamTotals {
  final int people;
  final int assigned;
  final int open;
  final int inProgress;
  final int closed;
  final int overdue;
  final int urgent;
  final int highPriority;
  final int created;
  final double avgResolutionHours;

  const TeamTotals({
    required this.people,
    required this.assigned,
    required this.open,
    required this.inProgress,
    required this.closed,
    required this.overdue,
    required this.urgent,
    required this.highPriority,
    required this.created,
    required this.avgResolutionHours,
  });

  factory TeamTotals.fromJson(Map<String, dynamic> json) => TeamTotals(
        people: _asInt(json['people']),
        assigned: _asInt(json['assigned']),
        open: _asInt(json['open']),
        inProgress: _asInt(json['inProgress']),
        closed: _asInt(json['closed']),
        overdue: _asInt(json['overdue']),
        urgent: _asInt(json['urgent']),
        highPriority: _asInt(json['highPriority']),
        created: _asInt(json['created']),
        avgResolutionHours: _asDouble(json['avgResolutionHours']),
      );

  /// Share of assigned work that is already closed (0..1).
  double get completionRate =>
      assigned == 0 ? 0 : (closed / assigned).clamp(0, 1).toDouble();
}

class PersonPerformance {
  final int userId;
  final String name;
  final String email;
  final String designation;
  final String role;
  final int departmentId;
  final String departmentName;
  final String departmentCode;
  final int? reportsTo;
  final int assignedTotal;
  final int open;
  final int inProgress;
  final int closed;
  final int overdue;
  final int urgent;
  final int highPriority;
  final int onTimeClosed;
  final double avgResolutionHours;
  final int createdTotal;

  const PersonPerformance({
    required this.userId,
    required this.name,
    required this.email,
    required this.designation,
    required this.role,
    required this.departmentId,
    required this.departmentName,
    required this.departmentCode,
    this.reportsTo,
    required this.assignedTotal,
    required this.open,
    required this.inProgress,
    required this.closed,
    required this.overdue,
    required this.urgent,
    required this.highPriority,
    required this.onTimeClosed,
    required this.avgResolutionHours,
    required this.createdTotal,
  });

  factory PersonPerformance.fromJson(Map<String, dynamic> json) =>
      PersonPerformance(
        userId: _asInt(json['user_id']),
        name: (json['name'] ?? 'Unknown').toString(),
        email: (json['email'] ?? '').toString(),
        designation: (json['designation'] ?? '').toString(),
        role: (json['role'] ?? '').toString(),
        departmentId: _asInt(json['department_id']),
        departmentName: (json['department_name'] ?? '').toString(),
        departmentCode: (json['department_code'] ?? '').toString(),
        reportsTo:
            json['reports_to'] == null ? null : _asInt(json['reports_to']),
        assignedTotal: _asInt(json['assigned_total']),
        open: _asInt(json['open']),
        inProgress: _asInt(json['in_progress']),
        closed: _asInt(json['closed']),
        overdue: _asInt(json['overdue']),
        urgent: _asInt(json['urgent']),
        highPriority: _asInt(json['high_priority']),
        onTimeClosed: _asInt(json['on_time_closed']),
        avgResolutionHours: _asDouble(json['avg_resolution_hours']),
        createdTotal: _asInt(json['created_total']),
      );

  /// Share of assigned work that is already closed (0..1).
  double get completionRate =>
      assignedTotal == 0 ? 0 : (closed / assignedTotal).clamp(0, 1).toDouble();

  /// Share of closed work that met its due date (0..1).
  double get onTimeRate =>
      closed == 0 ? 0 : (onTimeClosed / closed).clamp(0, 1).toDouble();

  String get initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

class TrendPoint {
  final DateTime? weekStart;
  final int created;
  final int closed;

  const TrendPoint({
    required this.weekStart,
    required this.created,
    required this.closed,
  });

  factory TrendPoint.fromJson(Map<String, dynamic> json) => TrendPoint(
        weekStart: _asDate(json['week_start']),
        created: _asInt(json['created']),
        closed: _asInt(json['closed']),
      );
}
