import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'domain.dart';

const teal = Color(0xff0f4c54);
const tealSoft = Color(0xffe5efe8);
const rose = Color(0xffb83c62);
const roseSoft = Color(0xfff8e6ec);
const blue = Color(0xff3557b7);
const amber = Color(0xff8a5a0b);
const amberSoft = Color(0xfff6e6c8);
const ink = Color(0xff2a211c);
const muted = Color(0xff5c4f44);
const line = Color(0xffe6d5c4);
const pageBg = Color(0xfff4eadf);
const ivory = Color(0xfffffbf6);
const sand = Color(0xfff3e4d4);
const blush = Color(0xfff6ddd0);

/// 深青绿上的一层暖光。上沿略亮、略暖，下沿回到手账原来的那支绿。
const deepGreenGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFF227066), Color(0xFF16585C), Color(0xFF0F4C54)],
  stops: [0.0, 0.48, 1.0],
);

/// 按钮自己的底色露出来。用来挡住主题里的深青绿渐变。
Widget plainButtonFace(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child,
) {
  return child ?? const SizedBox.shrink();
}

/// 深青绿按钮的填充。停用时不盖渐变，让主题的浅色底露出来。
///
/// 按钮默认不裁切子组件，方块渐变会盖住圆角。调用处要把
/// [FilledButton.clipBehavior] 设成 [Clip.antiAlias]，渐变才跟着按钮原来的圆角走。
Widget deepGreenButtonFace(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child,
) {
  final body = child ?? const SizedBox.shrink();
  if (states.contains(WidgetState.disabled)) return body;
  return DecoratedBox(
    decoration: const BoxDecoration(gradient: deepGreenGradient),
    child: body,
  );
}

/// 选中时本身就是深青绿渐变的胶囊。字和图标画在渐变上面，不再垫一层浅色芯片。
class DeepGreenChip extends StatelessWidget {
  const DeepGreenChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.avatar,
    this.labelStyle,
    this.idle = sand,
    this.side = BorderSide.none,
    this.showCheckmark = true,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final Widget? avatar;
  final TextStyle? labelStyle;
  final Color idle;
  final BorderSide side;
  final bool showCheckmark;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: selected ? deepGreenGradient : null,
          color: selected ? null : idle,
          borderRadius: radius,
          border: side.style == BorderStyle.none || side.width == 0
              ? null
              : Border.fromBorderSide(side),
        ),
        child: InkWell(
          onTap: onSelected == null ? null : () => onSelected!(!selected),
          child: Padding(
            padding: EdgeInsets.fromLTRB(avatar == null ? 12 : 4, 6, 12, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showCheckmark && selected) ...[
                  const Icon(Icons.check, size: 18, color: Colors.white),
                  const SizedBox(width: 2),
                ],
                if (avatar != null) ...[avatar!, const SizedBox(width: 4)],
                DefaultTextStyle.merge(
                  style:
                      labelStyle ??
                      TextStyle(
                        color: selected ? Colors.white : ink,
                        fontSize: 14,
                        height: 1.2,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                  child: label,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 手机上铺满，平板上收成一栏手账，不把稀疏的内容拉满。
const contentMaxWidth = 640.0;
const formMaxWidth = 460.0;
const cardRadius = 28.0;
const controlRadius = 18.0;

const pageTitleStyle = TextStyle(
  fontSize: 34,
  fontWeight: FontWeight.w600,
  height: 1.15,
  color: ink,
);

const cardShadows = <BoxShadow>[
  BoxShadow(color: Color(0x144A3428), blurRadius: 28, offset: Offset(0, 12)),
  BoxShadow(color: Color(0x0A4A3428), blurRadius: 6, offset: Offset(0, 1)),
];

const quietShadows = <BoxShadow>[
  BoxShadow(color: Color(0x104A3428), blurRadius: 18, offset: Offset(0, 8)),
];

/// 暖象牙色的一层。靠柔和的阴影托起来，不再描一圈细边。
BoxDecoration paperCard({double radius = cardRadius, Color color = ivory}) {
  return BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: cardShadows,
  );
}

/// 有最大宽度、同时把高度交给子组件。列表和带 Expanded 的页面都能用。
class PageColumn extends StatelessWidget {
  const PageColumn({
    super.key,
    required this.child,
    this.maxWidth = contentMaxWidth,
  });
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth > maxWidth
            ? maxWidth
            : constraints.maxWidth;
        if (!constraints.hasBoundedHeight) {
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width),
              child: child,
            ),
          );
        }
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            height: constraints.maxHeight,
            child: child,
          ),
        );
      },
    );
  }
}

