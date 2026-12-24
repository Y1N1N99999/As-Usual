import 'domain.dart';

/// 一次上传里的一页。同一 [groupId] 的多页属于同一份文件（一份 PDF 的各页）。
class UploadPiece {
  const UploadPiece({required this.groupId, required this.kind});

  /// `image` 或 `pdf`。
  final String groupId;
  final String kind;
}

class PlannedGroup {
  const PlannedGroup({
    required this.groupId,
    required this.kind,
    required this.indexes,
  });

  final String groupId;
  final String kind;

  /// 在整次上传的页面列表里的下标，按原顺序，不丢掉第一页之后的页。
  final List<int> indexes;
}

/// 三张独立的图分成三份；一份多页 PDF 的每一页留在同一份里；多份 PDF 各成一份。
List<PlannedGroup> planUploadGroups(List<UploadPiece> pieces) {
  final order = <String>[];
  final indexes = <String, List<int>>{};
  final kinds = <String, String>{};
  for (var i = 0; i < pieces.length; i++) {
    final piece = pieces[i];
    if (piece.groupId.isEmpty) continue;
    indexes
        .putIfAbsent(piece.groupId, () {
          order.add(piece.groupId);
          kinds[piece.groupId] = piece.kind;
          return <int>[];
        })
        .add(i);
  }
  return [
    for (final id in order)
      PlannedGroup(
        groupId: id,
        kind: kinds[id] ?? 'image',
        indexes: indexes[id]!,
      ),
  ];
}

/// 每一份上传各自得到一份识别结果。页面对应的草稿按原下标取，不会只留第一份。
List<Json> draftsForGroups(List<PlannedGroup> groups, List<Json> pageDrafts) {
  return [
    for (final group in groups)
      mergeRecognizedPages([
        for (final index in group.indexes)
          if (index >= 0 && index < pageDrafts.length) pageDrafts[index],
      ]),
  ];
}

String _joinUnique(Iterable<String> parts, int max, {String separator = '\n'}) {
  final out = <String>[];
  for (final raw in parts) {
    final text = raw.trim();
    if (text.isEmpty || out.contains(text)) continue;
    out.add(text);
  }
  final joined = out.join(separator);
  if (joined.length <= max) return joined;
  return joined.substring(0, max);
}

/// 同一份文件的多页并成一份。化验单留下每一页的项目；其他报告不保留猜测的所见和病灶。
Json mergeRecognizedPages(List<Json> pages) {
  final usable = [
    for (final page in pages)
      if (page.isNotEmpty) Map<String, dynamic>.from(page),
  ];
  if (usable.isEmpty) return {};
  if (usable.length == 1) {
    final copy = Map<String, dynamic>.from(usable.first);
    normalizeRecognizedReport(copy);
    return copy;
  }

  String firstOf(String key, {bool skipOther = false}) {
    for (final page in usable) {
      final value = '${page[key] ?? ''}'.trim();
      if (value.isEmpty) continue;
      if (skipOther && value == '其他') continue;
      return value;
    }
    return '';
  }

  final items = <Json>[];
  final seenItems = <String>{};
  for (final page in usable) {
    final raw = page['items'];
    if (raw is! List) continue;
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final key = '${map['name']}|${map['value']}|${map['unit']}';
      if (!seenItems.add(key)) continue;
      items.add(map);
      if (items.length >= 150) break;
    }
    if (items.length >= 150) break;
  }

  final lesions = <Json>[];
  final seenLesions = <String>{};
  for (final page in usable) {
    final raw = page['lesions'];
    if (raw is! List) continue;
    for (final lesion in raw) {
      if (lesion is! Map) continue;
      final map = Map<String, dynamic>.from(lesion);
      final key =
          '${map['location']}|${map['size1']}|${map['size2']}|${map['terms']}';
      if (!seenLesions.add(key)) continue;
      lesions.add(map);
      if (lesions.length >= 12) break;
    }
    if (lesions.length >= 12) break;
  }

  final terms = <String>[];
  for (final page in usable) {
    final raw = page['terms'];
    if (raw is! List) continue;
    for (final term in raw) {
      final text = '$term'.trim();
      if (text.isEmpty || terms.contains(text)) continue;
      terms.add(text);
      if (terms.length >= 8) break;
    }
  }

  final category = firstOf('category', skipOther: true);
  final title = firstOf('title', skipOther: true);
  final firstLesion = lesions.isEmpty ? null : lesions.first;
  final merged = <String, dynamic>{
    'category': category.isEmpty ? '其他' : category,
    'title': title.isEmpty ? (category.isEmpty ? '其他' : category) : title,
    'date': () {
      final dates = <String>{
        for (final page in usable)
          if ('${page['date'] ?? ''}'.trim().isNotEmpty)
            '${page['date']}'.trim(),
      };
      if (dates.length > 1) return '';
      return firstOf('date');
    }(),
    if ({
          for (final page in usable)
            if ('${page['date'] ?? ''}'.trim().isNotEmpty)
              '${page['date']}'.trim(),
        }.length >
        1)
      'date_candidates': [
        for (final page in usable)
          if ('${page['date'] ?? ''}'.trim().isNotEmpty)
            {'date': '${page['date']}'.trim(), 'page': page['page']},
      ],
    if ({
          for (final page in usable)
            if ('${page['date'] ?? ''}'.trim().isNotEmpty)
              '${page['date']}'.trim(),
        }.length >
        1)
      'date_status': 'pending',
    'hospital': firstOf('hospital'),
    'items': items,
    'findings': _joinUnique(
      usable.map((page) => '${page['findings'] ?? ''}'),
      4000,
    ),
    'lesion': firstLesion == null
        ? firstOf('lesion')
        : '${firstLesion['location'] ?? ''}'.trim().isEmpty
        ? firstOf('lesion')
        : '${firstLesion['location']}'.trim(),
    'size1': firstLesion == null
        ? firstOf('size1')
        : '${firstLesion['size1'] ?? ''}'.trim(),
    'size2': firstLesion == null
        ? firstOf('size2')
        : '${firstLesion['size2'] ?? ''}'.trim(),
    'birads': firstOf('birads'),
    'modality': firstOf('modality'),
    'site': firstOf('site'),
    'follow_up': _joinUnique(
      usable.map((page) => '${page['follow_up'] ?? ''}'),
      80,
      separator: '；',
    ),
    'change_words': _joinUnique(
      usable.map((page) => '${page['change_words'] ?? ''}'),
      120,
      separator: '；',
    ),
    'terms': terms,
    'lesions': lesions,
  };
  normalizeRecognizedReport(merged);
  return merged;
}

