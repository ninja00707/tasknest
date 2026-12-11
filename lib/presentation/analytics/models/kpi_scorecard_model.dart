/// Models for the KPI (key performance indicator) scorecard.
///
/// The backend endpoint `GET /tickets/analytics/kpi` returns one row per active
/// person in the caller's scope together with department roll-ups, benchmarks
/// and a "check & balance" summary (top performers, needs attention, overloaded,
/// underutilised and disputed people).
///
/// Scores are 0–100 and are only ranked when a person has at least the minimum
/// sample size (`assignedTotal >= 3`). People with smaller samples are still
/// scored so managers can see them, but they never appear on the leaderboard.
library;

int _asInt(dynamic value) => int.tryParse('$value') ?? 0;

double _asDouble(dynamic value) => double.tryParse('$value') ?? 0.0;

int? _asNullableInt(dynamic value) =>
    value == null ? null : int.tryParse('$value');

double? _asNullableDouble(dynamic value) =>
    value == null ? null : double.tryParse('$value');

DateTime? _asDate(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}

Map<String, dynamic> _asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

List<T> _asList<T>(dynamic value, T Function(Map<String, dynamic>) parse) {
  return (value as List? ?? const [])
      .whereType<Map>()
      .map((e) => parse(Map<String, dynamic>.from(e)))
      .toList();
}

class KpiScorecard {
  final DateTime? generatedAt;
  final int periodDays;
  final KpiScope scope;
  final KpiWeights weights;
  final KpiBenchmarks benchmarks;
  final KpiTotals totals;
  final List<KpiPerson> people;
  final List<KpiDepartment> departments;
  final KpiCheckBalance checkBalance;

  const KpiScorecard({
    required this.generatedAt,
    required this.periodDays,
    required this.scope,
    required this.weights,
    required this.benchmarks,
    required this.totals,
    required this.people,
    required this.departments,
    required this.checkBalance,
  });

  factory KpiScorecard.fromJson(Map<String, dynamic> json) => KpiScorecard(
        generatedAt: _asDate(json['generatedAt']),
        periodDays: _asInt(json['periodDays']),
        scope: KpiScope.fromJson(_asMap(json['scope'])),
        weights: KpiWeights.fromJson(_asMap(json['weights'])),
        benchmarks: KpiBenchmarks.fromJson(_asMap(json['benchmarks'])),
        totals: KpiTotals.fromJson(_asMap(json['totals'])),
        people: _asList(json['people'], KpiPerson.fromJson),
        departments: _asList(json['departments'], KpiDepartment.fromJson),
        checkBalance:
            KpiCheckBalance.fromJson(_asMap(json['checkBalance'])),
      );

  factory KpiScorecard.empty() => KpiScorecard(
        generatedAt: null,
        periodDays: 90,
        scope: KpiScope(orgWide: false),
        weights: KpiWeights(
          delivery: 35,
          onTime: 25,
          speed: 15,
          quality: 15,
          balance: 10,
        ),
        benchmarks: KpiBenchmarks(
          avgAssigned: 0,
          avgResolutionHours: 0,
          completionRate: 0,
          onTimeRate: null,
          reopenRate: 0,
          disputeRate: 0,
        ),
        totals: KpiTotals(
          people: 0,
          scoredPeople: 0,
          rankedPeople: 0,
          assigned: 0,
          open: 0,
          inProgress: 0,
          closed: 0,
          dueDatedClosed: 0,
          overdue: 0,
          stale: 0,
          reopened: 0,
          disputesAgainst: 0,
          disputesRaised: 0,
          created: 0,
          completionRate: 0,
          onTimeRate: null,
          reopenRate: 0,
          disputeRate: 0,
          avgResolutionHours: 0,
          avgScore: 0,
        ),
        people: [],
        departments: [],
        checkBalance: KpiCheckBalance.empty(),
      );
}

class KpiScope {
  final bool orgWide;
  final int? departmentId;

  const KpiScope({required this.orgWide, this.departmentId});

  factory KpiScope.fromJson(Map<String, dynamic> json) => KpiScope(
        orgWide: json['orgWide'] == true,
        departmentId: _asNullableInt(json['departmentId']),
      );
}

class KpiWeights {
  final int delivery;
  final int onTime;
  final int speed;
  final int quality;
  final int balance;

