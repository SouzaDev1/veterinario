enum ProtocolStepStatus {
  completed,
  blocked,
  overdue,
  today,
  upcoming,
}

class ProtocolDates {
  const ProtocolDates({
    required this.d0,
    required this.d8,
    required this.d10,
  });

  final DateTime d0;
  final DateTime d8;
  final DateTime d10;
}

class ProtocolStepProgress {
  const ProtocolStepProgress({
    required this.status,
    this.daysRemaining,
  });

  final ProtocolStepStatus status;
  final int? daysRemaining;
}

DateTime calendarDate(DateTime date) => DateTime.utc(date.year, date.month, date.day);

ProtocolDates calculateProtocolDates(
  DateTime startDate, {
  int d8OffsetDays = 8,
  int d10OffsetDays = 10,
}) {
  if (d8OffsetDays <= 0) {
    throw ArgumentError.value(d8OffsetDays, 'd8OffsetDays', 'Must be greater than zero.');
  }
  if (d10OffsetDays <= d8OffsetDays) {
    throw ArgumentError.value(
      d10OffsetDays,
      'd10OffsetDays',
      'Must be greater than d8OffsetDays.',
    );
  }

  final d0 = calendarDate(startDate);
  return ProtocolDates(
    d0: d0,
    d8: d0.add(Duration(days: d8OffsetDays)),
    d10: d0.add(Duration(days: d10OffsetDays)),
  );
}

ProtocolStepProgress getProtocolStepProgress({
  required DateTime dueDate,
  required DateTime today,
  DateTime? completedOn,
  bool prerequisiteCompleted = true,
}) {
  if (completedOn != null) {
    return const ProtocolStepProgress(status: ProtocolStepStatus.completed);
  }
  if (!prerequisiteCompleted) {
    return const ProtocolStepProgress(status: ProtocolStepStatus.blocked);
  }

  final daysRemaining =
      calendarDate(dueDate).difference(calendarDate(today)).inDays;
  if (daysRemaining < 0) {
    return const ProtocolStepProgress(status: ProtocolStepStatus.overdue);
  }
  if (daysRemaining == 0) {
    return const ProtocolStepProgress(status: ProtocolStepStatus.today);
  }
  return ProtocolStepProgress(
    status: ProtocolStepStatus.upcoming,
    daysRemaining: daysRemaining,
  );
}
