import 'dart:math' as math;

import 'domain.dart';
import 'lab_judge.dart';

/// 复查对比只复述报告上的数字和字眼，不判断病情。
const compareDisclaimer = '只作记录对比，具体请问医生。';

const imagingModalities = ['CT', '超声', '磁共振', 'X线', '钼靶', 'PET'];

const _siteAliases = <String, List<String>>{
  '甲状腺': ['甲状腺'],
  '胸': ['胸部', '肺部', '肺', '胸腔', '纵隔'],
  '乳': ['乳腺', '乳房'],
  '肝': ['肝脏', '肝'],
  '胆': ['胆囊', '胆管', '胆'],
  '胰': ['胰腺', '胰'],
  '脾': ['脾脏', '脾'],
  '肾': ['肾脏', '肾'],
  '颅脑': ['头颅', '颅脑', '头部', '脑'],
  '颈': ['颈部', '颈'],
  '心': ['心脏'],
  '腹': ['腹部', '腹腔', '盆腔'],
  '骨': ['骨骼', '关节'],
};

const _siteLabel = <String, String>{
  '甲状腺': '甲状腺',
  '胸': '胸部',
  '乳': '乳腺',
  '肝': '肝脏',
  '胆': '胆',
  '胰': '胰腺',
  '脾': '脾',
  '肾': '肾',
  '颅脑': '头颅',
  '颈': '颈部',
  '心': '心脏',
  '腹': '腹部',
  '骨': '骨关节',
};

const _lobes = [
  '上叶',
  '下叶',
  '中叶',
  '尖段',
  '前段',
  '后段',
  '外上',
  '内上',
  '外下',
  '内下',
  '舌段',
];

String canonicalModality(String raw) {
  final s = raw.toLowerCase();
  if (s.contains('磁共振') ||
      s.contains('mri') ||
      RegExp(r'(^|[^a-z])mr([^a-z]|$)').hasMatch(s))
    return '磁共振';
  if (s.contains('ct')) return 'CT';
  if (s.contains('超声') || s.contains('b超') || s.contains('彩超')) return '超声';
  if (s.contains('钼靶')) return '钼靶';
  if (s.contains('pet')) return 'PET';
  if (s.contains('x线') ||
      s.contains('x光') ||
      s.contains('平片') ||
      s.contains('胸片') ||
      RegExp(r'(^|[^a-z])dr([^a-z]|$)').hasMatch(s))
    return 'X线';
  return '';
}

String canonicalSite(String raw) {
  final s = raw.replaceAll(RegExp(r'\s'), '');
  String? found;
  var best = 0;
  for (final e in _siteAliases.entries) {
    for (final alias in e.value) {
      if (s.contains(alias) && alias.length > best) {
        found = e.key;
        best = alias.length;
      }
    }
  }
  return found ?? '';
}

List<String> stringList(dynamic v) {
  if (v is List) {
    final out = <String>[];
    for (final e in v) {
      final t = '$e'.trim();
      if (t.isNotEmpty && !out.contains(t)) out.add(t);
    }
    return out;
  }
  if (v is String) return splitTerms(v);
  return const [];
}

List<String> splitTerms(String raw) {
  final out = <String>[];
  for (final part in raw.split(RegExp(r'[、,，;；\n]'))) {
    final t = part.trim();
    if (t.isNotEmpty && !out.contains(t)) out.add(t);
  }
  return out;
}

String initialTermsText(Json data) {
  final top = stringList(data['terms']);
  if (top.isNotEmpty) return top.join('、');
  final lesions = data['lesions'];
  if (lesions is List && lesions.isNotEmpty && lesions.first is Map) {
    return stringList((lesions.first as Map)['terms']).join('、');
  }
  return '';
}

