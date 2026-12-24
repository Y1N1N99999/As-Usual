/// 业务日按东八区自然日，避免设备时区把“今天”算错。
String businessToday([DateTime? now]) {
  final sh = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 8));
  final y = sh.year.toString().padLeft(4, '0');
  final m = sh.month.toString().padLeft(2, '0');
  final d = sh.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// 年月日必须真实存在。2026-02-30 不能靠 DateTime 进位混过去。
bool isCalendarDate(String raw) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw.trim());
  if (m == null) return false;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final dt = DateTime(y, mo, d);
  return dt.year == y && dt.month == mo && dt.day == d;
}

bool isUsableExamDate(String raw, {String? today}) {
  final date = raw.trim();
  if (!isCalendarDate(date)) return false;
  return date.compareTo(today ?? businessToday()) <= 0;
}

String reportDateShort(dynamic date) {
  final raw = '$date'.trim();
  if (raw.isEmpty || !isCalendarDate(raw)) return '日期待补';
  final d = DateTime.tryParse(raw);
  return d == null ? '日期待补' : '${d.month}月${d.day}日';
}

String reportDateLabel(dynamic date) {
  final raw = '$date'.trim();
  if (raw.isEmpty || !isCalendarDate(raw)) return '检查日期待核对';
  const weekdays = '一二三四五六日';
  final d = DateTime.tryParse(raw);
  if (d == null) return '检查日期待核对';
  return '${d.month}月${d.day}日 周${weekdays[d.weekday - 1]}';
}

/// 保存前整理检查日：有效日期留下，否则空串并标待核对。不改上传时间。
void stampExamDate(Map<String, dynamic> data, {String? today}) {
  final raw = '${data['date'] ?? ''}'.trim();
  final keptRaw = '${data['date_raw'] ?? ''}'.trim();
  if (raw.isNotEmpty && keptRaw.isEmpty) data['date_raw'] = raw;
  if (isUsableExamDate(raw, today: today)) {
    data['date'] = raw;
    if (data['date_status'] != 'confirmed') data['date_status'] = 'ok';
    return;
  }
  data['date'] = '';
  data['date_status'] = 'pending';
}

bool examDatePending(Map<String, dynamic> data) {
  final date = '${data['date'] ?? ''}'.trim();
  if (date.isEmpty) return true;
  if (!isCalendarDate(date)) return true;
  return data['date_status'] == 'pending';
}

double? _numeric(dynamic v) => double.tryParse('$v'.trim());

bool _positiveText(dynamic v) =>
    RegExp(r'^(±|\+{1,4}|阳性|弱阳性)$').hasMatch('${v ?? ''}'.trim());

String printedLabFlag(dynamic raw) => _printedFlag(raw);

String _printedFlag(dynamic raw) {
  final s = '$raw'.trim().toLowerCase();
  if (s.isEmpty || s == '正常' || s == 'n') return '';
  if (s.contains('↓') || s == 'l' || s.contains('偏低') || s.contains('降低')) {
    return '↓';
  }
  if (s.contains('↑') ||
      s == 'h' ||
      s.contains('偏高') ||
      s.contains('增高') ||
      s.contains('升高')) {
    return '↑';
  }
  if (s == '+' || s == '±' || s.contains('阳性') || s == '异常') return '+';
  return '';
}

String _valueMark(dynamic raw) {
  final s = '$raw'.trim();
  if (s.endsWith('↓') || s.endsWith('偏低')) return '↓';
  if (s.endsWith('↑') || s.endsWith('偏高')) return '↑';
  if (RegExp(r'\d(?:H|h)$').hasMatch(s)) return '↑';
  if (RegExp(r'\d(?:L|l)$').hasMatch(s)) return '↓';
  return '';
}

class RefBounds {
  const RefBounds({
    this.low,
    this.high,
    this.lowInclusive = true,
    this.highInclusive = true,
  });
  final double? low;
  final double? high;
  final bool lowInclusive;
  final bool highInclusive;

  bool get isEmpty => low == null && high == null;
}

enum LabKind { inRange, high, low, qualitative, pending, conflict }

class LabJudgment {
  const LabJudgment(this.kind, {this.flag = '', this.note = ''});
  final LabKind kind;
  final String flag;
  final String note;