  const KpiWeights({
    required this.delivery,
    required this.onTime,
    required this.speed,
    required this.quality,
    required this.balance,
  });

  factory KpiWeights.fromJson(Map<String, dynamic> json) => KpiWeights(
        delivery: (_asDouble(json['delivery']) * 100).round(),
        onTime: (_asDouble(json['onTime']) * 100).round(),
        speed: (_asDouble(json['speed']) * 100).round(),
        quality: (_asDouble(json['quality']) * 100).round(),
        balance: (_asDouble(json['balance']) * 100).round(),
      );
}

class KpiBenchmarks {
  final double avgAssigned;
  final double avgResolutionHours;
  final double completionRate;
  final double? onTimeRate;
  final double reopenRate;
  final double disputeRate;

  const KpiBenchmarks({
    required this.avgAssigned,
    required this.avgResolutionHours,
    required this.completionRate,
    required this.onTimeRate,
    required this.reopenRate,
    required this.disputeRate,
  });

  factory KpiBenchmarks.fromJson(Map<String, dynamic> json) => KpiBenchmarks(
        avgAssigned: _asDouble(json['avgAssigned']),
        avgResolutionHours: _asDouble(json['avgResolutionHours']),
        completionRate: _asDouble(json['completionRate']),
        onTimeRate: _asNullableDouble(json['onTimeRate']),
        reopenRate: _asDouble(json['reopenRate']),
        disputeRate: _asDouble(json['disputeRate']),
      );
}

class KpiTotals {
  final int people;
  final int scoredPeople;
  final int rankedPeople;
  final int assigned;
  final int open;
  final int inProgress;
  final int closed;
  final int dueDatedClosed;
  final int overdue;
  final int stale;
  final int reopened;
  final int disputesAgainst;
  final int disputesRaised;
  final int created;
  final double completionRate;
  final double? onTimeRate;
  final double reopenRate;
  final double disputeRate;
  final double avgResolutionHours;
  final int avgScore;

  const KpiTotals({
    required this.people,
    required this.scoredPeople,
    required this.rankedPeople,
    required this.assigned,
    required this.open,
    required this.inProgress,
    required this.closed,
    required this.dueDatedClosed,
    required this.overdue,
    required this.stale,
    required this.reopened,
    required this.disputesAgainst,
    required this.disputesRaised,
    required this.created,
    required this.completionRate,
    required this.onTimeRate,
    required this.reopenRate,
    required this.disputeRate,
    required this.avgResolutionHours,
    required this.avgScore,
  });

  factory KpiTotals.fromJson(Map<String, dynamic> json) => KpiTotals(
        people: _asInt(json['people']),
        scoredPeople: _asInt(json['scoredPeople']),
        rankedPeople: _asInt(json['rankedPeople']),
        assigned: _asInt(json['assigned']),
        open: _asInt(json['open']),
        inProgress: _asInt(json['inProgress']),
        closed: _asInt(json['closed']),
        dueDatedClosed: _asInt(json['dueDatedClosed']),
        overdue: _asInt(json['overdue']),
        stale: _asInt(json['stale']),
        reopened: _asInt(json['reopened']),
        disputesAgainst: _asInt(json['disputesAgainst']),
        disputesRaised: _asInt(json['disputesRaised']),
        created: _asInt(json['created']),
        completionRate: _asDouble(json['completionRate']),
        onTimeRate: _asNullableDouble(json['onTimeRate']),
        reopenRate: _asDouble(json['reopenRate']),
        disputeRate: _asDouble(json['disputeRate']),
        avgResolutionHours: _asDouble(json['avgResolutionHours']),
        avgScore: _asInt(json['avgScore']),
      );
}

class KpiComponents {
  final int delivery;
  final int onTime;
  final int speed;
  final int quality;
  final int balance;

  const KpiComponents({
    required this.delivery,
    required this.onTime,
    required this.speed,
    required this.quality,
    required this.balance,
  });

  factory KpiComponents.fromJson(Map<String, dynamic> json) => KpiComponents(
        delivery: _asInt(json['delivery']),
        onTime: _asInt(json['onTime']),
        speed: _asInt(json['speed']),
        quality: _asInt(json['quality']),
        balance: _asInt(json['balance']),
      );