String imagingBlurb(Json data) {
  final lines = <String>[];
  final head = [
    data['site'],
    data['modality'],
    data['lesion'],
  ].map((e) => '$e'.trim()).where((e) => e.isNotEmpty).join(' · ');
  if (head.isNotEmpty) lines.add(head);
  final s1 = '${data['size1'] ?? ''}'.trim();
  final s2 = '${data['size2'] ?? ''}'.trim();
  if (s1.isNotEmpty || s2.isNotEmpty) {
    lines.add(
      [
        if (s1.isNotEmpty) '长径 $s1 mm',
        if (s2.isNotEmpty) '短径 $s2 mm',
      ].join('，'),
    );
  }
  final terms = stringList(data['terms']);
  if (terms.isNotEmpty) lines.add(terms.join('、'));
  final follow = '${data['follow_up'] ?? ''}'.trim();
  if (follow.isNotEmpty) lines.add('报告里的复查建议：$follow');
  final words = '${data['change_words'] ?? ''}'.trim();
  if (words.isNotEmpty) lines.add('报告原文：$words');
  if (lines.isNotEmpty) return lines.join('\n');
  final findings = '${data['findings'] ?? ''}'.trim();
  if (findings.isEmpty) return '';
  return findings.length > 80 ? '${findings.substring(0, 80)}…' : findings;
}

/// 「3个月后」「半年后」按报告日期推一个复查日。认不出就返回 null，不猜。
String? suggestFollowUpDate(String text, String fromDate) {
  final base = DateTime.tryParse(fromDate);
  if (base == null) return null;
  final s = text.trim();
  if (s.isEmpty) return null;
  final iso = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (iso != null) return '${iso[1]}-${iso[2]}-${iso[3]}';
  if (s.contains('半年'))
    return day(DateTime(base.year, base.month + 6, base.day));
  final months = RegExp(r'(\d+)\s*个?月').firstMatch(s);
  if (months != null)
    return day(
      DateTime(base.year, base.month + int.parse(months.group(1)!), base.day),
    );
  final weeks = RegExp(r'(\d+)\s*周').firstMatch(s);
  if (weeks != null)
    return day(base.add(Duration(days: 7 * int.parse(weeks.group(1)!))));
  final days = RegExp(r'(\d+)\s*天').firstMatch(s);
  if (days != null)
    return day(base.add(Duration(days: int.parse(days.group(1)!))));
  return null;
}

class ImagingLesion {
  const ImagingLesion({
    required this.location,
    this.size1 = '',
    this.size2 = '',
    this.terms = const [],
    this.note = '',
  });

  final String location;
  final String size1;
  final String size2;
  final List<String> terms;
  final String note;

  double? get long => numeric(size1);
  double? get short => numeric(size2);

  bool get hasContent =>
      location.isNotEmpty ||
      size1.isNotEmpty ||
      size2.isNotEmpty ||
      terms.isNotEmpty ||
      note.isNotEmpty;
}

class ImagingStudy {
  const ImagingStudy({
    required this.id,
    required this.date,
    required this.modality,
    required this.siteId,
    required this.siteText,
    required this.lesions,
    this.followUp = '',
    this.changeWords = '',
    this.findings = '',
  });

  final String id;
  final String date;
  final String modality;
  final String siteId;
  final String siteText;
  final List<ImagingLesion> lesions;
  final String followUp;
  final String changeWords;
  final String findings;
}

ImagingStudy? imagingStudyOf(Record r) =>
    imagingStudyFrom(r.data, id: r.id, date: '${r.data['date'] ?? ''}');

