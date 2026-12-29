import 'dart:convert';

import 'package:intl/intl.dart';

import 'lab_judge.dart';

typedef Json = Map<String, dynamic>;

String day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// 测试可替换当前时间。今天页和日程分组走 [appNow]。
DateTime Function() appNow = DateTime.now;

String newDay() => day(appNow());
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// b 减 a 相差的天数（yyyy-MM-dd），按 UTC 计算避免夏令时误差。
int? dayDiff(String a, String b) {
  final x = DateTime.tryParse('${a}T00:00:00Z');
  final y = DateTime.tryParse('${b}T00:00:00Z');
  if (x == null || y == null) return null;
  return y.difference(x).inDays;
}

/// 距今天几天（今天为 0，过去为负数）。
int? daysFromToday(dynamic date) => dayDiff(newDay(), '$date');

const _weekdays = '一二三四五六日';
String weekdayShort(DateTime d) => '周${_weekdays[d.weekday - 1]}';

/// 例如 “10月5日”。
String monthDay(dynamic date) {
  final d = DateTime.tryParse('$date');
  return d == null ? '$date' : '${d.month}月${d.day}日';
}

/// 例如 “10月5日 周一”。
String weekdayLabel(dynamic date) {
  final d = DateTime.tryParse('$date');
  if (d == null) return '$date';
  return '${d.month}月${d.day}日 ${weekdayShort(d)}';
}

/// 日程、提醒和编辑器统一使用 24 小时制。
String clockText(dynamic time) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch('${time ?? ''}');
  if (m == null || int.parse(m[1]!) > 23 || int.parse(m[2]!) > 59) return '';
  return "${m[1]!.padLeft(2, '0')}:${m[2]}";
}

String daysText(int n) => n == 0
    ? '今天'
    : n == 1
    ? '明天'
    : n == 2
    ? '后天'
    : '$n 天后';

String mmss(num seconds) {
  final s = seconds.round();
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

const quotes = [
  '吸一口气，再慢慢吐出来。',
  '这一刻，肩膀可以松一松。',
  '阳光正好，停一下也好。',
  '慢慢走几步，心会跟着稳下来。',
  '允许今天就这样，刚刚好。',
  '把注意力轻轻放回呼吸。',
  '喝一杯温水，让心里安静一点。',
  '笑一下，气息会跟着轻一点。',
  '窗外有风，心里也可以开阔一点。',
  '此刻不必赶，站在这里就好。',
  '给自己留一小段安静。',
  '今天的光，也照得到你。',
  '心里有一点空处，日子就宽一些。',
  '轻轻对自己说一声，谢谢。',
];

int quoteIndex(DateTime now, int offset) {
  final days =
      DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/
      86400000;
  return (days + offset) % quotes.length;
}

// ───────────────────────── 记录 ─────────────────────────

/// 数据库写入请求超时且无法确认提交结果时使用。
/// 调用方必须保留已上传的原件，避免删除一条可能已经存在的记录所引用的文件。
class RecordSaveOutcomeUnknown implements Exception {
  const RecordSaveOutcomeUnknown(this.recordId);
  final String recordId;
}

/// 上传请求结果不确定，且客户端无法确认/完成回滚时携带对象路径。
class UploadCleanupPending implements Exception {
  const UploadCleanupPending(this.path, this.uploadError, this.cleanupError);
  final String path;
  final Object uploadError;
  final Object cleanupError;
}

class Record {
  Record(
    this.id,
    this.kind,
    this.data,
    this.revision, [
    this.memberId = '',
    this.updatedAt,
  ]);
  factory Record.fromJson(Json j) => Record(
    j['id'] as String,
    j['kind'] as String,
    Map<String, dynamic>.from(j['data'] as Map),
    (j['revision'] as num).toInt(),
    '${j['member_id'] ?? ''}',
    DateTime.tryParse('${j['updated_at'] ?? ''}')?.toUtc(),
  );
  final String id, kind;
  final Json data;
  final int revision;

  /// 这条记录属于哪位家人。
  final String memberId;

  /// 服务器上的更新时间。增量同步用它做游标。
  final DateTime? updatedAt;
}

String _dt(Record r) => '${r.data['date'] ?? ''}${r.data['time'] ?? ''}';
int byDateTime(Record a, Record b) => _dt(a).compareTo(_dt(b));

// ───────────────────────── 日程 ─────────────────────────

const scheduleTypes = ['就诊', '检查', '治疗', '用药', '其他'];
const reminderTypes = [...scheduleTypes, '复查', '入院', '抽血', '吃药'];

/// 旧版类别只在读取时归类，保留历史记录原文。
const _legacyTreatment = '\u590d\u5065';
String scheduleTypeOf(Object? raw) => switch (raw) {
  '复查' || '就诊' => '就诊',
  '吃药' || '用药' => '用药',
  _legacyTreatment || '治疗' => '治疗',
  '入院' || '其他' => '其他',
  _ => '检查',
};
String agendaTitle(Record r) {
  final t = '${r.data['title'] ?? ''}'.trim();
  return t.isEmpty
      ? scheduleTypeOf(r.data['type'])
      : t.replaceAll(_legacyTreatment, '治疗');
}

/// 把 “9:05” 收成 “09:05”。认不出就用早上 9 点。
String normalizeClock(String raw) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
  if (match == null) return '09:00';
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return '09:00';
  return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

String durationLabel(int minutes) {
  if (minutes <= 0) return '';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (hours == 0) return '$minutes分钟';
  if (rest == 0) return '$hours小时';
  return '$hours小时$rest分钟';
}

/// 一种药在某个时间点吃的量。剂量和片数都可以空着，旧日程没有这两项。
class MedDose {
  const MedDose(this.name, {this.dose = '', this.count});
  final String name;

  /// 每片剂量，照用户写的留着。空字符串表示没写。
  final String dose;

  /// 这一次吃几片。空着表示没写，不用 0 代替。
  final int? count;

  bool get hasDetail => dose.isNotEmpty || count != null;
}

/// 一个时间点上一起吃的药。
class MedSlot {
  const MedSlot(this.time, [this.meds = const []]);
  final String time;
  final List<MedDose> meds;

  int get hour => int.tryParse(normalizeClock(time).split(':').first) ?? 9;
  int get minute {
    final parts = normalizeClock(time).split(':');
    return parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  }
}

/// 片数只认 1 到 99 的整数。写不清就不记，避免编出一个数。
int? tabletCountOf(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    if (raw % 1 != 0) return null;
    final n = raw.toInt();
    if (n < 1 || n > 99) return null;
    return n;
  }
  final text = '$raw'.trim();
  if (!RegExp(r'^\d{1,2}$').hasMatch(text)) return null;
  final n = int.parse(text);
  if (n < 1 || n > 99) return null;
  return n;
}

/// 每片剂量只去掉多余空白，不改写法。太长的截到能放进一行。
String cleanDose(String raw) {
  final text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (text.runes.length <= 24) return text;
  return String.fromCharCodes(text.runes.take(24));
}

MedDose? medDoseOf(Object? raw) {
  if (raw is String) {
    final name = raw.trim();
    return name.isEmpty ? null : MedDose(name);
  }
  if (raw is Map) {
    final name = '${raw['name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    return MedDose(
      name,
      dose: cleanDose('${raw['dose'] ?? ''}'),
      count: tabletCountOf(raw['count']),
    );
  }
  return null;
}

class _MergedDose {
  String dose = '';
  var doseConflict = false;
  int? count;
  var missingCount = false;

  void add(MedDose med) {
    if (med.dose.isNotEmpty) {
      if (dose.isEmpty) {
        dose = med.dose;
      } else if (dose != med.dose) {
        doseConflict = true;
      }
    }
    if (med.count == null) {
      missingCount = true;
    } else {
      count = (count ?? 0) + med.count!;
    }
  }

  MedDose finish(String name) => MedDose(
    name,
    dose: doseConflict ? '' : dose,
    count: missingCount ? null : count,
  );
}

/// 同一时间并到一组，按时间从早到晚。空药名丢掉。
/// 同一时间的同名药并成一条：片数相加；剂量不一致时不保留一个剂量。
List<MedSlot> normalizedMedSlots(List<MedSlot> slots) {
  final grouped = <String, Map<String, _MergedDose>>{};
  final order = <String, List<String>>{};
  for (final slot in slots) {
    final time = normalizeClock(slot.time);
    final meds = grouped.putIfAbsent(time, () => {});
    final names = order.putIfAbsent(time, () => []);
    for (final raw in slot.meds) {
      final name = raw.name.trim();
      if (name.isEmpty) continue;
      final med = MedDose(name, dose: cleanDose(raw.dose), count: raw.count);
      meds
          .putIfAbsent(name, () {
            names.add(name);
            return _MergedDose();
          })
          .add(med);
    }
  }
  final times = grouped.keys.toList()..sort();
  return [
    for (final time in times)
      if (order[time]!.isNotEmpty)
        MedSlot(time, [
          for (final name in order[time]!) grouped[time]![name]!.finish(name),
        ]),
  ];
}

List<MedSlot> medSlotsOf(Object? raw) {
  if (raw is! List) return const [];
  final slots = <MedSlot>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final medsRaw = item['meds'];
    final meds = <MedDose>[];
    if (medsRaw is List) {
      for (final med in medsRaw) {
        final dose = medDoseOf(med);
        if (dose != null) meds.add(dose);
      }
    }
    if (meds.isEmpty) continue;
    slots.add(MedSlot('${item['time'] ?? ''}', meds));
  }
  return normalizedMedSlots(slots);
}

/// 药名不超过三种时都写上，再多就写下前两种。
String medicationTitle(List<MedSlot> slots) {
  final names = <String>[];
  for (final slot in normalizedMedSlots(slots)) {
    for (final med in slot.meds) {
      if (!names.contains(med.name)) names.add(med.name);
    }
  }
  if (names.isEmpty) return '用药';
  if (names.length <= 3) return names.join('、');
  return '${names[0]}、${names[1]}等';
}

Object _medJson(MedDose med) {
  if (!med.hasDetail) return med.name;
  return {
    'name': med.name,
    if (med.dose.isNotEmpty) 'dose': med.dose,
    if (med.count != null) 'count': med.count,
  };
}

/// 一条日程在这一天要响的时刻。用药有多组时间时，每一组各响一次。
List<DateTime> scheduleMoments(Record reminder) {
  final date = DateTime.tryParse('${reminder.data['date']}');
  if (date == null) return const [];
  final slots = medSlotsOf(reminder.data['slots']);
  if (slots.isNotEmpty) {
    return [
      for (final slot in slots)
        DateTime(date.year, date.month, date.day, slot.hour, slot.minute),
    ];
  }
  final at = reminderDate(reminder);
  return at == null ? const [] : [at];
}

DateTime? _nextOpenMoment(Record reminder, DateTime now) {
  final slots = medSlotsOf(reminder.data['slots']);
  final moments = scheduleMoments(reminder);
  DateTime? next;
  for (var i = 0; i < moments.length; i++) {
    if (slots.length > 1 && slotDone(reminder, slotIdOf(reminder, slots[i]))) {
      continue;
    }
    final moment = moments[i];
    if (!moment.isAfter(now)) continue;
    if (next == null || moment.isBefore(next)) next = moment;
  }
  return next;
}