/// 空列表上的安静提示。只留原有的那一句，用一小道彩虹让空白不那么干。
class EmptyMark extends StatelessWidget {
  const EmptyMark({super.key, required this.text, this.icon});
  final String text;

  /// 旧调用还传图标。画面不再画它，避免空状态变成一排小符号。
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: DecoratedBox(
        decoration: paperCard(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 26),
          child: Column(
            children: [
              const SizedBox(
                height: 34,
                width: 92,
                child: CustomPaint(painter: RainbowPainter(soft: true)),
              ),
              const SizedBox(height: 16),
              Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: ink,
                  fontSize: 17,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const rainbow = [
  Color(0xffe8736c),
  Color(0xfff0a35e),
  Color(0xffe6be4f),
  Color(0xff7cbf8e),
  Color(0xff5fa8c9),
  Color(0xff6f86c9),
  Color(0xffa07cc5),
];

/// 今天页安慰短句旁的彩虹，比原来更淡。
const softRainbow = [
  Color(0xffe7b4ae),
  Color(0xffefc9a4),
  Color(0xffe6d7a4),
  Color(0xffb7d4c0),
  Color(0xffb5d0dc),
  Color(0xffc3cbe4),
  Color(0xffd4c4e0),
];

/// 品牌那道彩虹。登录和安慰短句用实色，空状态和页顶用淡的。
class RainbowPainter extends CustomPainter {
  const RainbowPainter({this.soft = false});
  final bool soft;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = soft ? softRainbow : rainbow;
    final w = size.height * 2;
    final center = Offset(size.width / 2, size.height);
    for (var i = 0; i < colors.length; i++) {
      final r = w / 2 - 3 - i * (w / 20);
      if (r <= 0) break;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        3.14159265,
        3.14159265,
        false,
        Paint()
          ..color = colors[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = w / 26
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant RainbowPainter old) => old.soft != soft;
}

/// 页顶的暖光。没有循环动画，避免测试里的 pumpAndSettle 停不下来。
class AmbientWashPainter extends CustomPainter {
  const AmbientWashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    void orb(Offset center, double radius, Color color) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = color
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 36),
      );
    }

    orb(
      Offset(size.width * 0.86, size.height * 0.22),
      size.width * 0.42,
      blush.withValues(alpha: 0.95),
    );
    orb(
      Offset(size.width * 0.08, size.height * 0.62),
      size.width * 0.34,
      sand.withValues(alpha: 0.9),
    );
    orb(
      Offset(size.width * 0.42, size.height * 0.08),
      size.width * 0.2,
      tealSoft.withValues(alpha: 0.85),
    );
    canvas.save();
    canvas.translate(size.width - 108, 8);
    const RainbowPainter(soft: true).paint(canvas, const Size(84, 30));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant AmbientWashPainter oldDelegate) => false;
}

/// 主页面的底：暖纸，上面一层很轻的光。
class JournalScaffold extends StatelessWidget {
  const JournalScaffold({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: pageBg),
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 360,
          child: IgnorePointer(
            child: CustomPaint(
              painter: AmbientWashPainter(),
              child: SizedBox.expand(),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 打开一页时轻轻浮上来。只走一遍。
class SoftArrive extends StatefulWidget {
  const SoftArrive({super.key, required this.child});
  final Widget child;

  @override
  State<SoftArrive> createState() => _SoftArriveState();
}

class _SoftArriveState extends State<SoftArrive>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.018),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}

/// 按钮真正按下时的轻点，接近手机按键的那一下。关掉的按钮传入 null，不响。
VoidCallback? lightPress(VoidCallback? action) {
  if (action == null) return null;
  return () {
    HapticFeedback.lightImpact().ignore();
    action();
  };
}

/// 分段按钮这类一次选出一项时的轻点。
void Function(T)? lightSelect<T>(void Function(T)? action) {
  if (action == null) return null;
  return (value) {
    HapticFeedback.lightImpact().ignore();
    action(value);
  };
}

void message(BuildContext c, String s) {
  if (c.mounted)
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(s)));
}

String humanError(Object e) {
  if (e is RecordSaveOutcomeUnknown) {
    return '网络中断，暂时无法确认报告是否已经保存。为保护原件，暂不删除已上传文件。请恢复网络后刷新报告列表；如果报告没有出现，再重新提交。';
  }
  if (e is UploadCleanupPending) {
    return '${humanError(e.uploadError)} 上传结果不确定，系统已尝试清理本次临时文件。';
  }
  if (e is StateError) return e.message;
  if (e is AuthException) return '账号操作失败：${e.message}';
  if (e is StorageException) {
    final m = e.message.toLowerCase();
    if (m.contains('row-level security') ||
        m.contains('permission denied') ||
        m.contains('not authorized') ||
        m.contains('unauthorized') ||
        m.contains('forbidden')) {
      return '没有上传这份资料的权限。请确认当前家人资料允许编辑；如果你是受邀家人，请联系资料所有者检查共享权限。';
    }
    if (m.contains('payload too large') ||
        m.contains('file size limit') ||
        m.contains('entity too large') ||
        m.contains('413')) {
      return '文件超过云端单个文件大小限制，请选择较小的文件。';
    }
    if (m.contains('bucket not found') || m.contains('no such bucket')) {
      return '云端原件存储尚未正确配置，请联系管理员检查 Supabase 存储桶。';
    }
    if (m.contains('network') ||
        m.contains('timeout') ||
        m.contains('socket')) {
      return '网络连接中断，文件尚未确认上传成功，请检查网络后重试。';
    }
    return '云端文件服务暂时无法完成操作，请检查网络后重试；如果持续出现，请联系支持人员。';
  }
  if (e is PostgrestException) {
    final m = e.message.toLowerCase();
    if (m.contains('family_required')) return '这是家庭版的功能。';
    if (m.contains('member_limit')) return '最多可以管 6 位家人。';
    if (m.contains('too_many_attempts')) return '试得太多次了，请过 15 分钟再试。';
    if (m.contains('share_revoked')) return '这份共享已经撤销，需要重新邀请。';
    if (m.contains('invalid_code')) return '这个码不对、过期了，或者已经用过了。';
    if (m.contains('own_invite')) return '这是你自己发出的邀请码，要发给家人用。';
    if (m.contains('check_original_upload') &&
        (m.contains('does not exist') ||
            m.contains('not found') ||
            m.contains('schema cache'))) {
      return '云端上传安全配置尚未更新。请先在 Supabase 执行本次提供的 004_upload_safety.sql，再重新上传。';
    }
    if (e.code == '42501' ||
        m.contains('row-level security') ||
        m.contains('upload_permission_denied')) {
      return '没有上传这份资料的权限。请确认当前家人资料允许编辑；如果你是受邀家人，请联系资料所有者检查共享权限。';
    }
    if (e.code == '23505') return '这份内容已经存过了。';
  }
  if (e is FunctionException) {
    final details = e.details;
    final code = details is Map ? '${details['error'] ?? ''}' : '';
    if (code == 'capacity') return '服务暂时比较忙，请过一会儿再试。';
    if (e.status == 429) return '本月的次数已经用完了。';
  }
  final detail = e.toString().toLowerCase();
  if (detail.contains('socketexception') ||
      detail.contains('failed host lookup') ||
      detail.contains('connection timed out') ||
      detail.contains('network is unreachable') ||
      detail.contains('clientexception')) {
    return '网络连接中断，请检查网络后重试。';
  }
  return '操作失败，请检查网络后重试。';
}

/// 小标签：家庭版、已开通。
class Tag extends StatelessWidget {
  const Tag(
    this.text, {
    super.key,
    this.color = amber,
    this.background = amberSoft,
  });
  final String text;
  final Color color, background;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 8),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w700),
    ),
  );
}