  bool get countsHigh => kind == LabKind.high;
  bool get countsLow => kind == LabKind.low;
  bool get countsInRange => kind == LabKind.inRange;
  bool get countsQualitative => kind == LabKind.qualitative;
  bool get needsReview => kind == LabKind.pending || kind == LabKind.conflict;
}

RefBounds parseReferenceBounds(String raw) {
  var s = raw.trim().replaceAll(RegExp(r'\s'), '');
  if (s.isEmpty) return const RefBounds();
  s = s.replaceAll(RegExp(r'[()（）]'), '');
  s = s
      .replaceAll('～', '-')
      .replaceAll('~', '-')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll('至', '-')
      .replaceAll('到', '-');
  if (RegExp(r'阴性|阳性|正常|未见').hasMatch(s)) return const RefBounds();
  final between = RegExp(
    r'^(\d+(?:\.\d+)?|\.\d+)-(\d+(?:\.\d+)?|\.\d+)$',
  ).firstMatch(s);
  if (between != null) {
    final a = double.parse(between.group(1)!);
    final b = double.parse(between.group(2)!);
    if (a > b) return const RefBounds();
    return RefBounds(low: a, high: b);
  }
  final lt = RegExp(r'^(<|≤)(\d+(?:\.\d+)?|\.\d+)$').firstMatch(s);
  if (lt != null) {
    return RefBounds(
      high: double.parse(lt.group(2)!),
      highInclusive: lt.group(1) == '≤',
    );
  }
  final gt = RegExp(r'^(>|≥)(\d+(?:\.\d+)?|\.\d+)$').firstMatch(s);
  if (gt != null) {
    return RefBounds(
      low: double.parse(gt.group(2)!),
      lowInclusive: gt.group(1) == '≥',
    );
  }
  return const RefBounds();
}

/// 已核对的数字上下限优先；否则读原文，并保留 < 与 ≤ 的开闭。
RefBounds boundsDetailOf(Map<String, dynamic> m) {
  if (m['range_confirmed'] == true) {
    final lo = _numeric(m['low']);
    final hi = _numeric(m['high']);
    if (lo != null || hi != null) {
      if (lo != null && hi != null && lo > hi) return const RefBounds();
      return RefBounds(low: lo, high: hi);
    }
  }
  final ref = '${m['reference'] ?? ''}'.trim();
  if (ref.isNotEmpty) {
    final parsed = parseReferenceBounds(ref);
    if (!parsed.isEmpty) return parsed;
  }
  final lo = _numeric(m['low']);
  final hi = _numeric(m['high']);
  if (lo != null || hi != null) {
    if (lo != null && hi != null && lo > hi) return const RefBounds();
    return RefBounds(low: lo, high: hi);
  }
  return const RefBounds();
}

String computedArrow(Map<String, dynamic> m) {
  final v = _numeric(m['value']);
  if (v == null) return '';
  final b = boundsDetailOf(m);
  if (b.isEmpty) return '';
  if (b.low != null) {
    final below = b.lowInclusive ? v < b.low! : v <= b.low!;
    if (below) return '↓';
  }
  if (b.high != null) {
    final above = b.highInclusive ? v > b.high! : v >= b.high!;
    if (above) return '↑';
  }
  return '';
}

bool _qualitativeValue(dynamic v) {
  final s = '${v ?? ''}'.trim();
  if (s.isEmpty) return false;
  if (_positiveText(s)) return true;
  return RegExp(r'^(阴性|未见|未检出|-)$').hasMatch(s);
}

