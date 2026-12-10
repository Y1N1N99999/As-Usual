import 'package:flutter/material.dart';
import 'store.dart';

/// 打开现有的就诊包（就诊页「准备清单」）。
///
/// 由 [main] 在启动时安装。报告保存流程不能直接引用 visit.dart，
/// 因为就诊页已经引用了报告页。
void Function(BuildContext context, RecordStore store)? openVisitPackPage;