/// 其他类日程可以存下来的样子。日期不存，下次用的时候另选。
class ScheduleTemplate {
  const ScheduleTemplate({
    required this.id,
    required this.name,
    this.title = '',
    this.place = '',
    this.note = '',
    this.time = '09:00',
    this.repeat = false,
    this.everyDays = 7,
    this.count = 8,
  });

  final String id, name, title, place, note, time;
  final bool repeat;
  final int everyDays, count;

  Json toJson() => {
    'id': id,
    'name': name,
    'title': title,
    'place': place,
    'note': note,
    'time': time,
    'repeat': repeat,
    'everyDays': everyDays,
    'count': count,
  };

  factory ScheduleTemplate.fromJson(Json json) => ScheduleTemplate(
    id: '${json['id'] ?? ''}'.trim(),
    name: '${json['name'] ?? ''}'.trim(),
    title: '${json['title'] ?? ''}'.trim(),
    place: '${json['place'] ?? ''}'.trim(),
    note: '${json['note'] ?? ''}'.trim(),
    time: normalizeClock('${json['time'] ?? ''}'),
    repeat: json['repeat'] == true,
    everyDays: _boundedInt(json['everyDays'], 1, 60, 7),
    count: _boundedInt(json['count'], 1, 24, 8),
  );
}

int _boundedInt(Object? raw, int min, int max, int fallback) {
  final value = raw is num ? raw.toInt() : int.tryParse('$raw');
  if (value == null) return fallback;
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

List<ScheduleTemplate> decodeScheduleTemplates(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final items = <ScheduleTemplate>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final template = ScheduleTemplate.fromJson(
        Map<String, dynamic>.from(item),
      );
      if (template.id.isEmpty || template.name.isEmpty) continue;
      items.add(template);
    }
    return items;
  } catch (_) {
    return const [];
  }
}

String encodeScheduleTemplates(List<ScheduleTemplate> items) =>
    jsonEncode([for (final item in items.take(30)) item.toJson()]);

/// 加日程表单收成一条记录之前的内容。
class ScheduleInput {
  const ScheduleInput({
    required this.type,
    required this.date,
    this.time = '09:00',
    this.remark = '',
    this.name = '',
    this.place = '',
    this.observation = '',
    this.minutes = 0,
    this.slots = const [],
    this.repeat = false,
    this.everyDays = 7,
    this.count = 8,
  });

  final String type, date, time, remark, name, place, observation;
  final int minutes, everyDays, count;
  final bool repeat;
  final List<MedSlot> slots;
}

String? scheduleError(ScheduleInput input) {
  final type = scheduleTypes.contains(input.type)
      ? input.type
      : scheduleTypeOf(input.type);
  if (type == '用药' && normalizedMedSlots(input.slots).isEmpty) return '请写上药名';
  if (type == '其他' && input.name.trim().isEmpty) return '请写上名称';
  if (input.date.trim().isEmpty) return '请确认提醒时间';
  if (input.repeat &&
      (input.everyDays < 1 || input.count < 1 || input.count > 24)) {
    return '请填好间隔天数（大于 0）和次数（1 到 24）';
  }
  return null;
}

/// 单条日程的数据。重复时的每一次由 [scheduleCopies] 再排开。
Json schedulePayload(ScheduleInput input, [Json previous = const {}]) {
  final type = scheduleTypes.contains(input.type)
      ? input.type
      : scheduleTypeOf(input.type);
  final slots = type == '用药'
      ? normalizedMedSlots(input.slots)
      : const <MedSlot>[];
  final remark = input.remark.trim();
  final name = input.name.trim();
  final place = input.place.trim();
  final observation = input.observation.trim();
  final title = switch (type) {
    '用药' => medicationTitle(slots),
    '就诊' || '治疗' => name.isEmpty ? type : name,
    '检查' => remark.isEmpty ? '检查' : remark,
    _ => name.isEmpty ? '其他' : name,
  };
  final note = switch (type) {
    '治疗' => observation.isEmpty ? remark : observation,
    '检查' => '',
    _ => remark,
  };
  final data =
      <String, dynamic>{
          ...previous,
          'type': type,
          'title': title,
          'date': input.date,
          'time': slots.isNotEmpty
              ? slots.first.time
              : (input.time.trim().isEmpty && previous['from_note'] == true
                    ? ''
                    : normalizeClock(input.time)),
          'note': note,
          'done': previous['done'] == true,
        }
        ..remove('slots')
        ..remove('place')
        ..remove('minutes');
  if (slots.isNotEmpty) {
    final previousSlots = previous['slots'];
    data['slots'] = [
      for (var i = 0; i < slots.length; i++)
        {
          'time': slots[i].time,
          'slotId': _keptSlotId(previousSlots, slots[i].time, i),
          'meds': [for (final med in slots[i].meds) _medJson(med)],
        },
    ];
  }
  if (place.isNotEmpty && (type == '治疗' || type == '就诊' || type == '其他'))
    data['place'] = place;
  if (type == '治疗' && input.minutes > 0) data['minutes'] = input.minutes;
  return data;
}

String _keptSlotId(Object? previousSlots, String time, int index) {
  if (previousSlots is List) {
    for (final item in previousSlots) {
      if (item is Map && '${item['time']}' == time) {
        final id = '${item['slotId'] ?? ''}'.trim();
        if (id.isNotEmpty) return id;
      }
    }
  }
  return 'slot-$time';
}

String scheduleCourseName(Json data) {
  if (data['type'] == '治疗') {
    final place = '${data['place'] ?? ''}'.trim();
    return place.isEmpty ? '治疗' : place;
  }
  final title = '${data['title'] ?? ''}'.trim();
  if (title.isNotEmpty) return title;
  final type = '${data['type'] ?? ''}'.trim();
  return type.isEmpty ? '日程' : type;
}

/// 不重复时只有一条。重复时按间隔排出每一次，并记上同一个疗程名。
List<Json> scheduleCopies(ScheduleInput input, [Json previous = const {}]) {
  final data = schedulePayload(input, previous);
  if (!input.repeat) return [data];
  final dates = batchDates(
    DateTime.parse(input.date),
    input.everyDays,
    input.count,
  );
  final course = scheduleCourseName(data);
  return [
    for (var i = 0; i < dates.length; i++)
      {
        ...data,
        'course': course,
        'date': day(dates[i]),
        'title': dates.length > 1
            ? '${data['title']}（第${i + 1}次）'
            : data['title'],
      },
  ];
}

DateTime? reminderDate(Record r) {
  final raw = '${r.data['time'] ?? ''}'.trim();
  if (raw.isEmpty && r.data['from_note'] == true) return null;
  final t = raw.isEmpty ? '09:00' : raw;
  return DateTime.tryParse('${r.data['date']}T$t:00');
}

List<DateTime> batchDates(DateTime start, int every, int count) {
  if (every < 1 || count < 1 || count > 24)
    throw ArgumentError('间隔须为正数，次数为 1–24');
  return List.generate(
    count,
    (i) => DateTime(start.year, start.month, start.day + every * i),
  );
}

bool isDone(Record r) {
  if (r.data['legacy_done'] == true) return true;
  final slots = medSlotsOf(r.data['slots']);
  if (slots.length > 1) {
    return slots.every((slot) => slotDone(r, slotIdOf(r, slot)));
  }
  return r.data['done'] == true;
}

/// 日程约定时刻是否已经到了。没有日期时不算已过。
bool reminderTimePassed(Record r, [DateTime? now]) {
  final at = reminderDate(r);
  if (at == null) {
    final days = dayDiff(day(now ?? appNow()), '${r.data['date']}');
    return days != null && days < 0;
  }
  return !at.isAfter(now ?? appNow());
}

/// 今天页分组：只有日期已经早于今天，才进入「过往和已完成」。
/// 还没到的日子即使已经勾选，也仍留在今天或近期，勾选状态保持不变。
bool reminderIsPastDay(Record r, [DateTime? now]) {
  final days = dayDiff(day(now ?? appNow()), '${r.data['date']}');
  return days != null && days < 0;
}

String slotIdOf(Record r, MedSlot slot) {
  final raw = r.data['slots'];
  if (raw is List) {
    for (final item in raw) {
      if (item is Map && '${item['time']}' == slot.time) {
        final id = '${item['slotId'] ?? ''}'.trim();
        if (id.isNotEmpty) return id;
      }
    }
  }
  return slot.time;
}

bool slotDone(Record r, String slotId) {
  if (r.data['legacy_done'] == true ||
      (r.data['done'] == true && r.data['slot_done'] == null)) {
    return true;
  }
  final map = r.data['slot_done'];
  if (map is Map && map[slotId] == true) return true;
  return false;
}

int slotDoneCount(Record r) {
  final slots = medSlotsOf(r.data['slots']);
  if (slots.length <= 1) return isDone(r) ? 1 : 0;
  return slots.where((s) => slotDone(r, slotIdOf(r, s))).length;
}

/// 今天及以后、还没做完的，按时间从近到远。
List<Record> upcoming(List<Record> reminders) =>
    reminders
        .where((r) => !isDone(r) && (daysFromToday(r.data['date']) ?? -1) >= 0)
        .toList()
      ..sort(byDateTime);

/// 首页“下一次”指向尚未完成的时段。
String nextOpenClock(Record r, [DateTime? now]) {
  final slots = medSlotsOf(r.data['slots']);
  if (slots.length <= 1) return '${r.data['time'] ?? ''}';
  final at = now ?? DateTime.now();
  final date = DateTime.tryParse('${r.data['date']}');
  if (date == null) return slots.first.time;
  for (final slot in slots) {
    if (slotDone(r, slotIdOf(r, slot))) continue;
    final moment = DateTime(
      date.year,
      date.month,
      date.day,
      slot.hour,
      slot.minute,
    );
    if (moment.isAfter(at) || day(date) == day(at)) return slot.time;
  }
  return slots.last.time;
}

/// 就诊页上的一行药。来自日程时 [reminder] 指向那条日程，手写的留在 [manual]。
class VisitMedicine {
  const VisitMedicine({required this.text, this.manual, this.reminder});
  final String text;
  final Record? manual;
  final Record? reminder;
  bool get fromSchedule => reminder != null;
}

class _DayMed {
  String dose = '';
  var doseConflict = false;
  var count = 0;
  var countComplete = true;
  var seen = false;

  void add(MedDose med) {
    seen = true;
    if (med.dose.isNotEmpty) {
      if (dose.isEmpty) {
        dose = med.dose;
      } else if (dose != med.dose) {
        doseConflict = true;
      }
    }
    if (med.count == null) {
      countComplete = false;
    } else {
      count += med.count!;
    }
  }

  String get shownDose => !seen || doseConflict || dose.isEmpty ? '' : dose;