ImagingStudy? imagingStudyFrom(
  Json data, {
  required String id,
  required String date,
}) {
  if (data['category'] != '影像') return null;
  final lesions = <ImagingLesion>[];
  final raw = data['lesions'];
  if (raw is List) {
    for (final e in raw) {
      if (e is! Map) continue;
      final lesion = ImagingLesion(
        location: '${e['location'] ?? e['lesion'] ?? ''}'.trim(),
        size1: '${e['size1'] ?? ''}'.trim(),
        size2: '${e['size2'] ?? ''}'.trim(),
        terms: stringList(e['terms']),
        note: '${e['note'] ?? ''}'.trim(),
      );
      if (lesion.hasContent) lesions.add(lesion);
    }
  }
  final topTerms = stringList(data['terms']);
  if (lesions.isEmpty) {
    final one = ImagingLesion(
      location: '${data['lesion'] ?? ''}'.trim(),
      size1: '${data['size1'] ?? ''}'.trim(),
      size2: '${data['size2'] ?? ''}'.trim(),
      terms: topTerms,
      note: '${data['change_words'] ?? ''}'.trim(),
    );
    if (one.hasContent) lesions.add(one);
  }
  final blob = [
    data['site'],
    data['lesion'],
    data['title'],
    for (final l in lesions) l.location,
  ].join(' ');
  final modality = canonicalModality(
    '${data['modality'] ?? ''} ${data['title'] ?? ''}',
  );
  final siteId = canonicalSite(blob);
  final rawSite = '${data['site'] ?? ''}'.trim();
  return ImagingStudy(
    id: id,
    date: date,
    modality: modality,
    siteId: siteId,
    siteText: rawSite.isNotEmpty ? rawSite : (_siteLabel[siteId] ?? ''),
    lesions: lesions,
    followUp: '${data['follow_up'] ?? ''}'.trim(),
    changeWords: '${data['change_words'] ?? ''}'.trim(),
    findings: '${data['findings'] ?? ''}'.trim(),
  );
}

bool _sideConflict(String a, String b) {
  String? side(String s) {
    final left = s.contains('左');
    final right = s.contains('右');
    if (s.contains('双')) return '双';
    if (left && !right) return '左';
    if (right && !left) return '右';
    return null;
  }

  final x = side(a);
  final y = side(b);
  return x != null && y != null && x != y;
}

bool _lobeConflict(String a, String b) {
  final x = {
    for (final t in _lobes)
      if (a.contains(t)) t,
  };
  final y = {
    for (final t in _lobes)
      if (b.contains(t)) t,
  };
  if (x.isEmpty || y.isEmpty) return false;
  if (x.intersection(y).isNotEmpty) return false;
  bool covers(Set<String> small, Set<String> big) =>
      small.every((t) => big.any((u) => u.contains(t) || t.contains(u)));
  if (covers(x, y) || covers(y, x)) return false;
  return true;
}

String _normLoc(String s) =>
    s.replaceAll(RegExp(r'[\s，,。．.、；;（）()]'), '').toLowerCase();

bool locationsCompatible(String a, String b) {
  final x = _normLoc(a);
  final y = _normLoc(b);
  if (x.isEmpty || y.isEmpty) return false;
  if (_sideConflict(x, y) || _lobeConflict(x, y)) return false;
  if (x == y || x.contains(y) || y.contains(x)) return true;
  final sx = canonicalSite(x);
  final sy = canonicalSite(y);
  if (sx.isNotEmpty && sx == sy && (x.contains(y) || y.contains(x)))
    return true;
  return false;
}

bool sharesLesion(ImagingStudy a, ImagingStudy b) {
  if (a.lesions.length <= 1 && b.lesions.length <= 1) {
    final x = a.lesions.isEmpty ? '' : a.lesions.first.location;
    final y = b.lesions.isEmpty ? '' : b.lesions.first.location;
    if (x.isEmpty || y.isEmpty) return true;
    return locationsCompatible(x, y);
  }
  return a.lesions.any(
    (l) => b.lesions.any((m) => locationsCompatible(l.location, m.location)),
  );
}

bool studiesComparable(ImagingStudy a, ImagingStudy b) {
  if (a.modality.isNotEmpty &&
      b.modality.isNotEmpty &&
      a.modality != b.modality)
    return false;
  if (a.siteId.isNotEmpty && b.siteId.isNotEmpty && a.siteId != b.siteId)
    return false;
  if (a.siteId.isEmpty && b.siteId.isEmpty) {
    return a.lesions.any(
      (l) => b.lesions.any((m) => locationsCompatible(l.location, m.location)),
    );
  }
  if (a.siteId.isEmpty || b.siteId.isEmpty) {
    final known = a.siteId.isNotEmpty ? a.siteId : b.siteId;
    final other = a.siteId.isEmpty ? a : b;
    for (final l in other.lesions) {
      final site = canonicalSite(l.location);
      if (site.isNotEmpty && site != known) return false;
    }
  }
  return true;
}