Color hexColor(String hex) => Color(
  int.tryParse('FF${hex.replaceAll('#', '')}', radix: 16) ?? 0xFF1E6A72,
);

Color flagColor(String flag) =>
    flag == '↑' || flag == '+' ? rose : (flag == '↓' ? blue : ink);

Future<T?> showSheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => child,
    );

/// 底部弹层的统一外框：标题、关闭按钮、键盘避让、可滚动。
class SheetFrame extends StatelessWidget {
  const SheetFrame({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      color: ink,
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: lightPress(() => Navigator.pop(context)),
                  icon: const Icon(Icons.close),
                  tooltip: '关闭',
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class BigButton extends StatelessWidget {
  const BigButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.tone = BigTone.primary,
  });
  final String label;
  final VoidCallback? onPressed;
  final BigTone tone;

  @override
  Widget build(BuildContext context) {
    final inherited = DefaultTextStyle.of(context).style;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(54)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius),
        ),
      ),
      textStyle: WidgetStatePropertyAll(
        TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          fontFamily: inherited.fontFamily,
          fontFamilyFallback: [
            ...?inherited.fontFamilyFallback,
            'Noto Sans SC',
            'PingFang SC',
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: switch (tone) {
        BigTone.primary => FilledButton(
          onPressed: lightPress(onPressed),
          clipBehavior: Clip.antiAlias,
          style: style,
          child: Text(label),
        ),
        BigTone.soft => FilledButton.tonal(
          onPressed: lightPress(onPressed),
          style: style.copyWith(
            backgroundColor: const WidgetStatePropertyAll(sand),
            foregroundColor: const WidgetStatePropertyAll(teal),
            backgroundBuilder: plainButtonFace,
          ),
          child: Text(label),
        ),
        BigTone.outline => OutlinedButton(
          onPressed: lightPress(onPressed),
          style: style.copyWith(
            backgroundColor: const WidgetStatePropertyAll(sand),
            foregroundColor: const WidgetStatePropertyAll(ink),
            side: const WidgetStatePropertyAll(BorderSide.none),
          ),
          child: Text(label),
        ),
        BigTone.danger => FilledButton(
          onPressed: lightPress(onPressed),
          style: style.copyWith(
            backgroundColor: const WidgetStatePropertyAll(rose),
            backgroundBuilder: plainButtonFace,
          ),
          child: Text(label),
        ),
      },
    );
  }
}

