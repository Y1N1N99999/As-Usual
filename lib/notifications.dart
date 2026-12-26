import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'domain.dart';
import 'ui_common.dart';

final notifications = Notifications();

class Notifications {
  final plugin = FlutterLocalNotificationsPlugin();
  bool ready = false;
  int generation = 0;
  int? _scheduled;

  Future<void> queue = Future.value();
  Future<void> serial(Future<void> Function() task) {
    final next = queue.then((_) => task());
    queue = next.catchError((_) {});
    return next;
  }

  String? pendingId;
  void Function(String)? onOpen;

  Future<void> init() async {
    tzdata.initializeTimeZones();
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
    await plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_record'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload != null) {
          pendingId = r.payload;
          onOpen?.call(r.payload!);
        }
      },
    );
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false)
      pendingId = launch?.notificationResponse?.payload;
    ready = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<bool> notificationsEnabled() async {
    final android = _android;
    if (android != null)
      return await android.areNotificationsEnabled() ?? false;
    final ios = plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) return (await ios.checkPermissions())?.isEnabled ?? false;
    return false;
  }

  Future<bool> request() async {
    final android = _android;
    if (android != null)
      return await android.requestNotificationsPermission() ?? false;
    final ios = plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;
  }

  /// null：这个平台不用精确闹钟。false：还没允许，提醒可能晚一点。
  Future<bool?> exactAlarmsAllowed() async {
    final android = _android;
    if (android == null) return null;
    return await android.canScheduleExactNotifications() ?? false;
  }

  Future<bool> requestExactAlarms() async {
    final android = _android;
    if (android == null) return true;
    await android.requestExactAlarmsPermission();
    return await android.canScheduleExactNotifications() ?? false;
  }

  Future<AndroidScheduleMode> _scheduleMode() async {
    final exact = await exactAlarmsAllowed();
    if (exact == true) return AndroidScheduleMode.exactAllowWhileIdle;
    return AndroidScheduleMode.inexactAllowWhileIdle;
  }

  Future<void> sync(List<Record> reminders) {
    final current = ++generation;
    return serial(() async {
      if (!ready || current != generation) return;
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      final notices = localNotices(reminders, DateTime.now());
      var mode = await _scheduleMode();
      final key = Object.hash(
        zone.identifier,
        mode,
        Object.hashAll(
          notices.map((n) => Object.hash(n.when, n.title, n.body, n.payload)),
        ),
      );
      if (_scheduled == key) return;
      _scheduled = null;
      await plugin.cancelAll();
      const appointment = NotificationDetails(
        android: AndroidNotificationDetails(
          'appointments_v2',
          '日程提醒',
          channelDescription: '检查、治疗和用药安排',
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          category: AndroidNotificationCategory.reminder,
        ),
        iOS: DarwinNotificationDetails(),
      );
      const prep = NotificationDetails(
        android: AndroidNotificationDetails(
          'visit_pack',
          '就诊准备',
          channelDescription: '看病前提醒你打开就诊包',
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          category: AndroidNotificationCategory.reminder,
        ),
        iOS: DarwinNotificationDetails(),
      );
      for (var i = 0; i < notices.length; i++) {
        if (current != generation) return;
        final n = notices[i];
        final when = tz.TZDateTime(
          tz.local,
          n.when.year,
          n.when.month,
          n.when.day,
          n.when.hour,
          n.when.minute,
        );
        Future<void> schedule(AndroidScheduleMode use) => plugin.zonedSchedule(
          i + 1,
          n.title,
          n.body,
          when,
          n.payload.startsWith('prep:') ? prep : appointment,
          androidScheduleMode: use,
          payload: n.payload,
        );
        try {
          await schedule(mode);
        } catch (_) {
          if (mode == AndroidScheduleMode.inexactAllowWhileIdle) rethrow;
          mode = AndroidScheduleMode.inexactAllowWhileIdle;
          await schedule(mode);
        }
      }
      if (current == generation) _scheduled = key;
    });
  }

  Future<void> clear() {
    generation++;
    pendingId = null;
    _scheduled = null;
    return serial(() async {
      if (ready) await plugin.cancelAll();
    });
  }
}

/// 保存复查或门诊后调用。已经允许过就不会再问。
Future<bool> promptClinicNotifications(BuildContext context) async {
  var changed = false;
  if (!notifications.ready || !context.mounted) return changed;
  if (!await notifications.notificationsEnabled()) {
    if (!context.mounted) return changed;
    final go = await confirm(
      context,
      '开启看病提醒？',
      '复查和门诊会在看病前三天、前一天，以及到点提醒你。提醒会出现在锁屏和通知栏，不用开着 App。',
      ok: '允许通知',
    );
    if (!go || !context.mounted) return changed;
    final ok = await notifications.request();
    if (ok) {
      changed = true;
      notifications._scheduled = null;
    }
    if (!ok) {
      if (context.mounted) message(context, '还没有通知权限。可以稍后在设置里点“开启日程提醒”。');
      return changed;
    }
  }
  if (!context.mounted) return changed;
  final exact = await notifications.exactAlarmsAllowed();
  if (!context.mounted) return changed;
  if (exact == false) {
    final go = await confirm(
      context,
      '准点提醒',
      '手机可能会把提醒往后推。允许“闹钟和提醒”后，看病提醒会尽量准点。不允也可以，提醒仍会响，只是可能晚一点。',
      ok: '去允许',
    );
    if (go) {
      await notifications.requestExactAlarms();
      changed = true;
    }
  }
  return changed;
}
