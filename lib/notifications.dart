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
    final upcoming=reminders.where((r)=>r.data['done']!=true && (reminderDate(r)?.isAfter(DateTime.now())??false)).toList()
      ..sort((a,b)=>reminderDate(a)!.compareTo(reminderDate(b)!));
    // 限制 60 条，避免超过 iOS 的 64 条预约限制。同步后重新建立预约。
    await plugin.cancelAll();
    for(var i=0;i<upcoming.length && i<60;i++) {
      if(current!=generation)return;
      final r=upcoming[i],d=reminderDate(r)!;
      await plugin.zonedSchedule(i+1,'病程记录 · 日程提醒','你有一项安排，请打开 App 查看',tz.TZDateTime(tz.local,d.year,d.month,d.day,d.hour,d.minute),
        const NotificationDetails(android:AndroidNotificationDetails('appointments','日程提醒',channelDescription:'检查、治疗和用药安排',importance:Importance.high,priority:Priority.high,visibility:NotificationVisibility.private),iOS:DarwinNotificationDetails()),
        androidScheduleMode:AndroidScheduleMode.inexactAllowWhileIdle,payload:r.id);
    }
    });
  }
  Future<void> clear() {generation++;pendingId=null;return serial(() async {if(ready)await plugin.cancelAll();});}
}