enum BigTone { primary, soft, outline, danger }

/// 暖象牙色的一层。
class CardBox extends StatelessWidget {
  const CardBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.color = ivory,
    this.onTap,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(cardRadius);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: cardShadows),
        child: Material(
          color: color,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: lightPress(onTap),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// 一组列表行，行与行之间有细线。
class Group extends StatelessWidget {
  const Group({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: quietShadows,
        ),
        child: Material(
          color: ivory,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: line,
                    indent: 16,
                    endIndent: 16,
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.color = muted});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontWeight: FontWeight.w700,
        fontSize: 13,
        height: 1.3,
      ),
    ),
  );
}

/// 列表行：左侧可选、标题、副标题、右侧可选。
class Tile extends StatelessWidget {
  const Tile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.trailing,
    this.onTap,
  });
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: lightPress(onTap),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 14)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                        height: 1.4,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          style: TextStyle(
                            color: subtitleColor ?? muted,
                            fontSize: 14,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// 日期块宽度跟着系统字号变，两位日期和「周一」才不会挤出格子。
double dateBlockWidth(TextScaler scaler) {
  final day = scaler.scale(22) * 1.7;
  final week = scaler.scale(12) * 2.6;
  final width = day > week ? day : week;
  return width < 46 ? 46 : width;
}

/// 日期块：大号日期加星期。
class DateBlock extends StatelessWidget {
  const DateBlock(this.date, {super.key});
  final DateTime date;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: dateBlockWidth(MediaQuery.textScalerOf(context)),
    child: Column(
      children: [
        Text(
          '${date.day}',
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            height: 1.1,
          ),
        ),
        Text(
          '周${'一二三四五六日'[date.weekday - 1]}',
          style: const TextStyle(color: muted, fontSize: 12),
        ),
      ],
    ),
  );
}