  /// 剂量互相矛盾时，片数也不能收成一个「每天」。
  int? get perDay =>
      seen && countComplete && count > 0 && !doseConflict ? count : null;
}

List<MedDose> _legacyMeds(Record reminder) {
  var title = '${reminder.data['title'] ?? ''}'.trim();
  title = title.replaceFirst(RegExp(r'（第\d+次）$'), '').trim();
  if (title.isEmpty || title == '用药' || title == '吃药') return const [];
  final body = title.endsWith('等')
      ? title.substring(0, title.length - 1)
      : title;
  return [
    for (final part in body.split('、'))
      if (part.trim().isNotEmpty) MedDose(part.trim()),
  ];
}

/// 哪一种药、每片多少、这一天一共几片。算不清就不写数字。
String medicineLine(String name, {String dose = '', int? perDay}) {
  final parts = <String>[name];
  if (dose.isNotEmpty) parts.add('每片 $dose');
  if (perDay != null) parts.add('每天 $perDay 片');
  return parts.join('，');
}

/// 用药日程只作为待核对候选，不能直接当成正在服用。
bool _activeMedSchedule(Record reminder) {
  if (reminder.kind != 'reminder') return false;
  return scheduleTypeOf(reminder.data['type']) == '用药';
}

bool medConfirmedActive(Record med) =>
    med.kind == 'med' && med.data['status'] == 'active';

bool medStopped(Record med) =>
    med.kind == 'med' && med.data['status'] == 'stopped';

bool medNotStarted(Record med) =>
    med.kind == 'med' && med.data['status'] == 'not_started';

bool medNeedsReview(Record med) =>
    med.kind == 'med' &&
    '${med.data['text'] ?? ''}'.trim().isNotEmpty &&
    med.data['status'] != 'active' &&
    med.data['status'] != 'stopped' &&
    med.data['status'] != 'not_started';

/// 还在用的用药日程，按药名收成就诊页的一行。
/// 同一天多个时间点的片数相加；重复的每一天不累加。各天不一致时不编一个每天片数。
List<VisitMedicine> scheduledVisitMedicines(List<Record> reminders) {
  final active = reminders.where(_activeMedSchedule).toList()..sort(byDateTime);
  final byDate = <String, List<MedDose>>{};
  final reminderFor = <String, Record>{};
  final nameOrder = <String>[];
  for (final reminder in active) {
    final date = '${reminder.data['date']}';
    final slots = medSlotsOf(reminder.data['slots']);
    final meds = slots.isEmpty
        ? _legacyMeds(reminder)
        : [for (final slot in slots) ...slot.meds];
    if (meds.isEmpty) continue;
    byDate.putIfAbsent(date, () => []).addAll(meds);
    for (final med in meds) {
      if (!nameOrder.contains(med.name)) nameOrder.add(med.name);
      reminderFor.putIfAbsent(med.name, () => reminder);
    }
  }
  final out = <VisitMedicine>[];
  for (final name in nameOrder) {
    final doses = <String>[];
    final counts = <int?>[];
    var unclearDose = false;
    for (final meds in byDate.values) {
      final day = _DayMed();
      for (final med in meds) {
        if (med.name == name) day.add(med);
      }
      if (!day.seen) continue;
      if (day.doseConflict) unclearDose = true;
      doses.add(day.shownDose);
      counts.add(day.perDay);
    }
    if (doses.isEmpty) continue;
    final knownDoses = doses.where((d) => d.isNotEmpty).toSet();
    final dose = unclearDose || knownDoses.length != 1 ? '' : knownDoses.single;
    final agreed =
        counts.isNotEmpty &&
        counts.every((n) => n != null && n == counts.first);
    out.add(
      VisitMedicine(
        text: medicineLine(
          name,
          dose: dose,
          perDay: agreed ? counts.first : null,
        ),
        reminder: reminderFor[name],
      ),
    );
  }
  return out;
}

String _foldMed(String raw) => raw.toLowerCase().replaceAll(RegExp(r'\s'), '');

/// 手写说明与日程药名冲突时保留双方，不再按包含关系静默去掉。
bool manualRepeatsScheduledMed(String manual, String name) {
  final text = _foldMed(manual);
  final med = _foldMed(name);
  if (text.isEmpty || med.isEmpty) return false;
  return text == med;
}

bool medicineTextsConflict(String a, String b) {
  final left = _foldMed(a);
  final right = _foldMed(b);
  if (left.isEmpty || right.isEmpty) return false;
  if (left == right) return false;
  return left.contains(right) || right.contains(left);
}

/// 日程里的药作为待核对候选。手写说明一律保留。
List<VisitMedicine> visitMedicines({
  required List<Record> reminders,
  required List<Record> meds,
}) {
  final scheduled = scheduledVisitMedicines(reminders);
  return [
    ...scheduled,
    for (final med in meds)
      if (medNeedsReview(med) ||
          (medConfirmedActive(med) &&
              '${med.data['text'] ?? ''}'.trim().isNotEmpty))
        VisitMedicine(text: '${med.data['text']}'.trim(), manual: med),
  ];
}

String medicineNameOf(String text) {
  final cut = text.split('，').first.trim();
  return cut.isEmpty ? text.trim() : cut;
}

String medSourceName(Record med) {
  final named = '${med.data['source_name'] ?? ''}'.trim();
  if (named.isNotEmpty) return named;
  return medicineNameOf('${med.data['text'] ?? ''}');
}

Record? medLinkedToSource(
  String sourceId,
  List<Record> meds, {
  required String medicineName,
}) {
  final id = sourceId.trim();
  final name = medicineName.trim();
  if (id.isEmpty || name.isEmpty) return null;
  return meds
      .where(
        (m) =>
            m.kind == 'med' &&
            '${m.data['source_id'] ?? ''}' == id &&
            medSourceName(m) == name,
      )
      .firstOrNull;
}

/// 日程里的某一种药如果已经核对过，就跟那条 med 记录的状态走。方案变了则回到待核对。
String linkedScheduleMedStatus(
  Record reminder,
  List<Record> meds,
  List<Record> reminders, {
  required String medicineText,
}) {
  final linked = medLinkedToSource(
    reminder.id,
    meds,
    medicineName: medicineNameOf(medicineText),
  );
  if (linked == null) return 'pending';
  if (medRegimenChanged(linked, reminders)) return 'pending';
  final status = '${linked.data['status'] ?? ''}';
  if (status == 'active' || status == 'stopped' || status == 'not_started') {
    return status;
  }
  return 'pending';
}

List<VisitMedicine> pendingScheduleMedicines({
  required List<Record> reminders,
  required List<Record> meds,
}) => [
  for (final medicine in scheduledVisitMedicines(reminders))
    if (medicine.reminder != null &&
        linkedScheduleMedStatus(
              medicine.reminder!,
              meds,
              reminders,
              medicineText: medicine.text,
            ) ==
            'pending')
      VisitMedicine(
        text: medicine.text,
        reminder: medicine.reminder,
        manual: medLinkedToSource(
          medicine.reminder!.id,
          meds,
          medicineName: medicineNameOf(medicine.text),
        ),
      ),
];

List<VisitMedicine> stoppedVisitMedicines(
  List<Record> meds, {
  List<Record> reminders = const [],
}) => [
  for (final med in meds)
    if (medStopped(med) &&
        '${med.data['text'] ?? ''}'.trim().isNotEmpty &&
        !medRegimenChanged(med, reminders))
      VisitMedicine(text: '${med.data['text']}'.trim(), manual: med),
];

List<VisitMedicine> notStartedVisitMedicines(
  List<Record> meds, {
  List<Record> reminders = const [],
}) => [
  for (final med in meds)
    if (medNotStarted(med) &&
        '${med.data['text'] ?? ''}'.trim().isNotEmpty &&
        !medRegimenChanged(med, reminders))
      VisitMedicine(text: '${med.data['text']}'.trim(), manual: med),
];

/// 医生页只展示已经确认在用的药。
List<VisitMedicine> confirmedVisitMedicines(
  List<Record> meds, {
  List<Record> reminders = const [],
}) => [
  for (final med in meds)
    if (medConfirmedActive(med) &&
        '${med.data['text'] ?? ''}'.trim().isNotEmpty &&
        !medRegimenChanged(med, reminders))
      VisitMedicine(text: '${med.data['text']}'.trim(), manual: med),
];

bool medRegimenChanged(Record med, List<Record> reminders) {
  final sourceId = '${med.data['source_id'] ?? ''}'.trim();
  if (sourceId.isEmpty) return false;
  final source = reminders.where((r) => r.id == sourceId).firstOrNull;
  if (source == null) return false;
  final name = medSourceName(med);
  final current = scheduledVisitMedicines([
    source,
  ]).where((line) => medicineNameOf(line.text) == name).firstOrNull;
  if (current == null) return true;
  final previous = '${med.data['text'] ?? ''}'.trim();
  return previous.isNotEmpty && previous != current.text;
}

/// 「今天」主卡片。优先级见 [todayCardFor]。
enum TodayCard { nextUp, firstReport, latestReport, unchanged }

/// 未完成、并且落在「今天 0 点」到「现在起 48 小时」之间。
/// 今天已经过去的时刻仍算下一件事；昨天及更早不算。
bool reminderWithin48Hours(Record reminder, DateTime now) {
  if (isDone(reminder)) return false;
  final at = reminderDate(reminder);
  if (at == null) return false;
  final startOfToday = DateTime(now.year, now.month, now.day);
  final until = now.add(const Duration(hours: 48));
  return !at.isBefore(startOfToday) && !at.isAfter(until);
}

/// 检查、复查，以及标题里写了门诊、复诊的，才提前提醒准备就诊包。
/// 用药、治疗、旧的抽血记录仍只在到点提醒。
bool isClinicVisit(Record reminder) {
  if (reminder.kind != 'reminder' || isDone(reminder)) return false;
  final type = '${reminder.data['type'] ?? ''}';
  if (type == '就诊' || type == '复查' || type == '检查') return true;
  return RegExp('门诊|复诊').hasMatch('${reminder.data['title'] ?? ''}');
}

/// 本机要响的一条通知。payload 以 `prep:` 开头时打开就诊包。
class LocalNotice {
  const LocalNotice({
    required this.when,
    required this.title,
    required this.body,
    required this.payload,
  });
  final DateTime when;
  final String title, body, payload;
}

const maxOriginalBytes = 20 * 1024 * 1024;

/// 把字节数说成 “1.2 MB” 这样。
String byteSize(int bytes) {
  var n = bytes;
  if (n < 0) n = 0;
  const kb = 1024, mb = 1024 * 1024, gb = 1024 * 1024 * 1024;
  if (n >= gb) {
    final v = n / gb;
    return '${v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} GB';
  }
  if (n >= mb) {
    final v = n / mb;
    return '${v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} MB';
  }
  if (n >= kb) return '${(n / kb).round()} KB';
  return '$n B';
}

