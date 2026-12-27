import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'domain.dart';
import 'record_sync.dart';

/// 报告原件路径：所有者/家人/文件；录音路径：录音人/文件。两个桶都是私有的。
const originalsBucket = 'originals';
const recordingsBucket = 'recordings';
const memberColors = [
  '#1E6A72',
  '#B4613E',
  '#4F63B0',
  '#86569F',
  '#3F8A5C',
  '#9A7A2E',
];

class Member {
  Member(
    this.id,
    this.owner,
    this.name,
    this.relation,
    this.color,
    this.isSelf,
  );
  factory Member.fromJson(Json j) => Member(
    '${j['id']}',
    '${j['owner']}',
    '${j['name']}',
    '${j['relation'] ?? '其他'}',
    '${j['color'] ?? memberColors.first}',
    j['is_self'] == true,
  );
  final String id, owner, name, relation, color;
  final bool isSelf;
}

class Share {
  Share(this.json);
  final Json json;
  String get id => '${json['id']}';
  String get memberId => '${json['member_id']}';
  String get owner => '${json['owner']}';
  String? get grantee => json['grantee'] as String?;
  String get label => '${json['label']}';
  String get perm => '${json['perm']}';
  String get status => '${json['status']}';
  bool get remind => json['remind'] != false;
  bool get notify => json['notify'] != false;
}

class PlanStatus {
  PlanStatus(this.json);
  final Json json;
  bool get family => json['family'] == true;
  DateTime? get until => DateTime.tryParse('${json['until'] ?? ''}')?.toLocal();
  int get ocrUsed => (json['ocr_used'] as num?)?.toInt() ?? 0;
  int? get ocrLimit => (json['ocr_limit'] as num?)?.toInt();
  int get visitUsed => (json['visit_used'] as num?)?.toInt() ?? 0;
  int get visitLimit => (json['visit_limit'] as num?)?.toInt() ?? 0;
  int get storageUsed => (json['storage_used'] as num?)?.toInt() ?? 0;
  int get storageLimit => (json['storage_limit'] as num?)?.toInt() ?? 0;
  int? get recordingUsed => json['recording_used'] is num
      ? (json['recording_used'] as num).toInt()
      : null;
  int? get recordingLimit => json['recording_limit'] is num
      ? (json['recording_limit'] as num).toInt()
      : null;
}

class Activity {
  Activity(this.json);
  final Json json;
  int get id => (json['id'] as num).toInt();
  String get memberId => '${json['member_id']}';
  String? get actor => json['actor'] as String?;
  String get kind => '${json['kind']}';
  String get title => '${json['title']}';

  /// 新动态才有。旧数据没有这一列时为 null，点进去只切换到这位家人。
  String? get recordId {
    final v = json['record_id'];
    if (v == null) return null;
    final s = '$v';
    return s.isEmpty || s == 'null' ? null : s;
  }

  DateTime get at =>
      DateTime.tryParse('${json['created_at']}')?.toLocal() ?? DateTime.now();
}

class _RecordEvent {
  _RecordEvent.delete(this.id) : record = null;
  _RecordEvent.upsert(Record incoming) : id = incoming.id, record = incoming;
  final String id;
  final Record? record;
}

class RecordStore extends ChangeNotifier {
  RecordStore(this.client);
  final SupabaseClient client;
  static const _secure = FlutterSecureStorage();

  List<Record> records = [];
  List<Member> members = [];
  List<Share> shares = [];
  List<Activity> activity = [];
  PlanStatus status = PlanStatus(const {});
  String selfId = '';
  String currentId = '';
  int lastSeenActivity = 0;
  bool loading = true;
  bool agendaReady = false;
  bool _profilesReady = false;
  bool _hasAgenda = false;
  void _publishAgenda() {
    if (_profilesReady &&
        _hasAgenda &&
        loading &&
        !agendaReady &&
        _startup != null) {
      agendaReady = true;
      notifyListeners();
    }
  }

  String? error;
  final subs = <StreamSubscription>[];
  bool _resolvingPendingUploads = false;
  RecordCursor? _recordCursor;
  DateTime? _tombstoneCursor;
  String? _tombstoneId;
  RealtimeChannel? _recordsChannel;
  bool _recordSyncing = false;
  final List<_RecordEvent> _pendingRecordEvents = [];

  String get uid => client.auth.currentUser!.id;
  bool get isPreview => false;
  bool get isFamily => status.family;

  Member? memberById(String id) => members.where((m) => m.id == id).firstOrNull;
  // 根据医疗记录 ID 查找记录
  Record? byId(String id) => records.where((r) => r.id == id).firstOrNull;
  Member get self =>
      memberById(selfId) ??
      Member(selfId, uid, '我', '本人', memberColors.first, true);

  /// 顶部能切换到的家人：家庭版是自己的全部家人；免费版只有自己。别人邀请我看的家人始终可见。
  List<Member> get visibleMembers =>
      [
        for (final m in members)
          if (m.owner != uid || m.isSelf || isFamily) m,
      ]..sort(
        (a, b) => a.isSelf
            ? -1
            : (b.isSelf ? 1 : (a.owner == uid ? (b.owner == uid ? 0 : -1) : 1)),
      );