/// 加号菜单里那种大按钮。
class BigChoice extends StatelessWidget {
  const BigChoice({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: sand,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: lightPress(onTap),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: ivory,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: teal),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(color: muted, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 圆形勾选按钮。
class CheckCircle extends StatelessWidget {
  const CheckCircle({
    super.key,
    required this.checked,
    required this.onTap,
    required this.label,
  });
  final bool checked;
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    checked: checked,
    label: label,
    child: InkResponse(
      onTap: lightPress(onTap),
      radius: 26,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: checked ? deepGreenGradient : null,
          color: checked ? null : sand,
          border: Border.all(
            color: checked ? teal : const Color(0xffd9c6b6),
            width: 1.6,
          ),
        ),
        child: checked
            ? const Icon(Icons.check, color: Colors.white, size: 20)
            : null,
      ),
    ),
  );
}

class EditorFrame extends StatelessWidget {
  const EditorFrame({
    super.key,
    required this.title,
    required this.busy,
    required this.children,
    required this.onSave,
    this.onDelete,
    this.saveLabel = '保存',
    this.deleteLabel = '删除',
  });
  final String title;
  final bool busy;
  final List<Widget> children;
  final VoidCallback onSave;
  final Future<void> Function()? onDelete;
  final String saveLabel, deleteLabel;

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: title,
      children: [
        ...children,
        const SizedBox(height: 8),
        BigButton(busy ? '正在保存…' : saveLabel, onPressed: busy ? null : onSave),
        if (onDelete != null)
          TextButton(
            onPressed: lightPress(
              busy
                  ? null
                  : () async {
                      if (await confirm(context, '$deleteLabel？', '删除后不能恢复。')) {
                        try {
                          await onDelete!();
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          if (context.mounted) message(context, humanError(e));
                        }
                      }
                    },
            ),
            child: Text(
              deleteLabel,
              style: const TextStyle(color: rose, fontSize: 16),
            ),
          ),
      ],
    );
  }
}

/// 「返回」「取消」都放在当前页面或对话框的左上角。
class CornerDismiss extends StatelessWidget {
  const CornerDismiss({
    super.key,
    required this.label,
    required this.onPressed,
    this.color = ink,
  });
  final String label;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: lightPress(onPressed),
      style: TextButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        alignment: Alignment.centerLeft,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// 两个汉字的「返回」「取消」在放大后仍放得进左上角。
double dismissLeadingWidth(TextScaler scaler) {
  final width = scaler.scale(17) * 2.4 + 28;
  return width < 72 ? 72 : width;
}

double dismissToolbarHeight(TextScaler scaler) {
  final height = scaler.scale(17) * 1.6 + 22;
  return height < kToolbarHeight ? kToolbarHeight : height;
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String body, {
  String ok = '确定',
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(4, 4, 20, 0),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CornerDismiss(
            key: const Key('confirm_cancel'),
            label: '取消',
            onPressed: () => Navigator.pop(c, false),
          ),
          Padding(padding: const EdgeInsets.only(left: 16), child: Text(title)),
        ],
      ),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: lightPress(() => Navigator.pop(c, true)),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r == true;
}

/// 推入一个全屏子页面，统一背景色和返回。
Future<T?> pushPage<T>(
  BuildContext context,
  String title,
  Widget Function(BuildContext) body, {
  bool fullscreen = false,
}) => Navigator.of(context).push<T>(
  MaterialPageRoute(
    fullscreenDialog: fullscreen,
    builder: (c) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(top: false, child: PageColumn(child: body(c))),
    ),
  ),
);