/// 上传前的空间说明。返回 null 表示这份大小放得下。
String? uploadSpaceBlock({
  required int incomingBytes,
  required int usedBytes,
  required int limitBytes,
  int? phoneFreeBytes,
  int largestFileBytes = 0,
  int maxFileBytes = maxOriginalBytes,
}) {
  if (largestFileBytes > maxFileBytes) {
    return '单个文件不能超过 ${byteSize(maxFileBytes)}。这份大约 ${byteSize(largestFileBytes)}。请换成小一点的文件，或删掉几页。';
  }
  final remaining = limitBytes - usedBytes;
  final left = remaining < 0 ? 0 : remaining;
  if (incomingBytes > left) {
    return '云端原件还剩 ${byteSize(left)}（一共 ${byteSize(limitBytes)}）。这份大约 ${byteSize(incomingBytes)}，放不下。可以删掉不需要的原件，或换成小一点的文件。';
  }
  if (phoneFreeBytes != null && incomingBytes > phoneFreeBytes) {
    return '手机还剩大约 ${byteSize(phoneFreeBytes)}，这份大约 ${byteSize(incomingBytes)}，空间不够。请先清出一点空间，或换成小一点的文件。';
  }
  return null;
}

/// 就诊类日程额外在 3 天前、1 天前的早上 9 点提醒准备。到点的日程提醒仍保留。
/// 锁屏文案不写具体病名。最多 [limit] 条，先排更近的。
List<LocalNotice> localNotices(
  List<Record> reminders,
  DateTime now, {
  int limit = 60,
}) {
  final upcoming =
      reminders
          .where((r) => !isDone(r) && _nextOpenMoment(r, now) != null)
          .toList()
        ..sort(
          (a, b) =>
              _nextOpenMoment(a, now)!.compareTo(_nextOpenMoment(b, now)!),
        );
  final all = <LocalNotice>[];
  for (final r in upcoming) {
    final at = reminderDate(r);
    if (at == null || !isClinicVisit(r)) continue;
    final title = '如常 · 就诊准备';
    all.add(
      LocalNotice(
        when: DateTime(at.year, at.month, at.day - 3, 9),
        title: title,
        body: '还有 3 天要去看病。先打开就诊包，把要带的报告放好。',
        payload: 'prep:${r.id}',
      ),
    );
    all.add(
      LocalNotice(
        when: DateTime(at.year, at.month, at.day - 1, 9),
        title: title,
        body: '明天要去看病。打开就诊包，核对要带的报告。',
        payload: 'prep:${r.id}',
      ),
    );
  }
  for (final r in upcoming) {
    final clinic = isClinicVisit(r);
    final slots = medSlotsOf(r.data['slots']);
    final moments = scheduleMoments(r);
    for (var i = 0; i < moments.length; i++) {
      final at = moments[i];
      if (!at.isAfter(now)) continue;
      if (slots.length > 1 && slotDone(r, slotIdOf(r, slots[i]))) continue;
      all.add(
        LocalNotice(
          when: at,
          title: clinic ? '如常 · 就诊准备' : '如常 · 日程提醒',
          body: clinic ? '你有一项安排，打开就诊包查看。' : '你有一项安排，请打开 App 查看',
          payload: clinic ? 'prep:${r.id}' : r.id,
        ),
      );
    }
  }
  final future = all.where((n) => n.when.isAfter(now)).toList()
    ..sort((a, b) => a.when.compareTo(b.when));
  if (future.length <= limit) return future;
  return future.sublist(0, limit);
}

const monthlyYuan = 12;
const yearlyYuan = 98;

/// 12×12−98。
int get yearlySavingsYuan => monthlyYuan * 12 - yearlyYuan;

String yearlySavingsLine() => '比按月付一年省 ¥$yearlySavingsYuan';

/// 礼品卡上的固定一行。收礼人名字只留在「送给谁」里，不写进这句话。
String giftCardDedication(String to) {
  return '这份心意送给你';
}

/// 礼品卡分享文案。第一行用 [giftCardDedication]。
String giftCardShareText({
  required String to,
  required String message,
  required String code,
}) {
  final note = message.trim();
  final hello = note.isEmpty ? '' : '$note\n';
  return '${giftCardDedication(to)}\n$hello如常家庭版，一年。下载 App 后，在“设置 → 家庭版 → 兑换码”里输入：$code';
}

/// 当前家人的主卡片，按这个顺序决定：
/// 1. 48 小时内有未完成的日程：下一件事（原来的卡片）。
/// 2. 还没有报告：先拍第一份。
/// 3. 有报告、但一份日程都没有：最近一份报告。
/// 4. 其余：保持原来的今天页。
TodayCard todayCardFor({
  required List<Record> reminders,
  required List<Record> docs,
  required DateTime now,
}) {
  final next = upcoming(reminders).firstOrNull;
  if (next != null && reminderWithin48Hours(next, now)) return TodayCard.nextUp;
  if (docs.isEmpty) return TodayCard.firstReport;
  if (reminders.isEmpty) return TodayCard.latestReport;
  return TodayCard.unchanged;
}

/// 日期已过、还没勾的。
List<Record> overdue(List<Record> reminders) =>
    reminders
        .where((r) => !isDone(r) && (daysFromToday(r.data['date']) ?? 0) < 0)
        .toList()
      ..sort(byDateTime);

/// 疗程：日程里设了“疗程名称”的那些，按名称分组、按时间排好。比如康复理疗、透析、化疗。
Map<String, List<Record>> courseGroups(List<Record> reminders) {
  final g = <String, List<Record>>{};
  for (final r in reminders) {
    final c = '${r.data['course'] ?? ''}'.trim();
    if (c.isNotEmpty) g.putIfAbsent(c, () => []).add(r);
  }
  for (final l in g.values) {
    l.sort(byDateTime);
  }
  return g;
}

/// 疗程里的一次只有本人或授权人明确确认才算已做。过期未勾是待确认。
bool courseDone(Record r) => isDone(r) || r.data['outcome'] == 'done';

bool courseMissed(Record r) => r.data['outcome'] == 'missed';

bool coursePending(Record r) =>
    !courseDone(r) &&
    !courseMissed(r) &&
    (daysFromToday(r.data['date']) ?? 0) < 0;

int coursePendingCount(List<Record> items) => items.where(coursePending).length;

int courseUpcomingCount(List<Record> items) => items
    .where(
      (r) =>
          !courseDone(r) &&
          !courseMissed(r) &&
          (daysFromToday(r.data['date']) ?? 0) >= 0,
    )
    .length;

Record? nextVisit(List<Record> reminders) => upcoming(reminders)
    .where(
      (r) =>
          r.data['type'] == '复查' ||
          r.data['type'] == '就诊' ||
          RegExp('门诊|复诊').hasMatch('${r.data['title'] ?? ''}'),
    )
    .firstOrNull;

/// 看病笔记里的待办，日程里是否已经有了。
Record? findReminder(Json todo, List<Record> reminders) {
  final id = '${todo['reminder_id'] ?? ''}';
  if (id.isNotEmpty) {
    final r = reminders.where((x) => x.id == id).firstOrNull;
    if (r != null) return r;
  }
  final date = '${todo['date'] ?? ''}', key = '${todo['key'] ?? ''}';
  if (date.isEmpty || key.isEmpty) return null;
  return reminders
      .where(
        (r) =>
            r.data['date'] == date && '${r.data['title'] ?? ''}'.contains(key),
      )
      .firstOrNull;
}

// ───────────────────────── 报告 ─────────────────────────

const docCategories = [
  '影像',
  '血常规',
  '肝肾功能',
  '血糖血脂',
  '甲状腺功能',
  '肿瘤标志物',
  '尿常规',
  '大便常规',
  '病理',
  '病历',
  '出院小结',
  '药单医嘱',
  '费用票据',
  '其他',
];

/// 拍报告时不再单列「出院小结」。旧记录仍保留该分类，编辑时可以看见。
List<String> docCategoryChoices([String current = '']) => [
  for (final c in docCategories)
    if (c != '出院小结' || current == '出院小结') c,
];
const labCategories = ['血常规', '肝肾功能', '血糖血脂', '甲状腺功能', '肿瘤标志物', '尿常规', '大便常规'];

const firstReportSecondLine = '我帮你认出来、整理好';
const firstReportSubtitle = '化验单、影像报告，或者医院 App 里的截图都可以。';
const firstReportScheduleLink = '手头没有报告？先加一个复查日程';

String _memberCall(String name) {
  final n = name.trim();
  return n.isEmpty ? '家人' : n;
}

/// 自己：「先拍一张报告」。其他家人：「给妈妈拍一张报告」。
String firstReportTitle({required bool self, required String name}) =>
    self ? '先拍一张报告' : '给${_memberCall(name)}拍一张报告';

String firstReportButton({required bool self, required String name}) =>
    self ? '拍第一份报告' : '给${_memberCall(name)}拍第一份报告';

String? recognizedDateText(Json data) {
  final raw = '${data['date'] ?? ''}'.trim();
  if (raw.isEmpty || DateTime.tryParse(raw) == null) return null;
  return monthDay(raw);
}

String? recognizedTypeText(Json data) {
  if (data['support'] == 'unsupported') return null;
  final raw = '${data['category'] ?? ''}'.trim();
  return raw.isEmpty ? null : raw;
}

/// 「11月30日，血常规」。缺日期或缺类型时只留有的那一半。
String? recognizedHeadline(Json data) {
  if (data['support'] == 'unsupported') return null;
  final date = recognizedDateText(data);
  final type = recognizedTypeText(data);
  if (date != null && type != null) return '$date，$type';
  return date ?? type;
}

/// 没有结果列表、或一项都没有时返回 null，不显示「0 项」。
int? recognizedItemCount(Json data) {
  final items = data['items'];
  if (items is! List || items.isEmpty) return null;
  return items.length;
}

String shootEarlierTitle(Json data) {
  if (data['support'] == 'unsupported') return '再拍一份以前的化验单';
  final type = recognizedTypeText(data);
  return type == null ? '再拍一份以前的报告' : '再拍一份以前的$type';
}

/// 「11月30日 血常规」。日期和类型都没有时用「报告」。
String latestReportTitle(Json data) {
  final date = recognizedDateText(data);
  final type = recognizedTypeText(data);
  if (date != null && type != null) return '$date $type';
  return date ?? type ?? '报告';
}

String latestReportBody(Json data) {
  final type = recognizedTypeText(data) ?? '报告';
  return '已存好。下次再拍一份$type，就能和这次比。';
}

