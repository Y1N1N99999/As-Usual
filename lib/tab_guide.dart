import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ui_common.dart';

/// 第一次打开并关掉底部说明之后记下，和同意保存原件用的是同一套本机存储。
const seenTabGuideKey = 'seen_tab_guide';

final tabGuideVisible = ValueNotifier<bool>(false);

const _guideStore = FlutterSecureStorage();

/// 没有记下「已看过」时才显示。
bool tabGuideShouldShow(String? stored) => stored != '1';

Future<void> loadTabGuide() async {
  try {
    tabGuideVisible.value = tabGuideShouldShow(
      await _guideStore.read(key: seenTabGuideKey),
    );
  } catch (_) {
    tabGuideVisible.value = false;
  }
}

Future<void> dismissTabGuide() async {
  tabGuideVisible.value = false;
  try {
    await _guideStore.write(key: seenTabGuideKey, value: '1');
  } catch (_) {}
}

const tabGuideTitle = '这四个页面可以这样用';

class TabGuideItem {
  const TabGuideItem(this.tab, this.detail);
  final String tab;
  final String detail;
}

const tabGuideItems = [
  TabGuideItem('今天', '看今天的安排和最近的报告，也可以随手记一笔。'),
  TabGuideItem('报告', '这里放化验单、片子报告和出院小结。可以查找、对比，也可以整理理赔材料。'),
  TabGuideItem('就诊', '准备下次要带的报告和想问的问题。看病时可以录音，整理成笔记，再给医生看。'),
  TabGuideItem('日程', '记下检查、用药、复健或其他安排，到时间会提醒。'),
];

const tabGuidePlus = '中间的加号可以拍报告、记点什么，或者加一条日程。';
const tabGuideDismissLabel = '知道了';

class TabGuideCard extends StatelessWidget {
  const TabGuideCard({super.key, required this.onDismiss});
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            tabGuideTitle,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          for (final item in tabGuideItems) ...[
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: item.tab,
                    style: const TextStyle(
                      color: teal,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(text: '：${item.detail}'),
                ],
              ),
              style: const TextStyle(fontSize: 15, height: 1.45, color: ink),
            ),
            const SizedBox(height: 8),
          ],
          const Text(
            tabGuidePlus,
            style: TextStyle(fontSize: 15, height: 1.45, color: muted),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('tab_guide_dismiss'),
              onPressed: lightPress(onDismiss),
              child: const Text(
                tabGuideDismissLabel,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: teal,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