bool isEarlierRecord(String dateA, String idA, String dateB, String idB) {
  if (dateA.isEmpty || dateB.isEmpty) return false;
  final c = dateA.compareTo(dateB);
  if (c < 0) return true;
  if (c > 0) return false;
  return idA.compareTo(idB) < 0;
}

class ImagingCard {
  const ImagingCard({
    required this.title,
    required this.baseline,
    required this.currentDate,
    required this.currentSize,
    required this.currentTerms,
    this.earlierDate = '',
    this.earlierSize = '',
    this.earlierTerms = '',
    this.sizeChange = '',
    this.termChanges = const [],
    this.reportWords = '',
    this.followUp = '',
  });

  final String title;
  final bool baseline;
  final String earlierDate;
  final String currentDate;
  final String earlierSize;
  final String currentSize;
  final String earlierTerms;
  final String currentTerms;
  final String sizeChange;
  final List<String> termChanges;
  final String reportWords;
  final String followUp;
}

String lesionSizeText(ImagingLesion lesion) {
  final a = lesion.size1.trim();
  final b = lesion.size2.trim();
  if (lesion.long == null && lesion.short == null) return '报告没写大小';
  if (a.isNotEmpty &&
      b.isNotEmpty &&
      lesion.long != null &&
      lesion.short != null)
    return '$a × $b mm';
  if (lesion.long != null && a.isNotEmpty) return '长径 $a mm';
  if (lesion.short != null && b.isNotEmpty) return '短径 $b mm';
  return '报告没写大小';
}

String _termsText(List<String> terms) =>
    terms.isEmpty ? '没有写下描述字眼' : terms.join('、');

String sizeChangeLabel(ImagingLesion earlier, ImagingLesion current) {
  final x = earlier.long;
  final y = current.long;
  if (x == null || y == null) return '';
  final tol = math.max(0.5, x.abs() * 0.05);
  final d = y - x;
  if (d.abs() < tol) return '长径相仿';
  return d < 0 ? '长径变小' : '长径变大';
}

List<String> termChangeLines(List<String> before, List<String> after) {
  String key(String s) => s.replaceAll(RegExp(r'\s'), '').toLowerCase();
  final prev = before.map(key).toSet();
  final next = after.map(key).toSet();
  final added = after.where((t) => !prev.contains(key(t))).toList();
  final removed = before.where((t) => !next.contains(key(t))).toList();
  return [
    if (added.isNotEmpty) '新出现：${added.join('、')}',
    if (removed.isNotEmpty) '这次没再写：${removed.join('、')}',
  ];
}

String _clip(String s) {
  final t = s.trim();
  if (t.isEmpty) return '';
  return t.length > 80 ? '${t.substring(0, 80)}…' : t;
}

String _cardTitle(ImagingStudy study, ImagingLesion? lesion) {
  final place = (lesion?.location.trim().isNotEmpty ?? false)
      ? lesion!.location.trim()
      : study.siteText;
  final mod = study.modality;
  if (place.isEmpty && mod.isEmpty) return '影像';
  if (mod.isEmpty) return place;
  if (place.isEmpty) return mod;
  if (place.toLowerCase().contains(mod.toLowerCase())) return place;
  return '$place · $mod';
}