List<Json> itemsOf(Record r) => (r.data['items'] as List? ?? const [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

List<Json> filesOf(Record r) => (r.data['files'] as List? ?? const [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

bool isPositiveText(dynamic v) =>
    RegExp(r'^(±|\+{1,4}|阳性|弱阳性)$').hasMatch('${v ?? ''}'.trim());

// 比较数字时只接受纯数值，不把 <0.1 或 阴性 误当成 0.1 或 0。
double? numeric(dynamic v) => double.tryParse('$v'.trim());

/// 报告原文里的参考范围。没有写成明确数字时返回空，调用方不得自行判断高低。
(double?, double?) parseReference(String raw) {
  final b = parseReferenceBounds(raw);
  return (b.low, b.high);
}

/// 先用已核对的数字上下限；没有时再读参考范围原文。两边都没有就不判高低。
(double?, double?) boundsOf(Json m) {
  final b = boundsDetailOf(m);
  return (b.low, b.high);
}

/// 只复述原单上印着的标记。没有印标记时返回空，不按参考范围另写箭头。
String abnormal(Json m) => sourcePrintedMark(m);

/// 原单印着的标记原文。没有印就空着，不把参考范围换算成偏高、偏低。
String sourcePrintedMark(Json m) {
  final raw = '${m['flag'] ?? ''}'.trim();
  if (raw.isNotEmpty) return raw;
  final value = '${m['value'] ?? ''}'.trim();
  if (value.endsWith('↓') || value.endsWith('偏低')) {
    return value.endsWith('偏低') ? '偏低' : '↓';
  }
  if (value.endsWith('↑') || value.endsWith('偏高')) {
    return value.endsWith('偏高') ? '偏高' : '↑';
  }
  if (RegExp(r'\d(?:H|h)$').hasMatch(value)) {
    return value.substring(value.length - 1);
  }
  if (RegExp(r'\d(?:L|l)$').hasMatch(value)) {
    return value.substring(value.length - 1);
  }
  return '';
}

/// 界面上只展示原单标记。缺依据时返回空，但 [judgeItem] 会标成待核对。
String itemFlag(Json m) {
  final printed = sourcePrintedMark(m);
  if (printed.isNotEmpty) return printed;
  return '';
}

bool itemNeedsReview(Json m) => judgeItem(m).needsReview;

/// 记下的化验项都可以打开对比，看历次数字和参考范围。
bool itemOpensComparison(Json m) => '${m['value'] ?? ''}'.trim().isNotEmpty;

List<Json> docFlags(Record r) =>
    itemsOf(r).where((m) => itemFlag(m).isNotEmpty).toList();

List<Json> docPendingItems(Record r) =>
    itemsOf(r).where(itemNeedsReview).toList();

String rangeText(Json m) => effectiveRangeText(m);

/// 项目名里的括号缩写保持在一起，避免 (T3) 被拆到下一行中间。
String keepLabNameTogether(String name) {
  return name.replaceAllMapped(RegExp(r'[\(（]([^\)）]+)[\)）]'), (m) {
    final raw = m.group(0)!;
    final inner = m.group(1)!.split('').join('\u2060');
    return '${raw[0]}\u2060$inner\u2060${raw[raw.length - 1]}';
  });
}

/// 一项化验的客观记录：名称、数值、单位、原单参考范围、原单标记。
String labFactLine(Json m) {
  final name = '${m['name'] ?? ''}'.trim();
  final value = '${m['value'] ?? ''}'.trim();
  final unit = '${m['unit'] ?? ''}'.trim();
  final range = rangeText(m);
  final mark = sourcePrintedMark(m);
  final head = [
    if (name.isNotEmpty) name,
    if (value.isNotEmpty) value,
    if (unit.isNotEmpty) unit,
  ].join(' ');
  final extra = [
    if (range.isNotEmpty) '参考 $range',
    if (mark.isNotEmpty) '原单标记 $mark',
  ];
  if (head.isEmpty) return extra.join('，');
  if (extra.isEmpty) return head;
  return '$head，${extra.join('，')}';
}

/// 一句大白话说结果，只复述记下的数字、单位、参考范围和原单标记。
List<String> plainSummary(Record r) {
  final items = itemsOf(r);
  if (r.data['category'] == '费用票据') {
    final total = items.where((m) => '${m['name']}'.contains('合计')).firstOrNull;
    return [total == null ? '票据已保存。' : '合计 ${total['value']} 元。'];
  }
  if (r.data['category'] == '影像') {
    final f = '${r.data['findings'] ?? ''}'.trim();
    return [f.isEmpty ? '原件已保存。' : f];
  }
  if (items.isEmpty) return ['原件已保存。'];
  return [
    for (final m in items) labFactLine(m),
    for (final m in docPendingItems(r))
      if (judgeItem(m).note.isNotEmpty)
        '${m['name']} ${m['value']}，${judgeItem(m).note}。',
  ];
}

class MetricDef {
  const MetricDef(
    this.id,
    this.name,
    this.abbr,
    this.unit,
    this.group,
    this.aliases,
  );
  final String id, name, abbr, unit, group;
  final List<String> aliases;
}

/// 常用指标。只预设名称和单位，不预设参考范围：参考范围以每张报告为准。
const metricCatalog = <MetricDef>[
  MetricDef('wbc', '白细胞计数', 'WBC', '10^9/L', '血常规', [
    '白细胞',
    '白细胞计数',
    '白细胞数',
    '白细胞总数',
    'wbc',
  ]),
  MetricDef('neut', '中性粒细胞绝对值', 'NEUT#', '10^9/L', '血常规', [
    '中性粒细胞绝对值',
    '中性粒细胞计数',
    '中性粒细胞数',
    '中性粒细胞#',
    '中性粒细胞绝对数',
    'neut#',
    'neu#',
    'ne#',
    'gran#',
    'anc',
  ]),
  MetricDef('neutp', '中性粒细胞百分比', 'NEUT%', '%', '血常规', [
    '中性粒细胞百分比',
    '中性粒细胞比率',
    '中性粒细胞比例',
    '中性粒细胞%',
    'neut%',
    'neu%',
    'ne%',
    'gran%',
  ]),
  MetricDef('lym', '淋巴细胞绝对值', 'LYMPH#', '10^9/L', '血常规', [
    '淋巴细胞绝对值',
    '淋巴细胞计数',
    '淋巴细胞数',
    '淋巴细胞#',
    'lymph#',
    'lym#',
    'ly#',
  ]),
  MetricDef('rbc', '红细胞计数', 'RBC', '10^12/L', '血常规', [
    '红细胞',
    '红细胞计数',
    '红细胞数',
    'rbc',
  ]),
  MetricDef('hgb', '血红蛋白', 'HGB', 'g/L', '血常规', [
    '血红蛋白',
    '血红蛋白浓度',
    '血红蛋白量',
    'hgb',
    'hb',
  ]),
  MetricDef('plt', '血小板计数', 'PLT', '10^9/L', '血常规', [
    '血小板',
    '血小板计数',
    '血小板数',
    'plt',
  ]),
  MetricDef('alt', '谷丙转氨酶', 'ALT', 'U/L', '肝肾功能', [
    '谷丙转氨酶',
    '丙氨酸氨基转移酶',
    '丙氨酸转氨酶',
    'alt',
    'gpt',
  ]),
  MetricDef('ast', '谷草转氨酶', 'AST', 'U/L', '肝肾功能', [
    '谷草转氨酶',
    '天门冬氨酸氨基转移酶',
    '天冬氨酸氨基转移酶',
    'ast',
    'got',
  ]),
  MetricDef('tbil', '总胆红素', 'TBIL', 'μmol/L', '肝肾功能', [
    '总胆红素',
    'tbil',
    't-bil',
  ]),
  MetricDef('alb', '白蛋白', 'ALB', 'g/L', '肝肾功能', ['白蛋白', '血清白蛋白', 'alb']),
  MetricDef('crea', '肌酐', 'CREA', 'μmol/L', '肝肾功能', [
    '肌酐',
    '血肌酐',
    'crea',
    'cr',
    'scr',
  ]),
  MetricDef('urea', '尿素', 'UREA', 'mmol/L', '肝肾功能', [
    '尿素',
    '尿素氮',
    'urea',
    'bun',
  ]),
  MetricDef('ua', '尿酸', 'UA', 'μmol/L', '肝肾功能', ['尿酸', '血尿酸', 'ua', 'uric']),
  MetricDef('glu', '空腹血糖', 'GLU', 'mmol/L', '血糖血脂', [
    '葡萄糖',
    '血糖',
    '空腹血糖',
    '空腹葡萄糖',
    'glu',
    'fpg',
  ]),
  MetricDef('hba1c', '糖化血红蛋白', 'HbA1c', '%', '血糖血脂', [
    '糖化血红蛋白',
    'hba1c',
    'ghb',
  ]),
  MetricDef('tc', '总胆固醇', 'TC', 'mmol/L', '血糖血脂', [
    '总胆固醇',
    '胆固醇',
    'tc',
    'chol',
  ]),
  MetricDef('tg', '甘油三酯', 'TG', 'mmol/L', '血糖血脂', ['甘油三酯', 'tg']),
  MetricDef('ldl', '低密度脂蛋白胆固醇', 'LDL-C', 'mmol/L', '血糖血脂', [
    '低密度脂蛋白胆固醇',
    '低密度脂蛋白',
    'ldl',
    'ldl-c',
  ]),
  MetricDef('tsh', '促甲状腺激素', 'TSH', 'mIU/L', '甲状腺功能', [
    '促甲状腺激素',
    '促甲状腺素',
    'tsh',
  ]),
  MetricDef('ft4', '游离甲状腺素', 'FT4', 'pmol/L', '甲状腺功能', [
    '游离甲状腺素',
    '游离t4',
    'ft4',
  ]),
  MetricDef('cea', '癌胚抗原', 'CEA', 'ng/mL', '肿瘤标志物', ['癌胚抗原', 'cea']),
  MetricDef('ca153', '糖类抗原15-3', 'CA15-3', 'U/mL', '肿瘤标志物', [
    '糖类抗原15-3',
    '糖类抗原153',
    'ca15-3',
    'ca153',
    'ca15.3',
  ]),
  MetricDef('ca125', '糖类抗原125', 'CA125', 'U/mL', '肿瘤标志物', [
    '糖类抗原125',
    'ca125',
    'ca-125',
  ]),
];

final List<String> metricGroups = [
  ...{for (final d in metricCatalog) d.group},
  '其他',
];

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\s'), '')
    .replaceAll('（', '(')
    .replaceAll('）', ')')
    .replaceAll('＃', '#')
    .replaceAll('％', '%');

final Map<String, String> _aliasIndex = {
  for (final d in metricCatalog)
    for (final a in [...d.aliases, d.abbr, d.name]) _norm(a): d.id,
};

/// 把报告上的项目名映射到统一的指标 id；认不出时返回 null。
/// 左边已是完整中文名时，不拿括号里的缩写去套另一个指标，例如 Tg 不是甘油三酯。
String? canonicalId(String name) {
  final n = _norm(name);
  if (n.isEmpty) return null;
  String? hit(String raw) {
    final key = raw.replaceFirst(RegExp(r'^[*＊]+'), '');
    if (key.isEmpty) return null;
    return _aliasIndex[key];
  }

  final direct = hit(n);
  if (direct != null) return direct;
  final m = RegExp(r'^(.*?)\((.*?)\)$').firstMatch(n);
  if (m == null) return hit(n);
  final leftId = hit(m.group(1)!);
  if (leftId != null) return leftId;
  final abbrId = hit(m.group(2)!);
  if (abbrId == null) return null;
  final left = m.group(1)!.replaceFirst(RegExp(r'^[*＊]+'), '');
  if (RegExp(r'[\u4e00-\u9fa5]{2,}').hasMatch(left)) return null;
  return abbrId;
}

MetricDef? metricById(String id) =>
    metricCatalog.where((d) => d.id == id).firstOrNull;

const _sup = {
  '⁰': '0',
  '¹': '1',
  '²': '2',
  '³': '3',
  '⁴': '4',
  '⁵': '5',
  '⁶': '6',
  '⁷': '7',
  '⁸': '8',
  '⁹': '9',
};

/// 统一单位写法，但不做换算：10^9/L、×10⁹/L、10*9/L 视为相同；g/L 与 g/dL 仍不同。
String normUnit(String unit) {
  var s = _norm(unit).replaceAll('μ', 'u').replaceAll('µ', 'u');
  _sup.forEach((k, v) => s = s.replaceAll(k, v));
  s = s.replaceAll(RegExp(r'[×x*^]'), '');
  if (s == 'iu/l') s = 'u/l';
  return s;
}

/// 同一指标、同一单位才会放在一起比较。
String metricKey(Json m) {
  final name = '${m['name'] ?? ''}';
  return '${canonicalId(name) ?? _norm(name)}|${normUnit('${m['unit'] ?? ''}')}';
}

String metricName(Json m) {
  final id = canonicalId('${m['name'] ?? ''}');
  final def = id == null ? null : metricById(id);
  return def == null ? '${m['name'] ?? ''}'.trim() : def.name;
}

int metricOrder(Json m) {
  final id = canonicalId('${m['name'] ?? ''}');
  final i = id == null ? -1 : metricCatalog.indexWhere((d) => d.id == id);
  return i < 0 ? 1000 : i;
}

String metricGroup(Json m) {
  final id = canonicalId('${m['name'] ?? ''}');
  return id == null ? '其他' : metricById(id)!.group;
}

class TrendPoint {
  TrendPoint(this.date, this.value, this.flag);
  final DateTime date;
  final double value;
  final String flag;
}

/// 某个指标在所有报告里的记录，按日期从早到晚。
List<MapEntry<Record, Json>> metricEntries(List<Record> docs, String key) {
  final out = <MapEntry<Record, Json>>[];
  final sorted = [...docs]..sort(byDateTime);
  for (final r in sorted) {
    for (final m in itemsOf(r)) {
      if (metricKey(m) == key) out.add(MapEntry(r, m));
    }
  }
  return out;
}

List<TrendPoint> trendPoints(List<MapEntry<Record, Json>> entries) => [
  for (final e in entries)
    if (numeric(e.value['value']) != null &&
        DateTime.tryParse('${e.key.data['date']}') != null)
      TrendPoint(
        DateTime.parse('${e.key.data['date']}'),
        numeric(e.value['value'])!,
        abnormal(e.value),
      ),
];

// ───────────────────────── 记点什么 ─────────────────────────

List<Record> notesBetween(List<Record> notes, String from, String to) =>
    notes.where((n) {
      final d = '${n.data['date'] ?? ''}';
      return d.compareTo(from) >= 0 && d.compareTo(to) <= 0;
    }).toList()..sort(byDateTime);

DateTime weekStart(DateTime d) =>
    DateTime(d.year, d.month, d.day - (d.weekday - 1));

double? maxTemp(Iterable<Record> notes) {
  final t = notes
      .map((n) => numeric(n.data['temp']))
      .whereType<double>()
      .toList();
  return t.isEmpty ? null : t.reduce((a, b) => a > b ? a : b);
}

// ───────────────────────── 给医生看 ─────────────────────────

/// 近况摘要：只整理患者自己记录的内容，不做判断。
List<MapEntry<String, String>> doctorSummary({
  required List<Record> reminders,
  required List<Record> docs,
  required List<Record> notes,
  required List<Record> meds,
  required List<Record> questions,
}) {
  final courses = courseGroups(reminders);
  final labs =
      docs
          .where(
            (d) =>
                labCategories.contains(d.data['category']) &&
                !examDatePending(d.data),
          )
          .toList()
        ..sort(byDateTime);
  final latestDate = labs.isEmpty ? null : '${labs.last.data['date']}';
  final latest = labs.where((d) => d.data['date'] == latestDate).toList();
  final today = newDay();
  final recent = notesBetween(
    notes,
    day(DateTime.now().subtract(const Duration(days: 13))),
    today,
  ).reversed.toList();
  final texts = recent
      .where((n) => '${n.data['text'] ?? ''}'.trim().isNotEmpty)
      .take(4);
  final t = maxTemp(recent);
  return [
    for (final e in courses.entries)
      MapEntry(e.key, () {
        final next = e.value
            .where(
              (r) => !courseDone(r) && !courseMissed(r) && !coursePending(r),
            )
            .firstOrNull;
        return '已做 ${e.value.where(courseDone).length} 次 · 待确认 ${coursePendingCount(e.value)} 次 · 待进行 ${courseUpcomingCount(e.value)} 次${next == null ? '' : '；下次 ${monthDay(next.data['date'])}'}';
      }()),
    MapEntry(
      '最近化验',
      latestDate == null
          ? '未记录'
          : '${monthDay(latestDate)}：${() {
              final items = [for (final d in latest) ...itemsOf(d)];
              if (items.isEmpty) return '未分条记下';
              return items.map(labFactLine).join('；');
            }()}',
    ),
    MapEntry(
      '最近记下的',
      texts.isEmpty
          ? '无'
          : texts
                .map((n) => '${monthDay(n.data['date'])}：${n.data['text']}')
                .join('\n'),
    ),
    MapEntry('最高体温', t == null ? '未记录' : '$t℃（近两周记录）'),
    MapEntry('在用的药', () {
      final confirmed = confirmedVisitMedicines(meds);
      if (confirmed.isEmpty) return '尚未核对';
      return confirmed.map((m) => m.text).join('；');
    }()),
    MapEntry(
      '想问的',
      questions
          .where((q) => q.data['done'] != true)
          .map((q) => '${q.data['text']}')
          .join('；')
          .ifEmpty('无'),
    ),
  ];
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

// ───────────────────────── 报告名称 ─────────────────────────

/// 就诊页还没填下次就诊时的入口。
/// 「记下下次就诊的时间」会被读成「下次再记」，这里直接问是哪一天。
const nextVisitPrompt = '下次就诊是哪一天';

/// 就诊包里同一件事的空状态。
const nextVisitMissing = '还没写下次就诊是哪一天';

/// 对比页标题。影像页单独叫影像对比。
String comparePageTitle({required int segment, required int abnormalCount}) {
  if (segment == 2) return '影像对比';
  return '血检对比';
}

/// 纸质检验单抬头，不是用户能分辨的检查名。
bool isFormTitle(String title) {
  final t = title.trim();
  if (t.isEmpty) return false;
  if (t.contains('报告单')) return true;
  if (RegExp(r'检验报告|检查报告|化验报告|诊断报告').hasMatch(t) &&
      (t.contains('医院') || t.contains('科') || t.runes.length >= 12)) {
    return true;
  }
  if (t.contains('医院') && RegExp(r'检验|检查|化验|报告|实验|临检').hasMatch(t)) {
    return true;
  }
  return false;
}

/// 从检验单抬头里取出医院名。没有「××医院」就返回空，不猜测。
String hospitalInTitle(String title) {
  final m = RegExp(r'([\u4e00-\u9fa5A-Za-z0-9]{2,30}医院)').firstMatch(title);
  return m?.group(1) ?? '';
}

/// 日期旁边的医院名。字段空着时，从已保存的检验单全称里取出。
String reportHospital(Json data) {
  final saved = '${data['hospital'] ?? ''}'.trim();
  if (saved.isNotEmpty) return saved;
  return hospitalInTitle('${data['title'] ?? ''}');
}

/// 报告夹搜索用的近义叫法。短词会带出整组；写了具体名称时只替换同一种检查的叫法。
const reportSearchSynonyms = <List<String>>[
  ['ct', '计算机断层', '断层扫描'],
  ['mri', '核磁', '磁共振', '核磁共振'],
  ['b超', '彩超', '超声', '超声波'],
  ['胸片', '胸透', '胸部x线', '胸部平片', '胸部正位'],
  ['x线', 'x光', 'dr'],
  ['血常规', '血细胞分析', '血细胞', 'cbc'],
  ['尿常规', '尿液分析', '尿液'],
  ['大便常规', '粪便常规', '便常规', '粪便'],
  ['肝功', '肝功能', '肝肾功能'],
  ['肾功', '肾功能', '肝肾功能'],
  ['肝肾功能', '肝肾', '生化'],
  ['甲功', '甲状腺功能', '甲状腺'],
  ['肿瘤标志物', '肿瘤'],
  ['pet', 'petct'],
  ['钼靶', '乳腺钼靶'],
  ['出院小结', '出院记录', '出院'],
  ['病理'],
  ['病历'],
];

const _broadSearchTerms = {'报告', '检查', '化验', '医院', '其他', '结果', '影像', '单'};

final _aliasReject = RegExp(r'建议|诊断|恶性|转移|所见|结论|你应该|必须');

String foldSearch(String raw) => raw.trim().toLowerCase().replaceAll(
  RegExp(r'[\s　,，.。、;；:：\-—_/\\()（）\[\]【】"“”]'),
  '',
);

class ReportSearchExpansion {
  const ReportSearchExpansion({
    this.titles = const [],
    this.aliases = const [],
  });
  static const empty = ReportSearchExpansion();
  final List<String> titles;
  final List<String> aliases;
}

/// 模型只能点名已经有的报告，别名也不能写成一句建议。
ReportSearchExpansion acceptReportSearchExpansion(
  Object? raw,
  List<String> knownTitles,
) {
  if (raw is! Map) return ReportSearchExpansion.empty;
  if (raw['error'] != null) return ReportSearchExpansion.empty;
  final known = <String, String>{};
  for (final title in knownTitles) {
    final text = title.trim();
    if (text.isNotEmpty) known[text] = text;
  }
  final titles = <String>[];
  final related = raw['related'];
  if (related is List) {
    for (final item in related) {
      final hit = known['$item'.trim()];
      if (hit == null || titles.contains(hit)) continue;
      titles.add(hit);
      if (titles.length >= 8) break;
    }
  }
  final aliases = <String>[];
  final extra = raw['aliases'];
  if (extra is List) {
    for (final item in extra) {
      final text = '$item'.trim();
      final n = text.runes.length;
      if (n < 2 || n > 12 || _aliasReject.hasMatch(text)) continue;
      if (_broadSearchTerms.contains(foldSearch(text))) continue;
      if (aliases.contains(text)) continue;
      aliases.add(text);
      if (aliases.length >= 6) break;
    }
  }
  return ReportSearchExpansion(titles: titles, aliases: aliases);
}

List<String> reportSearchNeedles(
  String query, {
  List<String> aliases = const [],
}) {
  final q = foldSearch(query);
  if (q.isEmpty) return const [];
  final needles = <String>{q};
  final sources = <String>[q, for (final alias in aliases) foldSearch(alias)];
  for (final source in sources) {
    if (source.length < 2) continue;
    if (source != q && _broadSearchTerms.contains(source)) continue;
    needles.add(source);
    for (final group in reportSearchSynonyms) {
      final terms = [for (final term in group) foldSearch(term)];
      final hit = terms.any(
        (term) =>
            term == source ||
            (source.length >= 2 &&
                term.contains(source) &&
                term.length <= source.length + 2),
      );
      if (hit) {
        for (final term in terms) {
          if (term.length >= 2 && !_broadSearchTerms.contains(term)) {
            needles.add(term);
          }
        }
      }
      for (final term in terms) {
        if (term.length < 2 || !source.contains(term)) continue;
        for (final other in terms) {
          if (other.length < 2 || other == term) continue;
          final swapped = source.replaceAll(term, other);
          if (swapped.length >= 2 && !_broadSearchTerms.contains(swapped)) {
            needles.add(swapped);
          }
        }
      }
    }
    for (final suffix in ['检查报告', '化验单', '报告单', '报告', '检查']) {
      if (source.endsWith(suffix) && source.length > suffix.length) {
        final cut = source.substring(0, source.length - suffix.length);
        if (cut.length >= 2) needles.add(cut);
      }
    }
  }
  return needles.toList();
}

List<String> reportSearchHay(Json data) {
  final stored = '${data['title'] ?? ''}'.trim();
  final hospital = reportHospital(data);
  final category = '${data['category'] ?? ''}'.trim();
  final date = '${data['date'] ?? ''}'.trim();
  final modality = '${data['modality'] ?? ''}'.trim();
  final site = '${data['site'] ?? ''}'.trim();
  return [
    reportTitle(data),
    if (stored.isNotEmpty) stored,
    if (hospital.isNotEmpty) hospital,
    if (category.isNotEmpty) category,
    if (date.isNotEmpty) date,
    if (date.isNotEmpty) monthDay(date),
    if (modality.isNotEmpty) modality,
    if (site.isNotEmpty) site,
    if (site.isNotEmpty && modality.isNotEmpty) '$site$modality',
  ].map(foldSearch).where((item) => item.isNotEmpty).toList();
}

bool _needleHits(String needle, String field) {
  if (needle.isEmpty || field.isEmpty) return false;
  if (field.contains(needle)) return true;
  if (field.length >= 4 &&
      needle.contains(field) &&
      needle.length - field.length <= 6) {
    return true;
  }
  return false;
}

/// 报告夹：用认出的名称、医院、日期、类别来对。不读检查所见，也不编造报告。
bool reportFolderMatch(
  Json data,
  String query, {
  List<String> aliases = const [],
  List<String> relatedTitles = const [],
}) {
  if (foldSearch(query).isEmpty) return true;
  final title = reportTitle(data);
  if (relatedTitles.contains(title)) return true;
  final hay = reportSearchHay(data);
  for (final needle in reportSearchNeedles(query, aliases: aliases)) {
    for (final field in hay) {
      if (_needleHits(needle, field)) return true;
    }
  }
  return false;
}

String? _modalityWord(String raw) {
  final s = raw.toLowerCase();
  if (s.contains('磁共振') || s.contains('mri')) return '磁共振';
  if (s.contains('ct')) return 'CT';
  if (s.contains('彩超') || s.contains('b超') || s.contains('超声')) return '超声';
  if (s.contains('钼靶')) return '钼靶';
  if (s.contains('pet')) return 'PET';
  if (s.contains('x线') ||
      s.contains('x光') ||
      s.contains('胸片') ||
      s.contains('平片')) {
    return 'X线';
  }
  return null;
}

String _siteWord(String raw) {
  const sites = [
    '甲状腺',
    '胸部',
    '肺部',
    '乳腺',
    '肝脏',
    '胆囊',
    '胰腺',
    '脾脏',
    '肾脏',
    '头颅',
    '颅脑',
    '颈部',
    '心脏',
    '腹部',
    '盆腔',
  ];
  for (final site in sites) {
    if (raw.contains(site)) return site == '肺部' ? '胸部' : site;
  }
  return '';
}

String _imagingExamName(Json data, String stored) {
  final savedModality = '${data['modality'] ?? ''}'.trim();
  final modality = savedModality.isNotEmpty
      ? savedModality
      : (_modalityWord(stored) ?? '');
  final savedSite = '${data['site'] ?? ''}'.trim();
  final site = savedSite.isNotEmpty ? savedSite : _siteWord(stored);
  if (site.isNotEmpty && modality.isNotEmpty) {
    if (site.toLowerCase().contains(modality.toLowerCase())) return site;
    return '$site$modality';
  }
  if (modality.isNotEmpty) return modality;
  if (site.isNotEmpty) return '$site影像';
  return '影像';
}

String? _examFromItems(Json data) {
  final items = data['items'];
  if (items is! List) return null;
  final scores = <String, int>{};
  for (final raw in items) {
    if (raw is! Map) continue;
    final id = canonicalId('${raw['name'] ?? ''}');
    if (id == null) continue;
    final group = metricById(id)!.group;
    scores[group] = (scores[group] ?? 0) + 1;
  }
  if (scores.isEmpty) return null;
  var bestKey = '';
  var best = 0;
  for (final e in scores.entries) {
    if (e.value > best) {
      best = e.value;
      bestKey = e.key;
    }
  }
  return best >= 2 ? bestKey : null;
}

String? _examFromWords(String raw) {
  if (raw.contains('血液') || raw.contains('血常规') || raw.contains('血细胞')) {
    return '血常规';
  }
  if (raw.contains('尿常规') || raw.contains('尿液')) return '尿常规';
  if (raw.contains('大便') || raw.contains('粪便')) return '大便常规';
  if (raw.contains('肝功') || raw.contains('肾功') || raw.contains('生化')) {
    return '肝肾功能';
  }
  if (raw.contains('血糖') || raw.contains('血脂')) return '血糖血脂';
  if (raw.contains('甲状腺') || raw.contains('甲功')) return '甲状腺功能';
  if (raw.contains('肿瘤')) return '肿瘤标志物';
  if (raw.contains('病理')) return '病理';
  if (raw.contains('出院')) return '出院小结';
  if (raw.contains('处方') || raw.contains('药单')) return '药单医嘱';
  if (raw.contains('费用') || raw.contains('发票') || raw.contains('票据')) {
    return '费用票据';
  }
  if (raw.contains('病历')) return '病历';
  return null;
}

bool _hospitalOnly(String title) =>
    RegExp(r'^[\u4e00-\u9fa5A-Za-z0-9]{2,30}医院$').hasMatch(title.trim());

/// 给用户看的检查名。医院检验单全称换成血常规、胸部CT 这种短名。
/// 用户自己起的短标题保持不变。医院名仍用 [reportHospital]。
String reportTitle(Json data) {
  final stored = '${data['title'] ?? ''}'.trim();
  final category = '${data['category'] ?? ''}'.trim();
  final keepStored =
      stored.isNotEmpty && !isFormTitle(stored) && !_hospitalOnly(stored);
  if (keepStored) return stored;
  if (category == '影像') return _imagingExamName(data, stored);
  if (category.isNotEmpty && category != '其他') return category;
  final inferred = _examFromItems(data) ?? _examFromWords(stored);
  if (inferred != null && inferred.isNotEmpty) return inferred;
  if (_modalityWord(stored) != null || _siteWord(stored).isNotEmpty) {
    return _imagingExamName(data, stored);
  }
  if (category.isNotEmpty) return category;
  if (stored.isNotEmpty && !isFormTitle(stored)) return stored;
  return '报告';
}

/// 空的、笼统的、或只剩医院名的标题，不算模型认出了这份报告的名称。
const _genericReportNames = {'报告', '其他', '影像', '检查', '检查报告'};

bool isSpecificReportName(String name) {
  final t = name.trim();
  if (t.isEmpty || _genericReportNames.contains(t) || _hospitalOnly(t)) {
    return false;
  }
  if (isFormTitle(t)) return false;
  return true;
}

/// 不是化验单时留下的名称。短名称原样保留；医院单据全称收成短名。
/// 标题是空的时候，不根据检查方式现编一个类型。
String keptUnsupportedTitle(Json data) {
  final stored = '${data['title'] ?? ''}'.trim();
  if (isSpecificReportName(stored)) return stored;
  if (stored.isEmpty ||
      _genericReportNames.contains(stored) ||
      _hospitalOnly(stored)) {
    return '报告';
  }
  final short = reportTitle(data);
  if (isSpecificReportName(short)) return short;
  return '报告';
}

/// 说明句开头。名称已经带「报告」就不再加一遍；没有名称时用「这份」，不另编检查类型。
String unsupportedReportLead(String name) {
  final trimmed = name.trim();
  if (!isSpecificReportName(trimmed)) return '这份报告';
  if (trimmed.contains('报告')) return trimmed;
  return '$trimmed报告';
}

String unsupportedReportExplanation(Json data) =>
    '${unsupportedReportLead(reportTitle(data))}我们本着可靠的原则不识别内容，整体作为文档保存，需要时可随时调阅';

const unsupportedReportKinds = '能逐项识别的是便于对比且有确切指标的检测项';

const nonLabCategories = ['影像', '病理', '病历', '出院小结', '药单医嘱', '费用票据'];

const _labHints = <String, List<String>>{
  '血常规': [
    '白细胞',
    '红细胞',
    '血红蛋白',
    '血小板',
    '中性粒',
    '淋巴',
    'wbc',
    'rbc',
    'hgb',
    'plt',
    'hct',
    'mcv',
  ],
  '肝肾功能': ['转氨酶', '胆红素', '白蛋白', '肌酐', '尿素', '尿酸', 'alt', 'ast'],
  '血糖血脂': ['血糖', '葡萄糖', '胆固醇', '甘油三酯', '脂蛋白', '糖化'],
  '甲状腺功能': ['促甲状腺', '甲状腺素', 'tsh', 'ft3', 'ft4'],
  '肿瘤标志物': ['癌胚抗原', '糖类抗原', 'cea', 'afp', 'ca125', 'ca199', 'ca15'],
  '尿常规': ['尿蛋白', '尿糖', '亚硝酸', '尿胆原', '白细胞酯酶', '酮体', '比重'],
  '大便常规': ['虫卵', '粪便', '大便'],
};

int _namedItemCount(Json data) {
  final items = data['items'];
  if (items is! List) return 0;
  var n = 0;
  for (final raw in items) {
    if (raw is! Map) continue;
    if ('${raw['name'] ?? ''}'.trim().isEmpty) continue;
    if ('${raw['value'] ?? ''}'.trim().isEmpty) continue;
    n++;
  }
  return n;
}

/// 至少两项名称像同一类化验时，才从项目反推类型。一项不够，避免把影像里的一个词当成化验单。
String? _labHintCategory(Json data) {
  final items = data['items'];
  if (items is! List) return null;
  final scores = <String, int>{};
  for (final raw in items) {
    if (raw is! Map) continue;
    final name = '${raw['name'] ?? ''}'.toLowerCase();
    if (name.isEmpty) continue;
    for (final e in _labHints.entries) {
      if (e.value.any((word) => name.contains(word))) {
        scores[e.key] = (scores[e.key] ?? 0) + 1;
        break;
      }
    }
  }
  String? best;
  var n = 0;
  for (final e in scores.entries) {
    if (e.value > n) {
      n = e.value;
      best = e.key;
    }
  }
  return n >= 2 ? best : null;
}

bool _narrativeShape(Json data) {
  if ('${data['modality'] ?? ''}'.trim().isNotEmpty) return true;
  if ('${data['findings'] ?? ''}'.trim().isNotEmpty) return true;
  if ('${data['lesion'] ?? ''}'.trim().isNotEmpty) return true;
  final lesions = data['lesions'];
  return lesions is List && lesions.isNotEmpty;
}

/// 化验单上偶尔会附一句说明。有项目时，只有影像结构才否定化验类型。
bool _imagingShape(Json data) {
  if ('${data['modality'] ?? ''}'.trim().isNotEmpty) return true;
  if ('${data['lesion'] ?? ''}'.trim().isNotEmpty) return true;
  final lesions = data['lesions'];
  return lesions is List && lesions.isNotEmpty;
}

bool _namesNonLab(String raw) {
  if (_modalityWord(raw) != null) return true;
  if (RegExp(r'心电图|心电|内镜|胃镜|肠镜|脑电|彩超|超声|钼靶').hasMatch(raw)) {
    return true;
  }
  final word = _examFromWords(raw);
  return word != null && !labCategories.contains(word);
}

/// 能留下项目列表的化验类型。认不出时返回 null，调用方不要猜项目。
String? resolvedLabCategory(Json data) {
  final guessed = _examFromItems(data) ?? _labHintCategory(data);
  if (guessed != null && labCategories.contains(guessed)) return guessed;
  final category = '${data['category'] ?? ''}'.trim();
  final fromWords = _examFromWords('${data['title'] ?? ''}');
  final stated = labCategories.contains(category)
      ? category
      : (fromWords != null && labCategories.contains(fromWords)
            ? fromWords
            : null);
  if (stated == null) return null;
  if (_namedItemCount(data) == 0) {
    final blob = '$stated ${data['title'] ?? ''} ${data['modality'] ?? ''}';
    if (_narrativeShape(data) || _namesNonLab(blob)) return null;
    return stated;
  }
  if (_imagingShape(data)) return null;
  return stated;
}

/// 影像、病历、费用单，以及任何带了项目但不是化验单的结果，都不保留结构化识别。
bool shouldDeclineRecognition(Json data) {
  if (resolvedLabCategory(data) != null) return false;
  final category = '${data['category'] ?? ''}'.trim();
  if (nonLabCategories.contains(category)) return true;
  final blob = '$category ${data['title'] ?? ''} ${data['modality'] ?? ''}';
  if (_namesNonLab(blob)) return true;
  if (_narrativeShape(data)) return true;
  if (_namedItemCount(data) > 0) return true;
  return false;
}

void _clearNarrative(Json data) {
  data['findings'] = '';
  data['lesion'] = '';
  data['size1'] = '';
  data['size2'] = '';
  data['birads'] = '';
  data['modality'] = '';
  data['site'] = '';
  data['follow_up'] = '';
  data['change_words'] = '';
  data['terms'] = <String>[];
  data['lesions'] = <Json>[];
}

void _markUnsupported(Json data) {
  final title = keptUnsupportedTitle(data);
  data['support'] = 'unsupported';
  data['items'] = <Json>[];
  _clearNarrative(data);
  data['category'] = '其他';
  data['title'] = title;
}

/// 识别结果写入前调用。不改用户后来手填并保存的标题。
/// 不是化验单时丢掉项目、所见和病灶，只留下报告名称。
void normalizeRecognizedReport(Json data) {
  if ('${data['hospital'] ?? ''}'.trim().isEmpty) {
    final found = hospitalInTitle('${data['title'] ?? ''}');
    if (found.isNotEmpty) data['hospital'] = found;
  }
  final lab = resolvedLabCategory(data);
  if (lab != null) {
    data['support'] = 'item_list';
    data['category'] = lab;
    _clearNarrative(data);
    if (_namesNonLab('${data['title'] ?? ''}')) data['title'] = '';
    data['title'] = reportTitle(data);
    return;
  }
  if (shouldDeclineRecognition(data) || data['support'] == 'unsupported') {
    _markUnsupported(data);
    return;
  }
  data['title'] = reportTitle(data);
}

// ───────────────────────── 看病笔记整理 ─────────────────────────

class SpokenSnippet {
  const SpokenSnippet({
    required this.index,
    required this.start,
    required this.who,
    required this.text,
  });

  final int index;
  final int start;
  final String who;
  final String text;
}

class VisitBrief {
  const VisitBrief({
    required this.title,
    required this.judge,
    required this.meds,
    required this.care,
    required this.doctorQuotes,
    required this.gap,
  });

  final String title;
  final List<String> judge;
  final List<String> meds;
  final List<String> care;

  /// 模型没有整理出「医生怎么说」时，按识别出的医生原话列出。不改写。
  final List<SpokenSnippet> doctorQuotes;

  /// 空字符串表示该有的类别都有内容。否则说明这次没整理出什么。
  final String gap;
}

const _genericVisitTitles = {'门诊咨询', '门诊', '门诊复诊', '看病笔记', '就诊', '咨询', '看病'};

List<String> _phraseList(dynamic v) => [
  for (final e in (v is List ? v : const []))
    if ('$e'.trim().isNotEmpty) '$e'.trim(),
];

SpokenSnippet _snippet(List<Json> lines, int index) {
  final line = lines[index];
  final who = '${line['who'] ?? '说话人'}'.trim();
  return SpokenSnippet(
    index: index,
    start: (numeric(line['start']) ?? 0).round(),
    who: who.isEmpty ? '说话人' : who,
    text: '${line['text'] ?? ''}'.trim(),
  );
}

/// 打开笔记时用已保存的原文整理给用户看。不新编医学内容。
/// 旧笔记里可能还有录音时标过的秒数，这里不读，避免打开失败，也不再展示。
const visitDialogueTitle = '一段对话';

/// 对话里没有可整理的病情、用药、注意或待办时，标题只复述这件事。
const visitEmptyGist = '这次没有说明病情、用药、要注意的事或要做的事';

VisitBrief briefVisit({
  required String title,
  required List<Json> lines,
  required Json sum,
  required bool hasTodos,
  String date = '',
  List<String> todoTexts = const [],
}) {
  final judge = _phraseList(sum['judge']);
  final meds = _phraseList(sum['meds']);
  final care = _phraseList(sum['care']);
  final todos = _phraseList(todoTexts);
  final doctorQuotes = <SpokenSnippet>[];
  if (judge.isEmpty) {
    for (var i = 0; i < lines.length; i++) {
      if ('${lines[i]['who'] ?? ''}'.trim() != '医生') continue;
      final snippet = _snippet(lines, i);
      if (snippet.text.isEmpty) continue;
      doctorQuotes.add(snippet);
    }
  }
  final nothing =
      judge.isEmpty &&
      meds.isEmpty &&
      care.isEmpty &&
      !hasTodos &&
      doctorQuotes.isEmpty;
  final stored = title.trim().isEmpty ? '看病笔记' : title.trim();
  final shown = displayedVisitTitle(
    stored: stored,
    date: date,
    replace:
        stored == visitDialogueTitle ||
        (nothing && _genericVisitTitles.contains(stored)),
    gist: visitContentGist(
      judge: judge,
      meds: meds,
      care: care,
      todos: todos,
      quotes: [for (final quote in doctorQuotes) quote.text],
      hasTodos: hasTodos,
    ),
  );
  return VisitBrief(
    title: shown,
    judge: judge,
    meds: meds,
    care: care,
    doctorQuotes: doctorQuotes,
    gap: _visitGap(
      judge: judge.isNotEmpty,
      meds: meds.isNotEmpty,
      care: care.isNotEmpty,
      todos: hasTodos,
      quotes: doctorQuotes.isNotEmpty,
    ),
  );
}

String _plainPhrase(String text) =>
    text.trim().replaceFirst(RegExp(r'[。！？!?]+$'), '');

/// 只取笔记里已经记下的话。没有任何实质内容时，不补诊断或病情。
String visitContentGist({
  required List<String> judge,
  required List<String> meds,
  required List<String> care,
  required List<String> todos,
  required List<String> quotes,
  required bool hasTodos,
}) {
  final parts = <String>[
    if (judge.isNotEmpty) _plainPhrase(judge.first),
    if (judge.isEmpty && quotes.isNotEmpty) _plainPhrase(quotes.first),
    if (meds.isNotEmpty) _plainPhrase(meds.first),
    if (care.isNotEmpty) _plainPhrase(care.first),
    if (todos.isNotEmpty) _plainPhrase(todos.first),
  ];
  if (parts.isEmpty) return hasTodos ? '有要做的事' : visitEmptyGist;
  final joined = parts.join('，');
  const max = 36;
  if (joined.runes.length <= max) return joined;
  return '${String.fromCharCodes(joined.runes.take(max))}…';
}

/// 泛标题「一段对话」在打开时换成日期和要点，不改已经保存的标题。
String displayedVisitTitle({
  required String stored,
  required String date,
  required bool replace,
  required String gist,
}) {
  final raw = stored.trim().isEmpty ? '看病笔记' : stored.trim();
  if (!replace) return raw;
  final parsed = DateTime.tryParse(date.trim());
  if (parsed == null) return gist;
  return '${parsed.month}月${parsed.day}日 $gist';
}

String _visitGap({
  required bool judge,
  required bool meds,
  required bool care,
  required bool todos,
  required bool quotes,
}) {
  if (quotes) {
    return '上面是医生的原话。用药、要注意的事和要做的事，没有从原话里再拆开。';
  }
  final missing = [
    if (!judge) '医生对病情的说明',
    if (!meds) '用药',
    if (!care) '要注意的事',
    if (!todos) '要做的事',
  ];
  if (missing.isEmpty) return '';
  if (missing.length == 4) {
    return '这次对话里没有医生在说明病情，也没有提到用药、要注意的事或要做的事。';
  }
  return '这次没有提到${missing.join('、')}。';
}

VisitBrief briefOf(Json data) => briefVisit(
  title: '${data['title'] ?? ''}',
  date: '${data['date'] ?? ''}',
  lines: [
    for (final l in (data['lines'] as List? ?? const []))
      if (l is Map) Map<String, dynamic>.from(l),
  ],
  sum: data['sum'] is Map
      ? Map<String, dynamic>.from(data['sum'] as Map)
      : <String, dynamic>{},
  hasTodos: data['todos'] is List && (data['todos'] as List).isNotEmpty,
  todoTexts: [
    for (final item
        in (data['todos'] is List ? data['todos'] as List : const []))
      if (item is Map && '${item['text'] ?? ''}'.trim().isNotEmpty)
        '${item['text']}'.trim(),
  ],
);