/// 确认和报告详情里要能看到每一页留下的要点。不是化验单时不展示猜测的所见。
List<String> recognizedDetailLines(Json data) {
  if (data['support'] == 'unsupported') return const [];
  final lines = <String>[];
  final head = [data['site'], data['modality']]
      .map((part) => '${part ?? ''}'.trim())
      .where((part) => part.isNotEmpty)
      .join(' · ');
  if (head.isNotEmpty) lines.add(head);
  final lesions = data['lesions'];
  var showedLesion = false;
  if (lesions is List) {
    for (final raw in lesions) {
      if (raw is! Map) continue;
      final location = '${raw['location'] ?? ''}'.trim();
      final size1 = '${raw['size1'] ?? ''}'.trim();
      final size2 = '${raw['size2'] ?? ''}'.trim();
      final note = '${raw['note'] ?? ''}'.trim();
      final bits = [
        if (location.isNotEmpty) location,
        if (size1.isNotEmpty) '长径 $size1 mm',
        if (size2.isNotEmpty) '短径 $size2 mm',
        if (note.isNotEmpty) note,
      ];
      if (bits.isEmpty) continue;
      final line = bits.join('，');
      if (!lines.contains(line)) lines.add(line);
      showedLesion = true;
    }
  }
  if (!showedLesion) {
    final location = '${data['lesion'] ?? ''}'.trim();
    final size1 = '${data['size1'] ?? ''}'.trim();
    final size2 = '${data['size2'] ?? ''}'.trim();
    final bits = [
      if (location.isNotEmpty) location,
      if (size1.isNotEmpty) '长径 $size1 mm',
      if (size2.isNotEmpty) '短径 $size2 mm',
    ];
    if (bits.isNotEmpty) lines.add(bits.join('，'));
  }
  final findings = '${data['findings'] ?? ''}'.trim();
  if (findings.isNotEmpty) {
    for (final part in findings.split('\n')) {
      final text = part.trim();
      if (text.isEmpty || lines.contains(text)) continue;
      lines.add(text);
    }
  }
  final follow = '${data['follow_up'] ?? ''}'.trim();
  if (follow.isNotEmpty) {
    final line = '报告里的复查建议：$follow';
    if (!lines.contains(line)) lines.add(line);
  }
  return lines;
}
