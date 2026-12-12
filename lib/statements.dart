import 'package:flutter/material.dart';

import 'ui_common.dart';

/// 登录页《用户协议》《隐私政策》在未配置网页地址时打开的应用内文本。
/// 这里只说明产品规则，不表述为已经过律师审查。

const termsLead = '本协议说明您使用如常时的规则。如常用于帮助您整理看病资料，不替代医生的诊断和治疗。';

const termsRecordingParagraphs = <String>[
  '看病录音、据此形成的转写以及整理后的笔记，仅供您本人回顾该次对话。该功能不是向公众发布录音或转写的渠道。',
  '您在录音之前应当获得医生的许可。对话中如有其他人员发言，您还应当依法取得其同意。如常没有代替您、医生或其他任何人取得录音、转写、保存或对外公开的同意，也不因您点击开始录音而视为任何第三方已经同意。',
  '未经医生或其他发言人许可，您不得将其录音、转写，或笔记中所载的原话，向公众公开，或发布、转发至互联网及其他公开渠道。',
  '您邀请并授权查看某篇笔记的家人，只能在本应用内查看该笔记。此种查看限于应用之内，并不授予其在应用之外公开录音或转写的权利。',
  '录音和转写保存在您的账号之内。原始录音在整理为文字后仍然保留，供您以后收听，不因整理完成而删除。',
];

const privacyLead =
    '本政策说明如常如何处理您的看病资料，包括看病录音和转写。如常不出售您的资料。识别报告、转写录音和整理就诊材料时，会把相应内容发给阿里云百炼。';

const privacyRecordingParagraphs = <String>[
  '我们处理看病录音和转写，是为了让您自行回顾就诊时的对话，并将录音转为文字、整理为笔记。转写和整理由阿里云百炼完成。录音，以及整理时用到的文字，会发给阿里云百炼，只用于这项功能。',
  '录音和转写保存在您的账号之内，存放位置是本项目正在使用的 Supabase 官方云（美国东部，AWS us-east-1），不是中国大陆的服务器。官方云对存储做静态加密。原始录音在整理为文字后仍然保留在该账号中，供您以后在本应用内收听，不因整理完成而删除。只有录音人可以收听该录音。',
  '您邀请并授权的家人，如果能够查看某篇看病笔记，也只能在本应用内查看该笔记及其转写，不能在应用之外获取或播放该录音。',
  '录音之前请获得医生的许可。如常没有替医生、其他发言人或您向任何人取得同意。未经许可，不得将医生或其他人的录音或转写公开，或发布到网上。',
  '使用录音功能时，本应用会请求麦克风权限。麦克风仅用于录制您发起的看病录音，并将该录音转为文字、整理为笔记。',
];

const promiseItems = <List<String>>[
  [
    '资料只属于你',
    '你和家人的报告、录音、笔记，我们不卖。识别报告、看病录音和就诊材料时，这些内容会发给阿里云百炼，只用于识别、转写和整理。',
  ],
  ['不放广告', '不替任何药品、医院、保险做推荐，也不在你难受的时候推销东西。'],
  ['不做诊断', '这里只帮你整理、对比和提醒，看病的判断交给医生。AI 整理的内容都会标明“可能有错”。'],
  [
    '理赔材料由你决定',
    '整理好的理赔材料只有你点了“发送”才会发出去，只包含你勾选的那几份。随手记、看病录音和笔记不会放进去。保险公司拿不到你的其他资料，也不能用来定保费或拒赔。',
  ],
  ['随时带走，随时删除', '可以把全部资料导出带走，也可以一键彻底删除。报告原件可以单独删除。'],
  [
    '保护得很严',
    '资料保存在本项目正在使用的 Supabase 官方云，区域是美国东部（AWS us-east-1），不是中国大陆。官方云对存储做静态加密。只有你，以及你邀请且权限仍有效的家人，能在应用里查看。看病录音会发给阿里云百炼转成文字并整理成笔记，原始录音仍留在上述云端。请不要在未经允许时公开医生或其他人的录音和转写。',
  ],
  ['有变化提前说', '这些规则如果要改，会提前告诉你，你可以选择不同意。'],
  ['出了问题如实说', '万一发生问题，我们会第一时间如实告诉你发生了什么、影响多大、做了什么。'],
];

class StatementSection {
  const StatementSection({
    required this.heading,
    this.paragraphs = const [],
    this.points = const [],
  });

  final String heading;
  final List<String> paragraphs;
  final List<List<String>> points;
}

class StatementPage extends StatelessWidget {
  const StatementPage({
    super.key,
    required this.title,
    required this.lead,
    required this.sections,
  });

  final String title;
  final String lead;
  final List<StatementSection> sections;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 40),
        children: [
          Text(
            lead,
            style: const TextStyle(fontSize: 16, height: 1.75, color: ink),
          ),
          for (final section in sections) ...[
            const SizedBox(height: 22),
            Text(
              section.heading,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 8),
            for (final paragraph in section.paragraphs)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  paragraph,
                  style: const TextStyle(fontSize: 15, height: 1.75),
                ),
              ),
            for (var i = 0; i < section.points.length; i++) ...[
              Text(
                '${i + 1}. ${section.points[i][0]}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  section.points[i][1],
                  style: const TextStyle(fontSize: 15, height: 1.75),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const StatementPage(
      title: '用户协议',
      lead: termsLead,
      sections: [
        StatementSection(heading: '看病录音', paragraphs: termsRecordingParagraphs),
        StatementSection(heading: '我们的承诺', points: promiseItems),
      ],
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const StatementPage(
      title: '隐私政策',
      lead: privacyLead,
      sections: [
        StatementSection(
          heading: '看病录音与转写',
          paragraphs: privacyRecordingParagraphs,
        ),
        StatementSection(heading: '我们的承诺', points: promiseItems),
      ],
    );
  }
}