ImagingCard _pair(
  ImagingStudy prior,
  ImagingLesion? earlier,
  ImagingStudy current,
  ImagingLesion later, {
  bool fresh = false,
}) {
  final words = [
    later.note,
    current.changeWords,
  ].map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().join('；');
  return ImagingCard(
    title: _cardTitle(current, later),
    baseline: false,
    earlierDate: prior.date,
    currentDate: current.date,
    earlierSize: earlier == null ? '报告没写大小' : lesionSizeText(earlier),
    currentSize: lesionSizeText(later),
    earlierTerms: earlier == null ? '' : _termsText(earlier.terms),
    currentTerms: _termsText(later.terms),
    sizeChange: earlier == null ? '' : sizeChangeLabel(earlier, later),
    termChanges: fresh
        ? [if (later.terms.isNotEmpty) '新出现：${later.terms.join('、')}']
        : earlier == null
        ? const []
        : termChangeLines(earlier.terms, later.terms),
    reportWords: words,
    followUp: current.followUp,
  );
}

ImagingCard _baseline(ImagingStudy current, ImagingLesion? lesion) {
  final later = lesion ?? const ImagingLesion(location: '');
  final note = _clip(later.note.isNotEmpty ? later.note : current.findings);
  return ImagingCard(
    title: _cardTitle(current, lesion),
    baseline: true,
    currentDate: current.date,
    currentSize: lesion == null ? '报告没写大小' : lesionSizeText(later),
    currentTerms: lesion == null
        ? (note.isEmpty ? '没有写下描述字眼' : note)
        : _termsText(later.terms),
    reportWords: current.changeWords,
    followUp: current.followUp,
  );
}

/// 只和更早的、同一方式同一部位的病灶比。看旧报告时不会把以后的结果排到前面。
List<ImagingCard> imagingCards(Record current, List<Record> docs) {
  final study = imagingStudyOf(current);
  if (study == null) return const [];
  ImagingStudy? prior;
  for (final doc in docs) {
    if (doc.id == current.id) continue;
    final other = imagingStudyOf(doc);
    if (other == null) continue;
    if (!isEarlierRecord(other.date, other.id, study.date, study.id)) continue;
    if (!studiesComparable(other, study) || !sharesLesion(other, study))
      continue;
    if (prior == null ||
        isEarlierRecord(prior.date, prior.id, other.date, other.id))
      prior = other;
  }
  if (prior == null) {
    if (study.lesions.isEmpty) return [_baseline(study, null)];
    return [for (final lesion in study.lesions) _baseline(study, lesion)];
  }
  if (study.lesions.length <= 1 && prior.lesions.length <= 1) {
    final earlier = prior.lesions.isEmpty ? null : prior.lesions.first;
    final later = study.lesions.isEmpty
        ? const ImagingLesion(location: '')
        : study.lesions.first;
    final locOk =
        earlier == null ||
        earlier.location.isEmpty ||
        later.location.isEmpty ||
        locationsCompatible(earlier.location, later.location);
    if (locOk) return [_pair(prior, earlier, study, later)];
    return [_pair(prior, null, study, later, fresh: true)];
  }
  final used = <int>{};
  final cards = <ImagingCard>[];
  final currentLesions = study.lesions.isEmpty
      ? const [ImagingLesion(location: '')]
      : study.lesions;
  for (final later in currentLesions) {
    var found = -1;
    for (var i = 0; i < prior.lesions.length; i++) {
      if (used.contains(i)) continue;
      if (later.location.isNotEmpty &&
          locationsCompatible(prior.lesions[i].location, later.location)) {
        found = i;
        break;
      }
    }
    if (found >= 0) {
      used.add(found);
      cards.add(_pair(prior, prior.lesions[found], study, later));
    } else {
      cards.add(_pair(prior, null, study, later, fresh: true));
    }
  }
  return cards;
}

bool hasPriorImaging(List<Record> docs, Json data, {String exceptId = ''}) {
  final current = imagingStudyFrom(
    data,
    id: exceptId.isEmpty ? 'new' : exceptId,
    date: '${data['date'] ?? ''}',
  );
  if (current == null || current.date.isEmpty) return false;
  for (final doc in docs) {
    if (doc.id == exceptId) continue;
    final other = imagingStudyOf(doc);
    if (other == null) continue;
    if (!isEarlierRecord(other.date, other.id, current.date, current.id))
      continue;
    if (studiesComparable(other, current) && sharesLesion(other, current))
      return true;
  }
  return false;
}