  List<MapEntry<String, int>> get entries => [
        MapEntry('Delivery', delivery),
        MapEntry('On-time', onTime),
        MapEntry('Speed', speed),
        MapEntry('Quality', quality),
        MapEntry('Load', balance),
      ];
}

class KpiFlag {
  final String code;
  final String label;
  final String severity;

  const KpiFlag({
    required this.code,
    required this.label,
    required this.severity,
  });

  factory KpiFlag.fromJson(Map<String, dynamic> json) => KpiFlag(
        code: (json['code'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        severity: (json['severity'] ?? 'info').toString(),
      );
}

class KpiPerson {
  final int userId;
  final String name;
  final String email;
  final String designation;
  final int roleId;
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
  final int stale;
  final int urgent;
  final int highPriority;
  final int reopened;
  final int dueDatedClosed;
  final int onTimeClosed;
  final double avgResolutionHours;
  final int createdTotal;
  final int disputesAgainst;
  final int disputesRaised;
  final double completionRate;
  final double? onTimeRate;
  final double reopenRate;
  final double disputeRate;
  final double loadRatio;
  final int? score;
  final String grade;
  final KpiComponents? components;
  final List<KpiFlag> flags;
  final String confidence;
  final bool atRisk;
  final bool rankable;
  final int? rank;
  final bool isScored;
  final bool isRanked;

  const KpiPerson({
    required this.userId,
    required this.name,
    required this.email,
    required this.designation,
    required this.roleId,
    required this.role,
    required this.departmentId,
    required this.departmentName,
    required this.departmentCode,
    required this.reportsTo,
    required this.assignedTotal,
    required this.open,
    required this.inProgress,
    required this.closed,
    required this.overdue,
    required this.stale,
    required this.urgent,
    required this.highPriority,
    required this.reopened,
    required this.dueDatedClosed,
    required this.onTimeClosed,
    required this.avgResolutionHours,
    required this.createdTotal,
    required this.disputesAgainst,
    required this.disputesRaised,
    required this.completionRate,
    required this.onTimeRate,
    required this.reopenRate,
    required this.disputeRate,
    required this.loadRatio,
    required this.score,
    required this.grade,
    required this.components,
    required this.flags,
    required this.confidence,
    required this.atRisk,
    required this.rankable,
    required this.rank,
    required this.isScored,
    required this.isRanked,
  });

  factory KpiPerson.fromJson(Map<String, dynamic> json) => KpiPerson(
        userId: _asInt(json['userId']),
        name: (json['name'] ?? 'Unknown').toString(),
        email: (json['email'] ?? '').toString(),
        designation: (json['designation'] ?? '').toString(),
        roleId: _asInt(json['roleId']),
        role: (json['role'] ?? '').toString(),
        departmentId: _asInt(json['departmentId']),
        departmentName: (json['departmentName'] ?? '').toString(),
        departmentCode: (json['departmentCode'] ?? '').toString(),
        reportsTo: _asNullableInt(json['reportsTo']),
        assignedTotal: _asInt(json['assignedTotal']),
        open: _asInt(json['open']),
        inProgress: _asInt(json['inProgress']),
        closed: _asInt(json['closed']),
        overdue: _asInt(json['overdue']),
        stale: _asInt(json['stale']),
        urgent: _asInt(json['urgent']),
        highPriority: _asInt(json['highPriority']),
        reopened: _asInt(json['reopened']),
        dueDatedClosed: _asInt(json['dueDatedClosed']),
        onTimeClosed: _asInt(json['onTimeClosed']),
        avgResolutionHours: _asDouble(json['avgResolutionHours']),
        createdTotal: _asInt(json['createdTotal']),
        disputesAgainst: _asInt(json['disputesAgainst']),
        disputesRaised: _asInt(json['disputesRaised']),
        completionRate: _asDouble(json['completionRate']),
        onTimeRate: _asNullableDouble(json['onTimeRate']),
        reopenRate: _asDouble(json['reopenRate']),
        disputeRate: _asDouble(json['disputeRate']),
        loadRatio: _asDouble(json['loadRatio']),
        score: _asNullableInt(json['score']),
        grade: (json['grade'] ?? 'No assigned work').toString(),
        components: json['components'] == null
            ? null
            : KpiComponents.fromJson(_asMap(json['components'])),
        flags: _asList(json['flags'], KpiFlag.fromJson),
        confidence: (json['confidence'] ?? 'none').toString(),
        atRisk: json['atRisk'] == true,
        rankable: json['rankable'] == true,
        rank: _asNullableInt(json['rank']),
        isScored: json['isScored'] == true,
        isRanked: json['isRanked'] == true,
      );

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

  /// Highest-severity flag, if any (high > medium > info).
  KpiFlag? get topFlag {
    if (flags.isEmpty) return null;
    const order = {'high': 0, 'medium': 1, 'info': 2};
    final sorted = [...flags]
      ..sort((a, b) =>
          (order[a.severity] ?? 3).compareTo(order[b.severity] ?? 3));
    return sorted.first;
  }
}

class KpiDepartment {
  final int departmentId;
  final String departmentName;
  final String departmentCode;
  final int people;
  final int scoredPeople;
  final int rankedPeople;
  final int assigned;
  final int open;
  final int closed;
  final int overdue;
  final int reopened;
  final int disputes;
  final double completionRate;
  final double? onTimeRate;
  final int? score;

  const KpiDepartment({
    required this.departmentId,
    required this.departmentName,
    required this.departmentCode,
    required this.people,
    required this.scoredPeople,
    required this.rankedPeople,
    required this.assigned,
    required this.open,
    required this.closed,
    required this.overdue,
    required this.reopened,
    required this.disputes,
    required this.completionRate,
    required this.onTimeRate,
    required this.score,
  });

  factory KpiDepartment.fromJson(Map<String, dynamic> json) => KpiDepartment(
        departmentId: _asInt(json['departmentId']),
        departmentName: (json['departmentName'] ?? 'Unassigned').toString(),
        departmentCode: (json['departmentCode'] ?? '').toString(),
        people: _asInt(json['people']),
        scoredPeople: _asInt(json['scoredPeople']),
        rankedPeople: _asInt(json['rankedPeople']),
        assigned: _asInt(json['assigned']),
        open: _asInt(json['open']),
        closed: _asInt(json['closed']),
        overdue: _asInt(json['overdue']),
        reopened: _asInt(json['reopened']),
        disputes: _asInt(json['disputes']),
        completionRate: _asDouble(json['completionRate']),
        onTimeRate: _asNullableDouble(json['onTimeRate']),
        score: _asNullableInt(json['score']),
      );
}

class KpiHighlight {
  final int userId;
  final String name;
  final int? score;
  final String grade;
  final String detail;
  final List<String> flags;

  const KpiHighlight({
    required this.userId,
    required this.name,
    required this.score,
    required this.grade,
    required this.detail,
    required this.flags,
  });

  factory KpiHighlight.fromJson(Map<String, dynamic> json) => KpiHighlight(
        userId: _asInt(json['userId']),
        name: (json['name'] ?? 'Unknown').toString(),
        score: _asNullableInt(json['score']),
        grade: (json['grade'] ?? '').toString(),
        detail: (json['detail'] ?? '').toString(),
        flags: (json['flags'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}

class KpiCheckBalance {
  final List<KpiHighlight> topPerformers;
  final List<KpiHighlight> needsAttention;
  final List<KpiHighlight> overloaded;
  final List<KpiHighlight> underutilized;
  final List<KpiHighlight> disputed;

  const KpiCheckBalance({
    required this.topPerformers,
    required this.needsAttention,
    required this.overloaded,
    required this.underutilized,
    required this.disputed,
  });

  factory KpiCheckBalance.fromJson(Map<String, dynamic> json) =>
      KpiCheckBalance(
        topPerformers: _asList(json['topPerformers'], KpiHighlight.fromJson),
        needsAttention:
            _asList(json['needsAttention'], KpiHighlight.fromJson),
        overloaded: _asList(json['overloaded'], KpiHighlight.fromJson),
        underutilized:
            _asList(json['underutilized'], KpiHighlight.fromJson),
        disputed: _asList(json['disputed'], KpiHighlight.fromJson),
      );

  factory KpiCheckBalance.empty() => const KpiCheckBalance(
        topPerformers: [],
        needsAttention: [],
        overloaded: [],
        underutilized: [],
        disputed: [],
      );

  bool get isEmpty =>
      topPerformers.isEmpty &&
      needsAttention.isEmpty &&
      overloaded.isEmpty &&
      underutilized.isEmpty &&
      disputed.isEmpty;
}
