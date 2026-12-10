import 'package:flutter/material.dart';
import 'store.dart';

/// 打开就诊页上的就诊包。由首页在启动时安装。
void Function(BuildContext context, RecordStore store)? openVisitPackPage;

/// 家人动态点开一份报告。由 [main] 安装，避免家人和报告页互相引用。
void Function(BuildContext context, RecordStore store, String id)? openDocFromActivity;

/// 家人动态点开一条看病笔记。
void Function(BuildContext context, RecordStore store, String id)? openVisitFromActivity;