  Member get current =>
      visibleMembers.where((m) => m.id == currentId).firstOrNull ?? self;

  /// 日程页选了“全家”时，新增必须先选人。
  bool familyOverview = false;

  String displayName(Member m) {
    if (m.owner == uid && m.isSelf) return m.name;
    if (m.owner != uid && (m.name == '我' || m.isSelf)) {
      return m.relation.trim().isEmpty ? '家人' : m.relation;
    }
    return m.name;
  }

  /// 当前家人是不是别人邀请我看的（不是我自己管的）。
  bool get viewingShared => current.owner != uid;

  /// 当前家人我能不能改：自己管的能改；被邀请的看权限。
  bool canEdit([String? memberId]) {
    final m = memberById(memberId ?? current.id);
    if (m == null) return false;
    if (m.owner == uid) return m.isSelf || isFamily;
    return shares.any(
      (s) =>
          s.memberId == m.id &&
          s.grantee == uid &&
          s.status == 'active' &&
          s.perm == 'edit',
    );
  }

  /// 当前家人的记录，按日期和时间从新到旧。
  List<Record> of(String kind, {String? member}) {
    final id = member ?? current.id;
    return records.where((r) => r.kind == kind && r.memberId == id).toList()
      ..sort((a, b) => byDateTime(b, a));
  }

  /// 所有能看到的家人的记录（全家日程用）。
  List<Record> ofVisible(String kind) {
    final ids = visibleMembers.map((m) => m.id).toSet();
    return records
        .where((r) => r.kind == kind && ids.contains(r.memberId))
        .toList()
      ..sort(byDateTime);
  }

  /// 需要在本机提醒的日程：自己管的家人，加上我“可以帮忙改”且开了提醒的家人。
  List<Record> get remindersForThisPhone {
    final ids = <String>{
      for (final m in visibleMembers)
        if (m.owner == uid) m.id,
      for (final s in shares)
        if (s.grantee == uid &&
            s.status == 'active' &&
            s.perm == 'edit' &&
            s.remind)
          s.memberId,
    };
    return records
        .where((r) => r.kind == 'reminder' && ids.contains(r.memberId))
        .toList();
  }

  /// 被邀请的家人若关掉了「新报告提醒」，这里不再算进未读。
  bool activityVisible(Activity a) {
    if (a.actor == uid) return false;
    final silenced = shares.any(
      (s) =>
          s.grantee == uid &&
          s.status == 'active' &&
          s.memberId == a.memberId &&
          !s.notify,
    );
    return !silenced;
  }

  int get unseenActivity => activity
      .where((a) => a.id > lastSeenActivity && activityVisible(a))
      .length;

  Future<void>? _startup, _refreshing;
  bool _disposed = false;
  bool get hasListenersForReminders => !_disposed && hasListeners;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> start() =>
      _startup ??= _start().whenComplete(() => _startup = null);