String flagWord(Json m) {
  final j = judgeItem(m);
  return switch (j.kind) {
    LabKind.high => '高了',
    LabKind.low => '低了',
    LabKind.qualitative => j.flag == '+' ? '不是阴性' : (j.note.isEmpty ? '定性' : j.note),
    LabKind.pending || LabKind.conflict => '待核对',
    LabKind.inRange => '范围内',
  };
}

double? rangeDistance(Json m) {
  final v = numeric(m['value']);
  if (v == null) return null;
  final (lo, hi) = boundsOf(m);
  if (lo != null && v < lo) return lo - v;
  if (hi != null && v > hi) return v - hi;
  if (lo != null || hi != null) return 0;
  return null;
}

/// 只比较数值方向。参考范围不同或口径不明时不计算升降。
String labChangeLabel(Json earlier, Json later) {
  if (!rangesComparable(earlier, later)) return '两次参考范围不同';
  final a = numeric(earlier['value']);
  final b = numeric(later['value']);
  if (a == null || b == null) return '';
  if (b > a) return '增加';
  if (b < a) return '减少';
  return '数值相同';
}

class LabPoint {
  const LabPoint({
    required this.date,
    required this.value,
    required this.mark,
    this.number,
    this.docId = '',
    this.hospital = '',
    this.reference = '',
    this.printedFlag = '',
  });
  final String date;
  final String value;
  final String mark;
  final double? number;
  final String docId;
  final String hospital;
  final String reference;
  final String printedFlag;
}

class LabCard {
  const LabCard({
    required this.keyId,
    required this.name,
    required this.unit,
    required this.reference,
    required this.points,
    required this.change,
    required this.trend,
    this.low,
    this.high,
    this.comparable = true,
    this.anchorDocId = '',
  });

  final String keyId;
  final String name;
  final String unit;
  final String reference;
  final List<LabPoint> points;
  final String change;
  final List<TrendPoint> trend;
  final double? low;
  final double? high;
  final bool comparable;
  final String anchorDocId;

  String get subtitle {
    if (unit.isEmpty && reference.isEmpty) return '按报告原文';
    if (reference.isEmpty) return unit;
    if (unit.isEmpty) return '参考 $reference';
    return '$unit · 参考 $reference';
  }
}

String markFace(String mark) => switch (mark) {
  '高了' => '偏高',
  '低了' => '偏低',
  '范围内' => '范围内',
  '待核对' => '待核对',
  _ => mark,
};

/// 卡片右上角只写数值方向或不可比原因，不写好转、加重。
String designStatus(LabCard card) {
  if (card.change == '两次参考范围不同') return '两次参考范围不同';
  if (card.points.length < 2) {
    final last = card.points.isEmpty ? '' : card.points.last.mark;
    return markFace(last);
  }
  return switch (card.change) {
    '增加' => '数值增加',
    '减少' => '数值减少',
    '数值相同' => '数值相同',
    _ => card.change,
  };
}