LabJudgment judgeItem(Map<String, dynamic> m) {
  final value = '${m['value'] ?? ''}'.trim();
  if (value.isEmpty) {
    return const LabJudgment(LabKind.pending, note: '参考信息不全，查看原件');
  }
  if (_qualitativeValue(value)) {
    return LabJudgment(
      LabKind.qualitative,
      flag: _positiveText(value) ? '+' : '',
      note: value,
    );
  }
  if (_numeric(value) == null && RegExp(r'^[<>≤≥]').hasMatch(value)) {
    return const LabJudgment(LabKind.pending, note: '参考信息不全，查看原件');
  }

  final computed = computedArrow(m);
  final printed = _printedFlag(m['flag']);
  final mark = _valueMark(value);
  final arrow = printed.isNotEmpty ? printed : mark;
  final bounds = boundsDetailOf(m);

  if (_numeric(value) != null && !bounds.isEmpty) {
    if (arrow == '↑' || arrow == '↓') {
      if (computed.isEmpty || computed != arrow) {
        return const LabJudgment(
          LabKind.conflict,
          note: '原件标记与范围不一致，待核对',
        );
      }
    }
    if (computed == '↑') return const LabJudgment(LabKind.high, flag: '↑');
    if (computed == '↓') return const LabJudgment(LabKind.low, flag: '↓');
    return const LabJudgment(LabKind.inRange);
  }

  if (arrow == '↑') {
    return const LabJudgment(LabKind.high, flag: '↑', note: '原单标记');
  }
  if (arrow == '↓') {
    return const LabJudgment(LabKind.low, flag: '↓', note: '原单标记');
  }
  if (arrow == '+' || _positiveText(value)) {
    return LabJudgment(LabKind.qualitative, flag: '+', note: value);
  }
  if (_numeric(value) != null && bounds.isEmpty && arrow.isEmpty) {
    return const LabJudgment(LabKind.pending, note: '参考信息不全，查看原件');
  }
  if (_numeric(value) == null) {
    return LabJudgment(LabKind.qualitative, note: value);
  }
  return const LabJudgment(LabKind.pending, note: '参考信息不全，查看原件');
}

class LabCounts {
  const LabCounts({
    required this.high,
    required this.low,
    required this.inRange,
    required this.qualitative,
    required this.pending,
  });
  final int high, low, inRange, qualitative, pending;
  int get total => high + low + inRange + qualitative + pending;
}

LabCounts countItems(List<Map<String, dynamic>> items) {
  var high = 0, low = 0, inRange = 0, qualitative = 0, pending = 0;
  for (final m in items) {
    switch (judgeItem(m).kind) {
      case LabKind.high:
        high++;
      case LabKind.low:
        low++;
      case LabKind.inRange:
        inRange++;
      case LabKind.qualitative:
        qualitative++;
      case LabKind.pending:
      case LabKind.conflict:
        pending++;
    }
  }
  return LabCounts(
    high: high,
    low: low,
    inRange: inRange,
    qualitative: qualitative,
    pending: pending,
  );
}

String effectiveRangeText(Map<String, dynamic> m) {
  if (m['range_confirmed'] == true) {
    final lo = '${m['low'] ?? ''}'.trim();
    final hi = '${m['high'] ?? ''}'.trim();
    if (lo.isEmpty && hi.isEmpty) return '';
    if (lo.isEmpty) return '≤$hi';
    if (hi.isEmpty) return '≥$lo';
    return '$lo–$hi';
  }
  final ref = '${m['reference'] ?? ''}'.trim();
  if (ref.isNotEmpty) return ref;
  final lo = '${m['low'] ?? ''}'.trim(), hi = '${m['high'] ?? ''}'.trim();
  if (lo.isEmpty && hi.isEmpty) return '';
  return '$lo–$hi';
}

bool rangesComparable(Map<String, dynamic> a, Map<String, dynamic> b) {
  final ba = boundsDetailOf(a);
  final bb = boundsDetailOf(b);
  if (ba.isEmpty || bb.isEmpty) return false;
  return ba.low == bb.low &&
      ba.high == bb.high &&
      ba.lowInclusive == bb.lowInclusive &&
      ba.highInclusive == bb.highInclusive;
}

String labMethodOf(Map<String, dynamic> item, [Map<String, dynamic>? doc]) {
  final fromItem = '${item['method'] ?? ''}'.trim();
  if (fromItem.isNotEmpty) return fromItem;
  return '${doc?['method'] ?? ''}'.trim();
}

/// 范围相同，且检验方法两边都写明并一致，才允许连线。方法不明只并列原值。
bool labsComparable(
  Map<String, dynamic> a,
  Map<String, dynamic> b, {
  Map<String, dynamic>? docA,
  Map<String, dynamic>? docB,
}) {
  if (!rangesComparable(a, b)) return false;
  final methodA = labMethodOf(a, docA);
  final methodB = labMethodOf(b, docB);
  if (methodA.isEmpty || methodB.isEmpty) return false;
  return methodA == methodB;
}

List<String> dateCandidateLines(Map<String, dynamic> data) {
  final raw = data['date_candidates'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map)
        '第${item['page'] ?? '?'}页：${item['date'] ?? ''}'.trim(),
  ];
}
