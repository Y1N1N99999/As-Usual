import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'domain.dart';

class Notifications {
  final plugin=FlutterLocalNotificationsPlugin();
  bool ready=false;
  int generation=0;
  Future<void> queue=Future.value();
  Future<void> serial(Future<void> Function() task){final next=queue.then((_)=>task());queue=next.catchError((_){ });return next;}
  String? pendingId;
  void Function(String)? onOpen;
  Future<void> init() async {
    tzdata.initializeTimeZones();
    final zone=await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
    await plugin.initialize(const InitializationSettings(
      android:AndroidInitializationSettings('ic_stat_record'),
      iOS:DarwinInitializationSettings(requestAlertPermission:false,requestBadgePermission:false,requestSoundPermission:false)),
      onDidReceiveNotificationResponse:(r){if(r.payload!=null){pendingId=r.payload;onOpen?.call(r.payload!);}});
    final launch=await plugin.getNotificationAppLaunchDetails();
    if(launch?.didNotificationLaunchApp??false) pendingId=launch?.notificationResponse?.payload;
    ready=true;
  }
  Future<bool> request() async {
    final a=plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if(a!=null) return await a.requestNotificationsPermission()??false;
    final i=plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return await i?.requestPermissions(alert:true,badge:true,sound:true)??false;
  }
  Future<void> sync(List<Record> reminders) {
    final current=++generation;
    return serial(() async {
    if(!ready||current!=generation)return;
    final zone=await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
    final notices = localNotices(reminders, DateTime.now());
    // 限制 60 条，避免超过 iOS 的 64 条预约限制。同步后重新建立预约。
    await plugin.cancelAll();
    const appointment = NotificationDetails(
      android: AndroidNotificationDetails('appointments', '日程提醒', channelDescription: '检查、治疗和用药安排', importance: Importance.high, priority: Priority.high, visibility: NotificationVisibility.private),
      iOS: DarwinNotificationDetails(),
    );
    const prep = NotificationDetails(
      android: AndroidNotificationDetails('visit_prep', '就诊准备', channelDescription: '看病前提醒你看准备清单', importance: Importance.high, priority: Priority.high, visibility: NotificationVisibility.private),
      iOS: DarwinNotificationDetails(),
    );
    for (var i = 0; i < notices.length; i++) {
      if (current != generation) return;
      final n = notices[i];
      final when = tz.TZDateTime(tz.local, n.when.year, n.when.month, n.when.day, n.when.hour, n.when.minute);
      await plugin.zonedSchedule(
        i + 1,
        n.title,
        n.body,
        when,
        n.payload.startsWith('prep:') ? prep : appointment,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: n.payload,
      );
    }
    });
  }
  Future<void> clear() {generation++;pendingId=null;return serial(() async {if(ready)await plugin.cancelAll();});}
}
