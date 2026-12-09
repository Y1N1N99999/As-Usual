"""Run after flutter create. Safe to repeat; fails visibly on unknown templates."""
from pathlib import Path
import xml.etree.ElementTree as ET
root=Path(__file__).resolve().parents[1]
ns='http://schemas.android.com/apk/res/android'
ET.register_namespace('android',ns)
a=lambda k:'{'+ns+'}'+k
p=root/'android/app/src/main/AndroidManifest.xml'
tree=ET.parse(p);doc=tree.getroot();app=doc.find('application')
for name in ['android.permission.INTERNET','android.permission.POST_NOTIFICATIONS','android.permission.RECEIVE_BOOT_COMPLETED','android.permission.RECORD_AUDIO']:
    if not any(e.get(a('name'))==name for e in doc.findall('uses-permission')):ET.SubElement(doc,'uses-permission',{a('name'):name})
app.set(a('label'),'病程记录')
for name,actions in [('com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver',[]),('com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver',['android.intent.action.BOOT_COMPLETED','android.intent.action.MY_PACKAGE_REPLACED','android.intent.action.QUICKBOOT_POWERON','com.htc.intent.action.QUICKBOOT_POWERON'])]:
    if any(e.get(a('name'))==name for e in app.findall('receiver')):continue
    rec=ET.SubElement(app,'receiver',{a('name'):name,a('exported'):'false'})
    if actions:
        filt=ET.SubElement(rec,'intent-filter')
        for action in actions:ET.SubElement(filt,'action',{a('name'):action})
# 打开 PDF 原件需要能调起浏览器或 PDF 阅读器（Android 11 起要声明）。
queries=doc.find('queries')
if queries is None: queries=ET.SubElement(doc,'queries')
if not any(i.find('data') is not None and i.find('data').get(a('scheme'))=='https' for i in queries.findall('intent')):
    intent=ET.SubElement(queries,'intent')
    ET.SubElement(intent,'action',{a('name'):'android.intent.action.VIEW'})
    ET.SubElement(intent,'data',{a('scheme'):'https'})
# 安卓 11 起要声明会调起的支付 App。
for pkg in ['com.tencent.mm','com.eg.android.AlipayGphone']:
    if not any(x.get(a('name'))==pkg for x in queries.findall('package')):
        ET.SubElement(queries,'package',{a('name'):pkg})
tree.write(p,encoding='utf-8',xml_declaration=True)
icon=root/'android/app/src/main/res/drawable/ic_stat_record.xml';icon.parent.mkdir(parents=True,exist_ok=True)
icon.write_text('''<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24"><path android:fillColor="#FFFFFFFF" android:pathData="M5,3h14v18H5z M8,7v2h8V7z M8,11v2h8v-2z M8,15v2h5v-2z" android:fillType="evenOdd"/></vector>''')
gradle=root/'android/app/build.gradle.kts'
if not gradle.exists():raise SystemExit('Expected modern Kotlin Gradle template. See docs/platforms.md for manual setup.')
s=gradle.read_text()
if 'isCoreLibraryDesugaringEnabled' not in s:
    if 'compileOptions {' not in s:raise SystemExit('Missing compileOptions')
    s=s.replace('compileOptions {','compileOptions {\n        isCoreLibraryDesugaringEnabled = true',1)
if 'desugar_jdk_libs' not in s:s+='\n dependencies { coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4") }\n'
gradle.write_text(s)
info=root/'ios/Runner/Info.plist'
if info.exists():
    import plistlib
    data=plistlib.loads(info.read_bytes())
    data.update(NSCameraUsageDescription='拍下检查报告，帮你整理和识别',
                NSPhotoLibraryUsageDescription='从相册选择检查报告或医院 App 的截图',
                NSMicrophoneUsageDescription='录下看病时医生说的话，整理成笔记',
                CFBundleDisplayName='病程记录')
    # 锁屏后继续录音。
    modes=data.get('UIBackgroundModes',[])
    if 'audio' not in modes: modes.append('audio')
    data['UIBackgroundModes']=modes
    info.write_bytes(plistlib.dumps(data,sort_keys=False))
    delegate=root/'ios/Runner/AppDelegate.swift'
    t=delegate.read_text()
    if 'UNUserNotificationCenter.current().delegate' not in t:
        line='UNUserNotificationCenter.current().delegate = self'
        # 不同 Flutter 版本的 iOS 模板写法不同，逐个尝试；都找不到就明确报错，不假装成功。
        anchors=['GeneratedPluginRegistrant.register(with: self)',
                 'return super.application(application, didFinishLaunchingWithOptions: launchOptions)']
        for anchor in anchors:
            if anchor in t:
                t=t.replace(anchor,line+'\n    '+anchor,1)
                break
        else:
            raise SystemExit('AppDelegate.swift 模板无法识别：请按 docs/platforms.md 手动在 didFinishLaunchingWithOptions 里加入 '+line)
        if 'import UserNotifications' not in t:
            t=t.replace('import UIKit','import UIKit\nimport UserNotifications',1)
        delegate.write_text(t)
print('Android and iOS configuration applied. Review docs/platforms.md before build.')
