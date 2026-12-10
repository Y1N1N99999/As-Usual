import 'package:intl/intl.dart';

typedef Json = Map<String, dynamic>;

String day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String newDay() => day(DateTime.now());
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

/// 把 “14:30” 说成 “下午2点30分”。
String clockText(dynamic time) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch('${time ?? ''}');
  if (m == null) return '';
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
  final part = h < 6
      ? '凌晨'
      : h < 12
      ? '上午'
      : h < 13
      ? '中午'
      : h < 18
      ? '下午'
      : '晚上';
  final hh = h > 12 ? h - 12 : h;
  return '$part$hh点${min > 0 ? '$min分' : ''}';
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
  '今天不需要很勇敢，照顾好自己就够了。',
  '累了就休息，休息也是治疗的一部分。',
  '允许自己有情绪，低落的日子也会过去。',
  '今天喝够水了吗？给身体一点温柔。',
  '把一件小事做完，就值得被肯定。',
  '开窗透透气，或者晒十分钟太阳。',
  '你不必一个人扛，说出来也是一种力量。',
  '身体在努力修复，给它多一点耐心。',
  '留意今天一个让你微笑的瞬间。',
  '吃不下也没关系，少吃几口也算数。',
  '哪里不舒服，记得告诉医生。',
  '和喜欢的人说说话，哪怕只是几句。',
  '今天的你，已经做得很好了。',
  '慢一点也没关系，一步一步来。',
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
  Record(this.id, this.kind, this.data, this.revision, [this.memberId = '']);
  factory Record.fromJson(Json j) => Record(
    j['id'] as String,
    j['kind'] as String,
    Map<String, dynamic>.from(j['data'] as Map),
    (j['revision'] as num).toInt(),
    '${j['member_id'] ?? ''}',
  );
  final String id, kind;
  final Json data;
  final int revision;

  /// 这条记录属于哪位家人。
  final String memberId;
}

String _dt(Record r) => '${r.data['date'] ?? ''}${r.data['time'] ?? ''}';
int byDateTime(Record a, Record b) => _dt(a).compareTo(_dt(b));

// ───────────────────────── 日程 ─────────────────────────

const reminderTypes = ['复查', '治疗', '入院', '抽血', '吃药', '其他'];

