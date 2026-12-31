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
    '你和家人的健康资料，我们不卖',
    '当你使用报告识别、录音转写或就诊笔记整理功能时，我们会把这项功能所需的图片、音频或文字发送给阿里云百炼处理。',
  ],
  [
    '如果有广告，会清楚标明',
    '如常今后可能展示广告。我们会显著标注“广告”，并将广告与报告、就诊笔记和 AI 整理结果分开。整理健康资料的授权不包括广告投放。',
  ],
  [
    '帮你整理，诊疗由医生判断',
    '如常帮你记录、对比和设置提醒，不提供医疗诊断。我们会标明哪些内容由 AI 整理。AI 可能出错或遗漏，请对照原件或录音核实。涉及用药和治疗，请向医生确认。',
  ],
  [
    '资料可以导出，也可以删除',
    '你可以查阅、更正、导出或删除自己的资料，也可以单独删除报告原件、撤回同意或注销账号。如果法定保存期限未满，或技术上难以删除，我们对这部分资料只做存储和必要的安全保护。',
  ],
  [
    '资料存在哪里，家人能看什么',
    '如常的数据库部署在中国北京。就诊录音转写后，原始录音仍会保存在云端。家人只能在你授权的范围内查看共享资料，你可以随时取消共享。',
  ],
  [
    '规则有变化，提前告诉你',
    '个人信息处理规则有变化，我们会提前告诉你改了什么。依法需要重新征得同意的，只有在你同意后，我们才会按新方式处理。你可以拒绝，仍可使用不依赖这项处理的功能。',
  ],
  [
    '出现安全风险，及时处理',
    '如果个人信息发生或可能发生泄露、篡改或丢失，我们会立即采取补救措施，依法向主管部门报告并通知受影响的人。通知会说明发生了什么、可能的影响、我们采取的措施、你能做什么，以及如何联系我们。',
  ],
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