String _numText(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  final s = v.abs() < 10 ? v.toStringAsFixed(2) : v.toStringAsFixed(1);
  return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

String compareSentence(LabCard card) {
  if (card.points.length < 2) return '记下了，下次复查可以比。';
  if (card.change == '两次参考范围不同' || !card.comparable) {
    final earlier = card.points[card.points.length - 2];
    final later = card.points.last;
    return '两次参考范围不同。上次 ${earlier.value}${card.unit.isEmpty ? '' : ' ${card.unit}'}，参考 ${earlier.reference.isEmpty ? '未写' : earlier.reference}；这次 ${later.value}${card.unit.isEmpty ? '' : ' ${card.unit}'}，参考 ${later.reference.isEmpty ? '未写' : later.reference}。';
  }
  final earlier = card.points[card.points.length - 2];
  final later = card.points.last;
  final a = earlier.number;
  final b = later.number;
  if (a == null || b == null) return '只列出原值，不计算变化。';
  final unit = card.unit.isEmpty ? '' : ' ${card.unit}';
  if (b > a) return '比上次增加 ${_numText(b - a)}$unit。';
  if (b < a) return '比上次减少 ${_numText(a - b)}$unit。';
  return '数值相同。';
}

Record? previousComparableDoc(Record current, List<Record> docs, String key) {
  if (examDatePending(current.data)) return null;
  final currentDate = '${current.data['date']}';
  final earlier =
      docs
          .where(
            (d) =>
                d.id != current.id &&
                d.memberId == current.memberId &&
                labCategories.contains(d.data['category']) &&
                !examDatePending(d.data) &&
                '${d.data['date']}'.compareTo(currentDate) < 0 &&
                itemsOf(d).any((m) => metricKey(m) == key),
          )
          .toList()
        ..sort(byDateTime);
  if (earlier.isEmpty) return null;
  return earlier.last;
}

List<Record> sameDayCandidates(Record current, List<Record> docs, String key) {
  if (examDatePending(current.data)) return const [];
  final date = '${current.data['date']}';
  return [
    for (final d in docs)
      if (d.id != current.id &&
          d.memberId == current.memberId &&
          labCategories.contains(d.data['category']) &&
          '${d.data['date']}' == date &&
          itemsOf(d).any((m) => metricKey(m) == key))
        d,
  ];
}

String labFollowLine(Record current, List<Record> docs) {
  if (!labCategories.contains('${current.data['category']}')) return '';
  if (examDatePending(current.data)) return '检查日期待核对，暂不比较';
  final mine = itemsOf(current);
  if (mine.isEmpty) return '记下了，下次复查可以比';
  var compared = 0;
  var pending = 0;
  var changed = 0;
  String? prevDate;
  for (final item in mine) {
    final key = metricKey(item);
    final sameDay = sameDayCandidates(current, docs, key);
    if (sameDay.length > 1) return '同日有多份可比报告，请选择上次';
    final prev = previousComparableDoc(current, docs, key);
    if (prev == null) continue;
    compared++;
    prevDate ??= '${prev.data['date']}';
    final prevItem = itemsOf(prev).firstWhere((m) => metricKey(m) == key);
    final label = labChangeLabel(prevItem, item);
    if (label == '两次参考范围不同' || judgeItem(item).needsReview) pending++;
    if (label == '增加' || label == '减少') changed++;
  }
  if (compared == 0) return '暂无更早的可比报告';
  final title =
      '本次 ${reportDateShort(current.data['date'])} · 上次 ${reportDateShort(prevDate)}';
  if (pending > 0) return '$title · $pending 项待核对';
  if (changed > 0) return '$title · $changed 项数值有变化';
  return '$title · 数值相同或仅列出原值';
}

/// 只列出至少有一次超出报告参考范围（或定性不是阴性）的项目。同名不同单位不会并到一张卡。
List<LabCard> labCompareCards(
  List<Record> docs,
  Set<String> dates, {
  bool onlyAbnormal = true,
  String? anchorDocId,
}) {
  Record? anchor;
  if (anchorDocId != null && anchorDocId.isNotEmpty) {
    anchor = docs.where((d) => d.id == anchorDocId).firstOrNull;
    if (anchor == null) return const [];
  }
  final labs =
      docs
          .where(
            (d) =>
                labCategories.contains(d.data['category']) &&
                !examDatePending(d.data) &&
                dates.contains('${d.data['date']}') &&
                (anchor == null ||
                    d.memberId == anchor.memberId &&
                        '${d.data['date']}'.compareTo('${anchor.data['date']}') <=
                            0),
          )
          .toList()
        ..sort(byDateTime);
  final groups = <String, List<MapEntry<Record, Json>>>{};
  final sample = <String, Json>{};
  for (final doc in labs) {
    for (final item in itemsOf(doc)) {
      final key = metricKey(item);
      groups.putIfAbsent(key, () => []).add(MapEntry(doc, item));
      sample[key] = item;
    }
  }
  final keys = sample.keys.toList()
    ..sort(
      (a, b) => metricOrder(sample[a]!).compareTo(metricOrder(sample[b]!)),
    );
  final cards = <LabCard>[];
  for (final key in keys) {
    final entries = groups[key]!;
    final points = <LabPoint>[];
    final trend = <TrendPoint>[];
    final raws = <Json>[];
    for (final entry in entries) {
      final item = entry.value;
      final date = '${entry.key.data['date']}';
      raws.add(item);
      points.add(
        LabPoint(
          date: date,
          value: '${item['value'] ?? ''}',
          mark: flagWord(item),
          number: numeric(item['value']),
          docId: entry.key.id,
          hospital: '${entry.key.data['hospital'] ?? ''}',
          reference: rangeText(item),
          printedFlag: printedLabFlag(item['flag']),
        ),
      );
      final value = numeric(item['value']);
      final parsed = DateTime.tryParse(date);
      if (value != null && parsed != null)
        trend.add(TrendPoint(parsed, value, abnormal(item)));
    }
    if (onlyAbnormal &&
        !points.any((p) => p.mark != '范围内' && p.mark != '待核对') &&
        !raws.any(itemNeedsReview)) {
      continue;
    }
    if (anchor != null && !points.any((p) => p.docId == anchor!.id)) continue;
    Json? earlierRaw;
    Json? laterRaw;
    if (anchor != null) {
      final laterIndex = points.lastIndexWhere((p) => p.docId == anchor!.id);
      if (laterIndex < 0) continue;
      laterRaw = raws[laterIndex];
      if (laterIndex > 0) earlierRaw = raws[laterIndex - 1];
      final keepPoints = <LabPoint>[
        if (laterIndex > 0) points[laterIndex - 1],
        points[laterIndex],
      ];
      points
        ..clear()
        ..addAll(keepPoints);
      final keepRaws = <Json>[
        if (laterIndex > 0) raws[laterIndex - 1],
        raws[laterIndex],
      ];
      raws
        ..clear()
        ..addAll(keepRaws);
    } else if (raws.length >= 2) {
      earlierRaw = raws[raws.length - 2];
      laterRaw = raws.last;
    }
    final comparable =
        earlierRaw != null &&
        laterRaw != null &&
        rangesComparable(earlierRaw, laterRaw) &&
        numeric(earlierRaw['value']) != null &&
        numeric(laterRaw['value']) != null;
    final change = earlierRaw != null && laterRaw != null
        ? labChangeLabel(earlierRaw, laterRaw)
        : '';
    final last = raws.last;
    final (lo, hi) = comparable ? boundsOf(last) : (null, null);
    cards.add(
      LabCard(
        keyId: key,
        name: metricName(last),
        unit: '${last['unit'] ?? ''}'.trim(),
        reference: comparable ? rangeText(last) : '',
        points: points,
        change: change,
        trend: comparable ? trend : const [],
        low: lo,
        high: hi,
        comparable: comparable || raws.length < 2,
        anchorDocId: anchor?.id ?? '',
      ),
    );
  }
  return cards;
}

bool hasPriorAbnormalLabs(List<Record> docs) => docs.any(
  (d) => labCategories.contains(d.data['category']) && docFlags(d).isNotEmpty,
);

/// 识别成功后可以顺手打开的对比。没有以前的记录时，影像仍可以打开这次记下的基线。
String? compareOffer(List<Record> docs, Json draft) {
  if (draft['support'] == 'unsupported') return null;
  if (draft['category'] == '影像') {
    return hasPriorImaging(docs, draft) ? 'imaging' : 'imaging_new';
  }
  if (labCategories.contains('${draft['category']}') &&
      hasPriorAbnormalLabs(docs) &&
      !examDatePending(draft))
    return 'labs';
  return null;
}