  Future<void> _start() async {
    final timer = Stopwatch()..start();
    _profilesReady = false;
    _hasAgenda = false;
    try {
      final init = await Future.wait<Object?>([
        client.rpc('ensure_self'),
        _secure.read(key: 'current_member_$uid'),
        _secure.read(key: 'seen_activity_$uid'),
        _latestDeletion(),
      ]);
      if (_disposed) return;
      selfId = '${init[0]}';
      currentId = init[1] as String? ?? selfId;
      lastSeenActivity = int.tryParse(init[2] as String? ?? '') ?? 0;
      _listenRecords();
      // Resolve permissions and the selected profile before exposing any data.
      final profiles = Future.wait([_profiles(), refreshStatus()]).then((_) {
        _profilesReady = true;
        _publishAgenda();
      });
      await Future.wait([
        _syncRecords(full: true, boundary: init[3] as Json),
        profiles,
      ]);
      agendaReady = true;
      if (_disposed) return;
      error = null;
      if (kDebugMode) debugPrint('[perf] ready ${timer.elapsedMilliseconds}ms');
      if (subs.isEmpty) {
        subs.add(
          client.from('members').stream(primaryKey: ['id']).listen((rows) {
            members = rows.map(Member.fromJson).toList();
            notifyListeners();
          }, onError: (_) {}),
        );
        subs.add(
          client.from('shares').stream(primaryKey: ['id']).listen((rows) {
            shares = rows.map(Share.new).toList();
            notifyListeners();
          }, onError: (_) {}),
        );
      }
      _background();
    } catch (_) {
      // Never present an incomplete snapshot as an empty archive.
      agendaReady = false;
      error = '读取失败，请检查网络后重试';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> _profiles() async {
    final results = await Future.wait([
      client.from('members').select(),
      client.from('shares').select(),
    ]);
    members = results.first.map(Member.fromJson).toList();
    shares = results.last.map(Share.new).toList();
  }

  void _background() {
    unawaited(refreshActivity());
    unawaited(_resolvePendingUploadCleanup().catchError((_) {}));
    unawaited(_resolvePendingOriginalDeletes().catchError((_) {}));
  }

  Future<void> refresh() {
    if (_startup != null) return _startup!;
    if (selfId.isEmpty || subs.isEmpty) {
      loading = true;
      notifyListeners();
      return start();
    }
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    try {
      await Future.wait([
        _syncRecords(full: _recordCursor == null),
        _profiles(),
        refreshStatus(),
      ]);
      error = null;
      loading = false;
      _background();
    } catch (_) {
      error = '读取失败，请检查网络';
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  Future<void> refreshStatus() async {
    try {
      status = PlanStatus(
        Map<String, dynamic>.from(await client.rpc('my_status') as Map),
      );
      notifyListeners();
    } catch (_) {}
  }

  Future<void> refreshActivity() async {
    try {
      final rows = await client
          .from('activity')
          .select()
          .order('id', ascending: false)
          .limit(50);
      activity = rows.map(Activity.new).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> markActivitySeen() async {
    if (activity.isEmpty) return;
    lastSeenActivity = activity
        .map((a) => a.id)
        .reduce((a, b) => a > b ? a : b);
    await _secure.write(key: 'seen_activity_$uid', value: '$lastSeenActivity');
    notifyListeners();
  }

  Future<void> setCurrent(String id) async {
    currentId = id;
    notifyListeners();
    await _secure.write(key: 'current_member_$uid', value: id);
  }

  String _scheduleTemplateKey(String memberId) =>
      'schedule_templates_${uid}_$memberId';

  /// 其他类日程的自存模板，跟当前家人走，只留在这台手机上。
  Future<List<ScheduleTemplate>> loadScheduleTemplates([
    String? memberId,
  ]) async {
    final raw = await _secure.read(
      key: _scheduleTemplateKey(memberId ?? current.id),
    );
    return decodeScheduleTemplates(raw);
  }

  Future<void> saveScheduleTemplates(
    List<ScheduleTemplate> items, [
    String? memberId,
  ]) async {
    await _secure.write(
      key: _scheduleTemplateKey(memberId ?? current.id),
      value: encodeScheduleTemplates(items),
    );
  }

  /// 新建或修改，返回记录 id。新建时默认属于当前家人。
  ///
  /// [id] 允许调用方预先生成稳定 ID。网络超时导致插入结果不确定时，
  /// 会按这个 ID 回查，避免误删一条可能已经提交成功的记录所引用的原件。
  Future<String> save(
    String kind,
    Json data, {
    Record? old,
    String? memberId,
    String? id,
  }) async {
    final timer = Stopwatch()..start();
    final recordId = old?.id ?? id ?? const Uuid().v4();
    final target = old?.memberId ?? memberId ?? current.id;
    final Json confirmed;
    if (old == null) {
      Json? inserted;
      try {
        inserted = await client
            .from('records')
            .insert({
              'id': recordId,
              'member_id': target,
              'kind': kind,
              'data': data,
            })
            .select()
            .single();
      } catch (error, stack) {
        // The insert may have committed even when the response was lost.
        // Verify the stable ID before permitting cleanup of any originals.
        try {
          inserted = await client
              .from('records')
              .select()
              .eq('id', recordId)
              .maybeSingle();
        } catch (_) {
          throw RecordSaveOutcomeUnknown(recordId);
        }
        if (inserted == null ||
            inserted['kind'] != kind ||
            inserted['member_id'] != target) {
          Error.throwWithStackTrace(error, stack);
        }
      }
      confirmed = inserted;
    } else {
      final rows = await client
          .from('records')
          .update({'data': data})
          .eq('id', old.id)
          .eq('revision', old.revision)
          .select();
      if (rows.isEmpty) throw StateError('这条记录已在另一台设备修改或删除。请刷新后重新编辑。');
      confirmed = rows.single;
    }
    _accept([Record.fromJson(confirmed)]);
    if (kDebugMode) debugPrint('[perf] save ${timer.elapsedMilliseconds}ms');
    return recordId;
  }

  // Apply acknowledged changes immediately, then replay them if a snapshot
  // was in flight. Only a completed page advances the incremental cursor.
  void _accept(List<Record> rows) {
    if (_recordSyncing)
      _pendingRecordEvents.addAll(rows.map(_RecordEvent.upsert));
    records = mergeRecords(records, rows);
    notifyListeners();
  }

  Future<void> delete(Record r) async {
    final paths = filesOf(
      r,
    ).map((f) => '${f['path'] ?? ''}').where((p) => p.isNotEmpty).toList();
    final rows = await client
        .from('records')
        .delete()
        .eq('id', r.id)
        .eq('revision', r.revision)
        .select('id');
    if (rows.isEmpty) throw StateError('记录已发生变化，请刷新后再删除');
    if (_recordSyncing) _pendingRecordEvents.add(_RecordEvent.delete(r.id));
    records = dropRecordIds(records, [r.id]);
    notifyListeners();
    if (paths.isNotEmpty) {
      try {
        await removeFilesChecked(originalsBucket, paths);
      } catch (e, st) {
        debugPrint(
          '[ASUSUAL][STORAGE] DELETE_ORIGINAL_FAILED paths=${paths.length} error=$e',
        );
        debugPrintStack(stackTrace: st);
        await rememberUploadCleanup(recordId: r.id, paths: paths);
      }
    }
  }

  Future<void> insertMany(
    String kind,
    List<Json> data, {
    String? memberId,
    List<String>? ids,
  }) async {
    final m = memberId ?? current.id;
    if (data.isEmpty) return;
    final recordIds = [
      for (var i = 0; i < data.length; i++)
        if (ids != null && i < ids.length && ids[i].trim().isNotEmpty)
          ids[i]
        else
          const Uuid().v4(),
    ];
    List<Map<String, dynamic>> confirmed;
    try {
      final rows = await client.from('records').insert([
        for (var i = 0; i < data.length; i++)
          {
            'id': recordIds[i],
            'member_id': m,
            'kind': kind,
            'data': data[i],
          },
      ]).select();
      confirmed = [
        for (final row in rows) Map<String, dynamic>.from(row as Map),
      ];
    } catch (error, stack) {
      // A lost response after commit must reuse the same IDs on retry.
      try {
        confirmed = [];
        for (final id in recordIds) {
          final row = await client
              .from('records')
              .select()
              .eq('id', id)
              .maybeSingle();
          if (row == null) {
            confirmed = [];
            break;
          }
          confirmed.add(Map<String, dynamic>.from(row));
        }
      } catch (_) {
        throw RecordSaveOutcomeUnknown(recordIds.first);
      }
      final matched =
          confirmed.length == recordIds.length &&
          confirmed.every(
            (row) =>
                row['kind'] == kind &&
                '${row['member_id']}' == m &&
                recordIds.contains('${row['id']}'),
          );
      if (!matched) Error.throwWithStackTrace(error, stack);
    }
    _accept(confirmed.map(Record.fromJson).toList());
  }

  String get _pendingUploadCleanupKey => 'pending_upload_cleanup_$uid';

  /// 将清理任务保存在本机。网络中断时，后续刷新记录列表会自动判断是否仍被记录引用。
  Future<void> rememberUploadCleanup({
    String? recordId,
    required List<String> paths,
  }) async {
    final cleanPaths = paths.where((p) => p.trim().isNotEmpty).toSet().toList();
    if (cleanPaths.isEmpty) return;
    try {
      final raw = await _secure.read(key: _pendingUploadCleanupKey);
      final entries = raw == null
          ? <Map<String, dynamic>>[]
          : (jsonDecode(raw) as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
      entries.removeWhere(
        (e) =>
            e['record_id'] == recordId &&
            (e['paths'] as List).toSet().containsAll(cleanPaths),
      );
      entries.add({'record_id': recordId, 'paths': cleanPaths});
      await _secure.write(
        key: _pendingUploadCleanupKey,
        value: jsonEncode(entries),
      );
    } catch (e, st) {
      debugPrint(
        '[ASUSUAL][STORAGE] PENDING_CLEANUP_QUEUE_WRITE_FAILED error=$e',
      );
      debugPrintStack(stackTrace: st);
    }
  }

  Future<void> _resolvePendingUploadCleanup() async {
    if (_resolvingPendingUploads) return;
    _resolvingPendingUploads = true;
    try {
      final raw = await _secure.read(key: _pendingUploadCleanupKey);
      if (raw == null || raw.isEmpty) return;
      final entries = (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final pending = <Map<String, dynamic>>[];

      for (final entry in entries) {
        final recordId = entry['record_id'] as String?;
        final paths = (entry['paths'] as List? ?? const [])
            .map((p) => '$p')
            .where((p) => p.isNotEmpty)
            .toList();
        if (paths.isEmpty) continue;

        final record = recordId == null
            ? null
            : records.where((r) => r.id == recordId).firstOrNull;
        final referenced = record == null
            ? <String>{}
            : filesOf(record).map((f) => '${f['path'] ?? ''}').toSet();
        final pathsToRemove = record == null
            ? paths
            : paths.where((p) => !referenced.contains(p)).toList();

        if (pathsToRemove.isNotEmpty) {
          try {
            await removeFilesChecked(originalsBucket, pathsToRemove);
          } catch (e, st) {
            debugPrint(
              '[ASUSUAL][STORAGE] PENDING_CLEANUP_FAILED record=$recordId paths=${pathsToRemove.length} error=$e',
            );
            debugPrintStack(stackTrace: st);
            pending.add({'record_id': recordId, 'paths': pathsToRemove});
          }
        }
      }

      if (pending.isEmpty) {
        await _secure.delete(key: _pendingUploadCleanupKey);
      } else {
        await _secure.write(
          key: _pendingUploadCleanupKey,
          value: jsonEncode(pending),
        );
      }
    } catch (e, st) {
      debugPrint('[ASUSUAL][STORAGE] PENDING_CLEANUP_RESOLVE_FAILED error=$e');
      debugPrintStack(stackTrace: st);
    } finally {
      _resolvingPendingUploads = false;
    }
  }

  /// 上传前问云端：这位家人的原件空间还够不够。失败时返回 null，调用方再用本机缓存的额度。
  Future<Map<String, dynamic>?> originalSpace(int bytes) async {
    try {
      final result = await client.rpc(
        'check_original_upload',
        params: {'p_member_id': current.id, 'p_size': bytes},
      );
      return Map<String, dynamic>.from(result as Map);
    } catch (_) {
      return null;
    }
  }

  /// 原件存到这位家人的所有者名下；录音存到录音人自己名下。
  Future<String> upload(
    String bucket,
    Uint8List bytes, {
    required String contentType,
    required String ext,
    String? memberId,
  }) async {
    if (bytes.isEmpty) throw StateError('文件内容为空，请重新选择文件。');

    if (bucket == recordingsBucket) {
      const maxRecordingBytes = 200 * 1024 * 1024;
      if (bytes.length > maxRecordingBytes) {
        throw StateError('一段录音不能超过 200 MB。');
      }
      try {
        final result = await client.rpc(
          'check_recording_upload',
          params: {'p_size': bytes.length},
        );
        final check = Map<String, dynamic>.from(result as Map);
        if (check['allowed'] != true) {
          throw StateError('看病录音的云端空间已经用完了。这段先留在这台手机上，删掉不需要的录音后再上传。');
        }
      } on StateError {
        rethrow;
      } catch (_) {
        // 额度函数还没部署时不拦住录音。策略部署后仍会拒绝超额上传。
      }
    }

    Member? m;
    if (bucket == originalsBucket) {
      const maxOriginalBytes = 20 * 1024 * 1024;
      const allowedTypes = {
        'image/jpeg',
        'image/png',
        'image/webp',
        'application/pdf',
      };
      if (bytes.length > maxOriginalBytes)
        throw StateError('单个报告文件不能超过 20 MB，请选择较小的文件。');
      if (!allowedTypes.contains(contentType))
        throw StateError('暂不支持这种报告文件格式，请选择 JPG、PNG、WebP 图片或 PDF。');
      m = memberById(memberId ?? current.id);
      if (m == null) throw StateError('当前家人资料已变化，请刷新后重新选择报告。');

      // 在上传前读取这位家人的实际云端额度。RLS 仍会在真正写入时再次兜底。
      final result = await client.rpc(
        'check_original_upload',
        params: {'p_member_id': m.id, 'p_size': bytes.length},
      );
      final check = Map<String, dynamic>.from(result as Map);
      if (check['allowed'] != true) {
        final remaining = (check['remaining'] as num?)?.toInt() ?? 0;
        final remainingMb = (remaining / (1024 * 1024)).floor();
        throw StateError('云端原件空间不足，目前约剩余 $remainingMb MB。请删除不需要的原件或开通家庭版。');
      }
    }

    late final String path;
    if (bucket == originalsBucket) {
      final ownerMember = m!;
      path = '${ownerMember.owner}/${ownerMember.id}/${const Uuid().v4()}.$ext';
    } else {
      path = '$uid/${const Uuid().v4()}.$ext';
    }
    try {
      await client.storage
          .from(bucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: false),
          );
      return path;
    } catch (uploadError, uploadStack) {
      // 明确的权限/格式/大小拒绝不会创建对象，不需要做删除请求。
      final detail = uploadError.toString().toLowerCase();
      final isRowPolicyRejection = detail.contains('row-level security');
      if (isRowPolicyRejection && bucket == recordingsBucket) {
        try {
          final result = await client.rpc(
            'check_recording_upload',
            params: {'p_size': bytes.length},
          );
          final check = Map<String, dynamic>.from(result as Map);
          if (check['allowed'] != true) {
            throw StateError('看病录音的云端空间已经用完了。这段先留在这台手机上，删掉不需要的录音后再上传。');
          }
        } on StateError {
          rethrow;
        } catch (_) {}
      }
      if (isRowPolicyRejection && bucket == originalsBucket && m != null) {
        // RLS 同时承担最终额度兜底。若刚好有并发上传，重新查一次额度，
        // 尽量把“额度刚刚用尽”和“确实没有编辑权限”区分开。
        try {
          final result = await client.rpc(
            'check_original_upload',
            params: {'p_member_id': m.id, 'p_size': bytes.length},
          );
          final check = Map<String, dynamic>.from(result as Map);
          if (check['allowed'] != true) {
            final remaining = (check['remaining'] as num?)?.toInt() ?? 0;
            final remainingMb = (remaining / (1024 * 1024)).floor();
            throw StateError('云端原件空间不足，目前约剩余 $remainingMb MB。请删除不需要的原件或开通家庭版。');
          }
        } on StateError {
          rethrow;
        } catch (_) {
          // 额度复查本身失败时保留原始 Storage 错误，不猜测失败原因。
        }
      }

      final definitelyRejected =
          isRowPolicyRejection ||
          detail.contains('permission denied') ||
          detail.contains('not authorized') ||
          detail.contains('forbidden') ||
          detail.contains('payload too large') ||
          detail.contains('file size limit') ||
          detail.contains('entity too large') ||
          detail.contains('bucket not found') ||
          detail.contains('no such bucket') ||
          detail.contains('413');
      if (definitelyRejected)
        Error.throwWithStackTrace(uploadError, uploadStack);

      // 网络在服务端完成写入后断开时，uploadBinary 可能抛错但对象已经存在。
      // 尝试按本次唯一对象路径回滚；若回滚也失败，交给上层显示清理未完成。
      try {
        await removeFilesChecked(bucket, [path]);
      } catch (cleanupError, cleanupStack) {
        debugPrint(
          '[ASUSUAL][STORAGE] UPLOAD_AND_ROLLBACK_FAILED path=$path uploadError=$uploadError cleanupError=$cleanupError',
        );
        debugPrintStack(stackTrace: uploadStack);
        debugPrintStack(stackTrace: cleanupStack);
        throw UploadCleanupPending(path, uploadError, cleanupError);
      }
      Error.throwWithStackTrace(uploadError, uploadStack);
    }
  }

  Future<String> signedUrl(String bucket, String path, {int seconds = 300}) =>
      client.storage.from(bucket).createSignedUrl(path, seconds);

  Future<Uint8List> download(String bucket, String path) =>
      client.storage.from(bucket).download(path);

  /// 严格删除：供上传回滚使用。失败必须抛出，调用方才能提示用户并记录清理未完成。
  Future<void> removeFilesChecked(String bucket, List<String> paths) async {
    if (paths.isEmpty) return;
    await client.storage.from(bucket).remove(paths);
  }

  /// 尽力删除：保留既有删除流程的行为，但记录清理失败，便于诊断。
  Future<void> removeFiles(String bucket, List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await removeFilesChecked(bucket, paths);
    } catch (e, st) {
      debugPrint(
        '[ASUSUAL][STORAGE] REMOVE_FAILED bucket=$bucket paths=${paths.length} error=$e',
      );
      debugPrintStack(stackTrace: st);
    }
  }

  String get _pendingOriginalDeleteKey => 'pending_original_delete_$uid';

  Future<List<Map<String, dynamic>>> _readPendingOriginalDeletes() async {
    try {
      final raw = await _secure.read(key: _pendingOriginalDeleteKey);
      if (raw == null || raw.isEmpty) return [];
      return [
        for (final e in jsonDecode(raw) as List)
          Map<String, dynamic>.from(e as Map),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _writePendingOriginalDeletes(
    List<Map<String, dynamic>> entries,
  ) async {
    await _secure.write(
      key: _pendingOriginalDeleteKey,
      value: jsonEncode(entries),
    );
  }

  Future<void> _resolvePendingOriginalDeletes() async {
    final pending = await _readPendingOriginalDeletes();
    if (pending.isEmpty) return;
    final left = <Map<String, dynamic>>[];
    for (final task in pending) {
      final recordId = '${task['record_id'] ?? ''}';
      final path = '${task['path'] ?? ''}';
      final record = records.where((r) => r.id == recordId).firstOrNull;
      if (path.isEmpty) continue;
      if (record == null) {
        left.add(task);
        continue;
      }
      final files = filesOf(record);
      if (!files.any((f) => '${f['path']}' == path)) continue;
      try {
        await save('doc', {
          ...record.data,
          'files': [
            for (final f in files)
              if ('${f['path']}' != path) f,
          ],
        }, old: record);
      } catch (_) {
        left.add(task);
      }
    }
    await _writePendingOriginalDeletes(left);
  }

  /// 删除自己管的所有家人的报告原件，识别出的文字和数字保留。
  Future<({int deleted, int failed, int pending})> deleteAllOriginals() async {
    await _resolvePendingOriginalDeletes();
    var deleted = 0, failed = 0, pending = 0;
    final mine = members.where((m) => m.owner == uid).map((m) => m.id).toSet();
    final tasks = await _readPendingOriginalDeletes();
    for (final r in records.where(
      (r) => r.kind == 'doc' && mine.contains(r.memberId),
    )) {
      if (!canEdit(r.memberId)) {
        failed++;
        continue;
      }
      final files = filesOf(r);
      if (files.isEmpty) continue;
      final kept = <Json>[];
      var removedHere = 0;
      for (final file in files) {
        final path = '${file['path'] ?? ''}';
        if (path.isEmpty) {
          kept.add(file);
          failed++;
          continue;
        }
        try {
          final removed = await client.storage.from(originalsBucket).remove([
            path,
          ]);
          if (removed.isEmpty) {
            kept.add(file);
            pending++;
            continue;
          }
          removedHere++;
          tasks.add({'record_id': r.id, 'path': path, 'revision': r.revision});
        } catch (_) {
          kept.add(file);
          failed++;
        }
      }
      if (kept.length != files.length) {
        try {
          await save('doc', {...r.data, 'files': kept}, old: r);
          deleted += removedHere;
          tasks.removeWhere((t) => t['record_id'] == r.id);
        } catch (_) {
          pending += removedHere;
          await _writePendingOriginalDeletes(tasks);
        }
      }
    }
    await _writePendingOriginalDeletes(tasks);
    return (deleted: deleted, failed: failed, pending: pending);
  }

  ({int members, int files}) ownedOriginalStats() {
    final mine = members.where((m) => m.owner == uid).toList();
    var files = 0;
    for (final r in records.where(
      (r) => r.kind == 'doc' && mine.any((m) => m.id == r.memberId),
    )) {
      files += filesOf(r).length;
    }
    return (members: mine.length, files: files);
  }

  // ───────── 家人 ─────────

  Future<void> addMember(String name, String relation) async {
    final own = members.where((m) => m.owner == uid).length;
    final row = await client
        .from('members')
        .insert({
          'owner': uid,
          'name': name,
          'relation': relation,
          'color': memberColors[own % memberColors.length],
        })
        .select()
        .single();
    await refresh();
    await setCurrent('${row['id']}');
  }

  Future<void> updateMember(Member m, String name, String relation) async {
    await client
        .from('members')
        .update({'name': name, 'relation': relation})
        .eq('id', m.id);
    await refresh();
  }

  /// 删除家人和 Ta 的全部资料（包括报告原件）。
  Future<void> deleteMember(Member m) async {
    final paths = [
      for (final r in records.where(
        (r) => r.memberId == m.id && r.kind == 'doc',
      ))
        for (final f in filesOf(r)) '${f['path']}',
    ];
    await removeFiles(originalsBucket, paths);
    await client.from('members').delete().eq('id', m.id);
    if (currentId == m.id) await setCurrent(selfId);
    await refresh();
  }

  // ───────── 家人一起看 ─────────

  Future<String> createInvite(
    String memberId,
    String label,
    String perm,
  ) async {
    final code =
        '${await client.rpc('create_invite', params: {'p_member': memberId, 'p_label': label, 'p_perm': perm})}';
    await refresh();
    return code;
  }

  Future<void> revokeShare(Share s) async {
    await client
        .from('shares')
        .update({'status': 'revoked', 'code': null})
        .eq('id', s.id);
    await refresh();
  }

  Future<void> setShareFlag(Share s, String field, bool value) async {
    await client.from('shares').update({field: value}).eq('id', s.id);
    await refresh();
  }

  /// 输入家人发来的邀请码，返回能看的家人称呼。
  Future<String> acceptInvite(String code) async {
    final raw = await client.rpc(
      'accept_invite',
      params: {'p_code': code.trim()},
    );
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    if (map['ok'] != true) {
      final error = '${map['error'] ?? 'invalid_code'}';
      throw StateError(
        error == 'own_invite' ? '这是你自己发出的邀请码，要发给家人用。' : '这个码不对、过期了，或者已经用过了。',
      );
    }
    await refresh();
    return '${map['name'] ?? ''}';
  }

  // ───────── 家庭版 ─────────

  Future<DateTime?> redeem(String code) async {
    final raw = await client.rpc(
      'redeem_code',
      params: {'p_code': code.trim()},
    );
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    if (map['ok'] != true) {
      throw StateError('这个码不对、过期了，或者已经用过了。');
    }
    await refreshStatus();
    return DateTime.tryParse('${map['until'] ?? ''}')?.toLocal();
  }

  void _listenRecords() {
    if (_recordsChannel != null) return;
    _recordsChannel = client.channel('records_$uid')
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'records',
        callback: _onRecordChange,
      )
      ..subscribe();
  }

  void _onRecordChange(PostgresChangePayload payload) {
    if (payload.eventType == PostgresChangeEvent.delete) {
      final id = '${payload.oldRecord['id'] ?? ''}';
      if (id.isEmpty) return;
      if (_recordSyncing) {
        _pendingRecordEvents.add(_RecordEvent.delete(id));
      } else {
        records = dropRecordIds(records, [id]);
        notifyListeners();
      }
      return;
    }
    final raw = payload.newRecord;
    if (raw['id'] == null || raw['data'] == null) return;
    final Record record;
    try {
      record = Record.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      return;
    }
    if (_recordSyncing) {
      _pendingRecordEvents.add(_RecordEvent.upsert(record));
      return;
    }
    records = mergeRecords(records, [record]);
    notifyListeners();
  }

  Future<void> _syncRecords({required bool full, Json? boundary}) async {
    _recordSyncing = true;
    try {
      var reload = full || _recordCursor == null;
      if (!reload) {
        try {
          await _pullRecordChanges();
          await _pullTombstones();
        } catch (e) {
          debugPrint('[ASUSUAL][STORE] incremental sync failed: $e');
          reload = true;
        }
      }
      if (reload) {
        // Take the boundary BEFORE the snapshot, so a concurrent deletion
        // is never skipped on the next incremental pull.
        final last = boundary ?? await _latestDeletion();
        records = await _pullAllRecordPages();
        _recordCursor = latestCursor(records);
        _tombstoneCursor = DateTime.tryParse('${last['deleted_at']}')?.toUtc();
        _tombstoneId = last['id'] as String?;
      }
    } finally {
      _applyPendingRecordEvents();
      _recordSyncing = false;
    }
  }

  void _applyPendingRecordEvents() {
    for (final event in _pendingRecordEvents) {
      final incoming = event.record;
      if (incoming == null) {
        records = dropRecordIds(records, [event.id]);
        continue;
      }
      records = mergeRecords(records, [incoming]);
    }
    _pendingRecordEvents.clear();
  }

  Future<List<Record>> _pullAllRecordPages() async {
    final loaded = <Record>[];
    RecordCursor? cursor;
    for (var page = 0; page < 2000; page++) {
      final batch = await _fetchRecordPage(cursor);
      loaded.addAll(batch);
      if (batch.length < recordPageSize) return loaded;
      // Only large accounts need the extra partial read. It never blocks the
      // complete snapshot, nor changes its cursor or notification set.
      if (page == 0 && loading && _startup != null)
        unawaited(_agendaPreview(_startup!));
      final next = cursorOf(batch.last);
      if (next == null || (cursor != null && !cursorIsAfter(next, cursor))) {
        throw StateError('记录分页没有前进');
      }
      cursor = next;
    }
    throw StateError('记录分页没有前进');
  }

  Future<void> _agendaPreview(Future<void> boot) async {
    try {
      const cap = 500;
      final rows = await client
          .from('records')
          .select()
          .eq('kind', 'reminder')
          .limit(cap);
      if (_disposed ||
          !identical(boot, _startup) ||
          !_recordSyncing ||
          rows.length >= cap)
        return;
      records = mergeRecords(records, rows.map(Record.fromJson).toList());
      _hasAgenda = true;
      _publishAgenda();
    } catch (_) {
      /* The complete paginated read remains authoritative. */
    }
  }

  Future<void> _pullRecordChanges() async {
    final start = _recordCursor;
    if (start == null) return;
    var position = start;
    final incoming = <Record>[];
    for (var page = 0; page < 2000; page++) {
      final batch = await _fetchRecordPage(position);
      incoming.addAll(batch);
      if (batch.length < recordPageSize) break;
      final next = cursorOf(batch.last);
      if (next == null || !cursorIsAfter(next, position)) {
        throw StateError('记录分页没有前进');
      }
      position = next;
    }
    if (incoming.isEmpty) return;
    records = mergeRecords(records, incoming);
    final next = latestCursor(incoming);
    if (next != null) _recordCursor = next;
  }

  Future<List<Record>> _fetchRecordPage(RecordCursor? after) async {
    final filter = after == null
        ? client.from('records').select()
        : client
              .from('records')
              .select()
              .or(recordKeysetFilter(after.updatedAt, after.id));
    final rows = await filter
        .order('updated_at', ascending: true)
        .order('id', ascending: true)
        .limit(recordPageSize);
    return [
      for (final row in rows) Record.fromJson(Map<String, dynamic>.from(row)),
    ];
  }

  Future<Json> _latestDeletion() async {
    try {
      final rows = await client
          .from('record_tombstones')
          .select('id, deleted_at')
          .order('deleted_at', ascending: false)
          .order('id', ascending: false)
          .limit(1);
      return rows.isEmpty ? <String, dynamic>{} : rows.single;
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> _pullTombstones() async {
    for (var page = 0; page < 2000; page++) {
      final filter = _tombstoneCursor == null || _tombstoneId == null
          ? client.from('record_tombstones').select('id, deleted_at')
          : client
                .from('record_tombstones')
                .select('id, deleted_at')
                .or(tombstoneKeysetFilter(_tombstoneCursor!, _tombstoneId!));
      final rows = await filter
          .order('deleted_at', ascending: true)
          .order('id', ascending: true)
          .limit(recordPageSize);
      if (rows.isEmpty) return;
      final ids = <String>[];
      for (final row in rows) {
        final id = '${row['id'] ?? ''}';
        final at = DateTime.tryParse('${row['deleted_at'] ?? ''}')?.toUtc();
        if (id.isEmpty || at == null) continue;
        ids.add(id);
        _tombstoneCursor = at;
        _tombstoneId = id;
      }
      records = dropRecordIds(records, ids);
      if (rows.length < recordPageSize) return;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in subs) {
      s.cancel();
    }
    final channel = _recordsChannel;
    _recordsChannel = null;
    if (channel != null) {
      unawaited(client.removeChannel(channel));
    }
    super.dispose();
  }
}
