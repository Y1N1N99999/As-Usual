// Run with flutter build apk --target=tool/preview.dart. Android assigns this
// entry point a distinct ID. There is no account, real endpoint or persistent DB.
import 'package:as_usual/domain.dart';
import 'package:as_usual/main.dart' show Home, appTheme;
import 'package:as_usual/record_sync.dart';
import 'package:as_usual/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      theme: appTheme(),
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
      home: Home(preview: PreviewStore()),
    ),
  );
}

class PreviewStore extends RecordStore {
  PreviewStore()
    : super(
        SupabaseClient(
          'https://preview.invalid',
          'preview',
          httpClient: MockClient((_) async => http.Response('', 403)),
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      ) {
    loading = false;
    agendaReady = true;
    currentId = selfId = 'example';
    members = [Member(selfId, uid, '我', '本人', memberColors.first, true)];
    String date(int delta) => day(DateTime.now().add(Duration(days: delta)));
    records = [
      Record(
        'next',
        'reminder',
        {
          'type': '就诊',
          'title': '门诊复查',
          'place': '社区医院',
          'date': date(1),
          'time': '14:30',
        },
        1,
        selfId,
      ),
      for (final delta in [-24, -2])
        Record(
          'doc$delta',
          'doc',
          {
            'date': date(delta),
            'hospital': '示例医院',
            'category': '血常规',
            'title': '血常规',
            'items': [
              {
                'name': '白细胞',
                'value': delta == -2 ? '3.2' : '6.2',
                'unit': '10^9/L',
                'reference': '3.5-9.5',
                if (delta == -2) 'flag': '↓',
              },
              {
                'name': '血红蛋白',
                'value': '137',
                'unit': 'g/L',
                'reference': '130-175',
              },
            ],
          },
          1,
          selfId,
        ),
      Record(
        'question',
        'question',
        {'date': date(-2), 'done': false, 'text': '下次复查需要带哪些报告？'},
        1,
        selfId,
      ),
      Record(
        'history',
        'visit',
        {
          'title': '上次就诊',
          'date': date(-24),
          'manual': true,
          'doc_ids': ['doc-24'],
        },
        1,
        selfId,
      ),
    ];
  }
  @override
  bool get isPreview => true;
  @override
  String get uid => 'preview';
  @override
  Future<void> refresh() async {}
  @override
  Future<void> refreshStatus() async {}
  @override
  Future<List<ScheduleTemplate>> loadScheduleTemplates([
    String? memberId,
  ]) async => List.of(_templates);
  final _templates = <ScheduleTemplate>[];
  @override
  Future<void> saveScheduleTemplates(
    List<ScheduleTemplate> items, [
    String? memberId,
  ]) async {
    _templates
      ..clear()
      ..addAll(items);
  }

  @override
  Future<String> save(
    String kind,
    Json data, {
    Record? old,
    String? memberId,
    String? id,
  }) async {
    final record = Record(
      old?.id ?? id ?? const Uuid().v4(),
      kind,
      data,
      (old?.revision ?? 0) + 1,
      selfId,
    );
    records = mergeRecords(records, [record]);
    notifyListeners();
    return record.id;
  }

  @override
  Future<void> insertMany(
    String kind,
    List<Json> data, {
    String? memberId,
    List<String>? ids,
  }) async {
    records = [
      ...records,
      for (var i = 0; i < data.length; i++)
        Record(
          ids != null && i < ids.length ? ids[i] : const Uuid().v4(),
          kind,
          data[i],
          1,
          selfId,
        ),
    ];
    notifyListeners();
  }

  @override
  Future<void> delete(Record r) async {
    records = dropRecordIds(records, [r.id]);
    notifyListeners();
  }
}