DateTime? reminderDate(Record r) {
  final t = '${r.data['time'] ?? ''}'.isEmpty ? '09:00' : '${r.data['time']}';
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

bool isDone(Record r) => r.data['done'] == true;

/// 今天及以后、还没做的，按时间从近到远。
List<Record> upcoming(List<Record> reminders) =>
    reminders
        .where((r) => !isDone(r) && (daysFromToday(r.data['date']) ?? -1) >= 0)
        .toList()
      ..sort(byDateTime);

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

/// 复查、门诊、复诊才提前提醒准备就诊包。吃药、治疗等仍只在到点提醒。
bool isClinicVisit(Record reminder) {
  if (reminder.kind != 'reminder' || isDone(reminder)) return false;
  if (reminder.data['type'] == '复查') return true;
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
          .where((r) => !isDone(r) && (reminderDate(r)?.isAfter(now) ?? false))
          .toList()
        ..sort((a, b) => reminderDate(a)!.compareTo(reminderDate(b)!));
  final all = <LocalNotice>[];
  for (final r in upcoming) {
    final at = reminderDate(r)!;
    if (!isClinicVisit(r)) continue;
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
    final at = reminderDate(r)!;
    final clinic = isClinicVisit(r);
    all.add(
      LocalNotice(
        when: at,
        title: clinic ? '如常 · 就诊准备' : '如常 · 日程提醒',
        body: clinic ? '到了看病的时间。打开就诊包，给医生看。' : '你有一项安排，请打开 App 查看',
        payload: clinic ? 'prep:${r.id}' : r.id,
      ),
    );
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

/// 礼品卡分享文案。称呼空着时用「你」。
String giftCardShareText({
  required String to,
  required String message,
  required String code,
}) {
  final who = to.trim().isEmpty ? '你' : to.trim();
  final note = message.trim();
  final hello = note.isEmpty ? '' : '$note\n';
  return '送给$who\n$hello如常家庭版，一年。下载 App 后，在“设置 → 家庭版 → 我有兑换码”里输入：$code';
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

/// 疗程里的一次算“已做”：手动勾了，或者日期已过。
bool courseDone(Record r) =>
    isDone(r) || (daysFromToday(r.data['date']) ?? 0) < 0;

Record? nextVisit(List<Record> reminders) => upcoming(reminders)
    .where(
      (r) =>
          r.data['type'] == '复查' ||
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
const labCategories = ['血常规', '肝肾功能', '血糖血脂', '甲状腺功能', '肿瘤标志物', '尿常规', '大便常规'];

const firstReportSecondLine = '我帮你认出来、整理好';
const firstReportSubtitle = '化验单、出院小结，或者医院 App 里的截图都可以。';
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
  final raw = '${data['category'] ?? ''}'.trim();
  return raw.isEmpty ? null : raw;
}

/// 「11月30日，血常规」。缺日期或缺类型时只留有的那一半。
String? recognizedHeadline(Json data) {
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
  var s = raw.trim().replaceAll(RegExp(r'\s'), '');
  if (s.isEmpty) return (null, null);
  s = s.replaceAll(RegExp(r'[()（）]'), '');
  s = s
      .replaceAll('～', '-')
      .replaceAll('~', '-')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll('至', '-')
      .replaceAll('到', '-');
  if (RegExp(r'阴性|阳性|正常|未见').hasMatch(s)) return (null, null);
  final between = RegExp(
    r'^(\d+(?:\.\d+)?|\.\d+)-(\d+(?:\.\d+)?|\.\d+)$',
  ).firstMatch(s);
  if (between != null) {
    final a = double.parse(between.group(1)!);
    final b = double.parse(between.group(2)!);
    if (a > b) return (null, null);
    return (a, b);
  }
  final lt = RegExp(r'^[<≤](\d+(?:\.\d+)?|\.\d+)$').firstMatch(s);
  if (lt != null) return (null, double.parse(lt.group(1)!));
  final gt = RegExp(r'^[>≥](\d+(?:\.\d+)?|\.\d+)$').firstMatch(s);
  if (gt != null) return (double.parse(gt.group(1)!), null);
  return (null, null);
}

/// 先用报告上的数字上下限；没有时再读参考范围原文。两边都没有就不判高低。
(double?, double?) boundsOf(Json m) {
  final lo = numeric(m['low']);
  final hi = numeric(m['high']);
  if (lo != null || hi != null) {
    if (lo != null && hi != null && lo > hi) return (null, null);
    return (lo, hi);
  }
  return parseReference('${m['reference'] ?? ''}');
}

String abnormal(Json m) {
  final v = numeric(m['value']);
  if (v == null) return '';
  final (lo, hi) = boundsOf(m);
  if (lo == null && hi == null) return '';
  if (lo != null && v < lo) return '↓';
  if (hi != null && v > hi) return '↑';
  return '';
}

/// 要留意的项目：超出报告写的参考范围，或者定性结果不是阴性。
String itemFlag(Json m) {
  final a = abnormal(m);
  if (a.isNotEmpty) return a;
  return isPositiveText(m['value']) ? '+' : '';
}

List<Json> docFlags(Record r) =>
    itemsOf(r).where((m) => itemFlag(m).isNotEmpty).toList();

String rangeText(Json m) {
  final ref = '${m['reference'] ?? ''}'.trim();
  if (ref.isNotEmpty) return ref;
  final lo = '${m['low'] ?? ''}'.trim(), hi = '${m['high'] ?? ''}'.trim();
  if (lo.isEmpty && hi.isEmpty) return '';
  return '$lo–$hi';
}

/// 一句大白话说结果，只复述，不解读。
List<String> plainSummary(Record r) {
  final items = itemsOf(r);
  if (r.data['category'] == '费用票据') {
    final total = items.where((m) => '${m['name']}'.contains('合计')).firstOrNull;
    return [
      total == null
          ? '票据已保存，整理理赔材料时会用到。'
          : '合计 ${total['value']} 元。整理理赔材料时会用到。',
    ];
  }
  if (r.data['category'] == '影像') {
    final f = '${r.data['findings'] ?? ''}'.trim();
    return [f.isEmpty ? '原件已保存。' : f];
  }
  if (items.isEmpty) return ['原件已保存。'];
  final flags = docFlags(r);
  if (flags.isEmpty) return ['这份报告的 ${items.length} 项，都在报告写的参考范围内。'];
  return [
    for (final m in flags)
      itemFlag(m) == '+'
          ? '${m['name']} ${m['value']}，这一项不是阴性。'
          : '${m['name']} ${m['value']}，${itemFlag(m) == '↓' ? '低于' : '高于'}参考范围（${rangeText(m)}）。',
    '具体什么意思，请问医生。',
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
String? canonicalId(String name) {
  final n = _norm(name);
  if (n.isEmpty) return null;
  final candidates = <String>[n];
  final m = RegExp(r'^(.*?)\((.*?)\)$').firstMatch(n);
  if (m != null) candidates.addAll([m.group(1)!, m.group(2)!]);
  for (final c in candidates) {
    final id = _aliasIndex[c];
    if (id != null) return id;
  }
  return null;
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

/// 能画变化的指标：有统一名称、结果是数字。
bool trendable(Json m) =>
    canonicalId('${m['name'] ?? ''}') != null && numeric(m['value']) != null;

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
      docs.where((d) => labCategories.contains(d.data['category'])).toList()
        ..sort(byDateTime);
  final latestDate = labs.isEmpty ? null : '${labs.last.data['date']}';
  final latest = labs.where((d) => d.data['date'] == latestDate).toList();
  final flags = [for (final d in latest) ...docFlags(d)];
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
        final next = e.value.where((r) => !courseDone(r)).firstOrNull;
        return '已做 ${e.value.where(courseDone).length} 次，共 ${e.value.length} 次${next == null ? '' : '；下次 ${monthDay(next.data['date'])}'}';
      }()),
    MapEntry(
      '最近化验',
      latestDate == null
          ? '未记录'
          : '${monthDay(latestDate)}：${flags.isEmpty ? '均在参考范围内' : flags.map((m) => '${m['name']} ${m['value']}${itemFlag(m) == '+' ? '' : itemFlag(m)}').join('，')}',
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
    MapEntry(
      '在用的药',
      meds.isEmpty ? '未记录' : meds.map((m) => '${m.data['text']}').join('；'),
    ),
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
