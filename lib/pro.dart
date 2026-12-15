import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:fluwx/fluwx.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:share_plus/share_plus.dart' as share_plus;
import 'package:tobias/tobias.dart';
import 'domain.dart';
import 'store.dart';
import 'ui_common.dart';

// 苹果手机：按苹果规定只能用苹果内购（自动续订）；安卓：支付宝、微信支付（一次买一个月或一年）。
// 兑换码。苹果审核不允许 App 内用自有兑换码解锁功能，所以默认只在安卓里显示兑换入口。
const appleMonth = String.fromEnvironment('APPLE_PRODUCT_MONTH', defaultValue: 'family.monthly');
const appleYear = String.fromEnvironment('APPLE_PRODUCT_YEAR', defaultValue: 'family.yearly');
const wechatAppId = String.fromEnvironment('WECHAT_APP_ID');
const redeemOnIos = bool.fromEnvironment('REDEEM_ON_IOS');

bool get isIos => Platform.isIOS;
bool get canRedeem => !isIos || redeemOnIos;

class Purchases {
  Purchases._();
  static final instance = Purchases._();
  RecordStore? store;
  StreamSubscription<List<PurchaseDetails>>? _apple;
  final _fluwx = Fluwx();
  Completer<bool>? _wechatWaiting;
  void Function(String)? onMessage;

  Future<void> init(RecordStore s) async {
    store = s;
    if (Platform.isIOS) {
      _apple ??= InAppPurchase.instance.purchaseStream.listen(_onApple, onError: (_) {});
      // 打开 App 时同步自动续订后的到期时间。
      unawaited(s.client.functions.invoke('pay', body: {'action': 'apple_refresh'}).then((_) => s.refreshStatus()).catchError((_) {}));
    }
    if (Platform.isAndroid && wechatAppId.isNotEmpty) {
      await _fluwx.registerApi(appId: wechatAppId, doOnAndroid: true, doOnIOS: false);
      _fluwx.addSubscriber((r) {
        if (r is WeChatPaymentResponse) _wechatWaiting?.complete(r.errCode == 0);
      });
    }
  }

  Future<void> _onApple(List<PurchaseDetails> list) async {
    final s = store;
    if (s == null) return;
    for (final p in list) {
      if (p.status == PurchaseStatus.purchased || p.status == PurchaseStatus.restored) {
        try {
          await s.client.functions.invoke('pay', body: {'action': 'apple', 'transaction_id': p.purchaseID});
          await s.refreshStatus();
          onMessage?.call(p.status == PurchaseStatus.restored ? '已恢复家庭版' : '家庭版开通成功');
        } catch (_) {
          onMessage?.call('付款已完成，开通时网络出了问题，请稍后点“恢复购买”');
        }
      } else if (p.status == PurchaseStatus.error) {
        onMessage?.call('付款没有完成');
      }
      if (p.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(p);
    }
  }

  Future<void> buyApple(String productId) async {
    if (!await InAppPurchase.instance.isAvailable()) throw StateError('现在连不上 App Store，请稍后再试');
    final r = await InAppPurchase.instance.queryProductDetails({productId});
    if (r.productDetails.isEmpty) throw StateError('暂时买不了，请稍后再试');
    await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: r.productDetails.first, applicationUserName: store?.uid));
  }

  Future<void> restoreApple() => InAppPurchase.instance.restorePurchases();

  /// 安卓：支付宝或微信付款。返回礼品卡兑换码（买礼品卡时），开通家庭版时返回空字符串。付款没完成返回 null。
  Future<String?> buyAndroid(String provider, String product) async {
    final s = store!;
    final res = await s.client.functions.invoke('pay', body: {'action': 'create', 'provider': provider, 'product': product});
    final data = Map<String, dynamic>.from(res.data as Map);
    final orderId = '${data['order_id']}';
    bool paid;
    if (provider == 'alipay') {
      final r = await Tobias().pay('${data['order_string']}');
      paid = '${r['resultStatus']}' == '9000';
    } else {
      if (wechatAppId.isEmpty) throw StateError('微信支付还没有配置');
      final w = Map<String, dynamic>.from(data['wechat'] as Map);
      _wechatWaiting = Completer<bool>();
      await _fluwx.pay(
        which: Payment(
          appId: '${w['appid']}',
          partnerId: '${w['partnerid']}',
          prepayId: '${w['prepayid']}',
          packageValue: '${w['package']}',
          nonceStr: '${w['noncestr']}',
          timestamp: int.parse('${w['timestamp']}'),
          sign: '${w['sign']}',
        ),
      );
      paid = await _wechatWaiting!.future.timeout(const Duration(minutes: 5), onTimeout: () => false);
    }
    if (!paid) return null;
    // 以服务器收到的付款通知为准，最多等 20 秒。
    for (var i = 0; i < 14; i++) {
      final o = await s.client.functions.invoke('pay', body: {'action': 'order', 'order_id': orderId});
      final m = Map<String, dynamic>.from(o.data as Map);
      if (m['status'] == 'paid') {
        await s.refreshStatus();
        return '${m['gift_code'] ?? ''}';
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
    throw StateError('付款已完成，正在开通，请稍后下拉刷新');
  }
}

String priceLine() => '¥$yearlyYuan / 年，${yearlySavingsLine()}；也可以 ¥$monthlyYuan / 月';

/// 只在用户主动去用家庭版功能时提示一次。
Future<void> showUpsell(BuildContext context, RecordStore store, String reason) => showSheet<void>(
      context,
      Builder(
        builder: (c) => SheetFrame(title: '这是家庭版功能', children: [
          Text(reason, style: const TextStyle(fontSize: 17, height: 1.7)),
          Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: pageBg, borderRadius: BorderRadius.circular(cardRadius), border: Border.all(color: line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('¥98 / 年', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              Text(yearlySavingsLine(), style: const TextStyle(color: teal, fontWeight: FontWeight.w700)),
              const Text('也可以 ¥12 / 月。一人开通，全家共用。', style: TextStyle(color: muted)),
              const SizedBox(height: 10),
              const Text('· 替最多 6 位家人管资料\n· 家人一起看、一起帮忙管\n· 一键整理理赔材料\n· 报告识别每月 600 页，原件空间更大', style: TextStyle(fontSize: 16, height: 1.8)),
            ]),
          ),
          BigButton('开通家庭版', onPressed: () {
            Navigator.pop(c);
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => FamilyPlanPage(store: store)));
          }),
          BigButton('先不用', tone: BigTone.outline, onPressed: () => Navigator.pop(c)),
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('拍报告、看病录音、记点什么、日程提醒、给医生看、导出和删除资料，免费版都能用。', style: TextStyle(color: muted, fontSize: 13)),
          ),
        ]),
      ),
    );

String _size(int bytes) => bytes >= 1024 * 1024 * 1024 ? '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB' : '${(bytes / 1024 / 1024).toStringAsFixed(0)} MB';

class FamilyPlanPage extends StatefulWidget {
  const FamilyPlanPage({super.key, required this.store});
  final RecordStore store;

  @override
  State<FamilyPlanPage> createState() => _FamilyPlanPageState();
}

class _FamilyPlanPageState extends State<FamilyPlanPage> {
  String product = 'family_year';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    Purchases.instance.onMessage = (m) {
      if (mounted) message(context, m);
    };
    widget.store.refreshStatus();
  }

  Future<void> run(Future<void> Function() f) async {
    setState(() => busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> payAndroid(String provider) => run(() async {
        final r = await Purchases.instance.buyAndroid(provider, product);
        if (!mounted) return;
        message(context, r == null ? '付款没有完成' : '家庭版开通成功');
      });

  Future<void> openGift() => showSheet<void>(
        context,
        GiftCardSheet(
          wechatEnabled: wechatAppId.isNotEmpty,
          onPay: (to, messageText, provider) => run(() async {
            final code = await Purchases.instance.buyAndroid(provider, 'gift_year');
            if (!mounted || code == null || code.isEmpty) return;
            await showSheet<void>(
              context,
              Builder(
                builder: (c) => SheetFrame(title: '礼品卡已生成', children: [
                  GiftCardPreview(to: to, messageText: messageText),
                  Text(code, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, letterSpacing: 4)),
                  const Text('Ta 在“设置 → 家庭版 → 兑换码”里输入这个码，就能用一年家庭版。', style: TextStyle(height: 1.7)),
                  BigButton('发给 Ta', onPressed: () => share_plus.Share.share(giftCardShareText(to: to, message: messageText, code: code))),
                ]),
              ),
            );
          }),
        ),
      );

  Future<void> redeem() async {
    final c = TextEditingController();
    await showSheet<void>(
      context,
      Builder(
        builder: (s) => SheetFrame(title: '输入兑换码', children: [
          TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.characters, style: const TextStyle(fontSize: 24, letterSpacing: 3)),
          BigButton('兑换', onPressed: () async {
            try {
              final t = await widget.store.redeem(c.text);
              if (s.mounted) {
                Navigator.pop(s);
                message(s, t == null ? '兑换成功' : '兑换成功，家庭版有效期至 ${t.year}年${t.month}月${t.day}日');
              }
            } catch (e) {
              if (s.mounted) message(s, humanError(e));
            }
          }),
        ]),
      ),
    );
    c.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = const [
      ['管谁的资料', '只管自己', '最多 6 位家人'],
      ['拍报告、自动识别', '每月 30 页', '每月 600 页'],
      ['记点什么、日程提醒', '✓', '✓'],
      ['化验对比、给医生看、就诊包', '✓', '✓'],
      ['导出和删除资料', '✓', '✓'],
      ['报告原件空间', '1 GB', '20 GB'],
      ['看病录音和整理', '每月 20 次', '每月 20 次'],
      ['看病录音空间', '1 GB', '10 GB'],
      ['家人一起看、一起帮忙管', '—', '✓'],
      ['一键整理理赔材料', '—', '✓'],
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('家庭版')),
      body: ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final st = widget.store.status;
          final until = st.until;
          return PageColumn(child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 40), children: [
            CardBox(
              color: st.family ? tealSoft : Colors.white,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(st.family ? '已开通家庭版' : '现在是免费版', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                Text(
                  st.family && until != null ? '有效期至 ${until.year}年${until.month}月${until.day}日，全家共用' : '管好自己的报告、日程、随手记和看病录音；替家人管、一起看、整理理赔需要家庭版',
                  style: const TextStyle(color: muted, height: 1.6),
                ),
                const SizedBox(height: 8),
                Text(
                  '本月已识别 ${st.ocrUsed} 页${st.ocrLimit == null ? '' : '（每月 ${st.ocrLimit} 页）'}；原件已用 ${_size(st.storageUsed)}，共 ${_size(st.storageLimit)}；本月看病录音已整理 ${st.visitUsed} 次（每月 ${st.visitLimit} 次）${st.recordingLimit == null ? '' : '；录音已用 ${_size(st.recordingUsed ?? 0)}，共 ${_size(st.recordingLimit!)}'}',
                  style: const TextStyle(color: muted, fontSize: 13, height: 1.6),
                ),
              ]),
            ),
            const SectionLabel('免费版和家庭版'),
            CardBox(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Table(
                columnWidths: const {0: FlexColumnWidth(2.2), 1: FlexColumnWidth(1.1), 2: FlexColumnWidth(1.3)},
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  const TableRow(children: [
                    SizedBox(),
                    Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('免费版', textAlign: TextAlign.center, style: TextStyle(color: muted, fontWeight: FontWeight.w600))),
                    Text('家庭版', textAlign: TextAlign.center, style: TextStyle(color: muted, fontWeight: FontWeight.w600)),
                  ]),
                  for (final r in rows)
                    TableRow(decoration: const BoxDecoration(border: Border(top: BorderSide(color: line))), children: [
                      Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: Text(r[0])),
                      Text(r[1], textAlign: TextAlign.center),
                      Text(r[2], textAlign: TextAlign.center, style: const TextStyle(color: teal, fontWeight: FontWeight.w700)),
                    ]),
                ],
              ),
            ),
            const SectionLabel('开通'),
            if (isIos) ...[
              BigButton('¥98 / 年，自动续订', onPressed: busy ? null : () => run(() => Purchases.instance.buyApple(appleYear))),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(yearlySavingsLine(), style: const TextStyle(color: teal, fontWeight: FontWeight.w700)),
              ),
              BigButton('¥12 / 月，自动续订', tone: BigTone.outline, onPressed: busy ? null : () => run(() => Purchases.instance.buyApple(appleMonth))),
              TextButton(onPressed: lightPress(busy ? null : () => run(Purchases.instance.restoreApple)), child: const Text('恢复购买')),
              const Text('通过 Apple ID 付款，到期前 24 小时自动续订，可以随时在“设置 → Apple ID → 订阅”里取消。一人开通，全家共用。',
                  style: TextStyle(color: muted, fontSize: 13, height: 1.6)),
            ] else ...[
              Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: Text('¥98 / 年', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: product == 'family_year' ? Colors.white : ink)),
                  selected: product == 'family_year',
                  showCheckmark: false,
                  selectedColor: teal,
                  backgroundColor: Colors.white,
                  side: BorderSide(color: product == 'family_year' ? teal : line),
                  onSelected: lightSelect((_) => setState(() => product = 'family_year')),
                ),
                ChoiceChip(
                  label: Text('¥12 / 月', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: product == 'family_month' ? Colors.white : ink)),
                  selected: product == 'family_month',
                  showCheckmark: false,
                  selectedColor: teal,
                  backgroundColor: Colors.white,
                  side: BorderSide(color: product == 'family_month' ? teal : line),
                  onSelected: lightSelect((_) => setState(() => product = 'family_month')),
                ),
              ]),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(yearlySavingsLine(), style: const TextStyle(color: teal, fontWeight: FontWeight.w700)),
              ),
              Row(children: [
                Expanded(child: BigButton('支付宝付款', onPressed: busy ? null : () => payAndroid('alipay'))),
                const SizedBox(width: 10),
                Expanded(child: BigButton('微信付款', tone: BigTone.soft, onPressed: busy || wechatAppId.isEmpty ? null : () => payAndroid('wechat'))),
              ]),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('一次买一个月或一年，不会自动扣款；快到期时会提醒你。一人开通，全家共用。', style: TextStyle(color: muted, fontSize: 13)),
              ),
              const SectionLabel('送给家人一份'),
              CardBox(
                child: BigButton('送一份礼品卡（¥98 一年）', tone: BigTone.soft, onPressed: busy ? null : openGift),
              ),
            ],
            if (canRedeem) BigButton('兑换码', tone: BigTone.outline, onPressed: redeem),
          ]));
        },
      ),
    );
  }
}

/// 礼品卡正面：一句心意、一句短话、一年家庭版。
class GiftCardPreview extends StatelessWidget {
  const GiftCardPreview({super.key, required this.to, required this.messageText});
  final String to, messageText;

  @override
  Widget build(BuildContext context) {
    final note = messageText.trim();
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: suXin,
        borderRadius: BorderRadius.circular(cardRadius),
        border: Border.all(color: line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(giftCardDedication(to), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(note, style: const TextStyle(fontSize: 16, height: 1.6))),
        const Padding(padding: EdgeInsets.only(top: 10), child: Text('如常家庭版，一年', style: TextStyle(color: muted))),
      ]),
    );
  }
}

/// 先填写送给谁和一句短话，再付款。付款成功后由调用方展示兑换码。
class GiftCardSheet extends StatefulWidget {
  const GiftCardSheet({super.key, required this.onPay, required this.wechatEnabled});
  final Future<void> Function(String to, String messageText, String provider) onPay;
  final bool wechatEnabled;

  @override
  State<GiftCardSheet> createState() => _GiftCardSheetState();
}

class _GiftCardSheetState extends State<GiftCardSheet> {
  final to = TextEditingController();
  final messageText = TextEditingController(text: '早日康复，有我在。');
  bool started = false;

  @override
  void dispose() {
    to.dispose();
    messageText.dispose();
    super.dispose();
  }

  Future<void> pay(String provider) async {
    if (started) return;
    started = true;
    final recipient = to.text;
    final note = messageText.text;
    final nav = Navigator.of(context);
    if (nav.canPop()) nav.pop();
    await widget.onPay(recipient, note, provider);
  }

  @override
  Widget build(BuildContext context) {
    return SheetFrame(title: '送一份礼品卡', children: [
      TextField(controller: to, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: '送给谁', hintText: '例如 王阿姨')),
      const SizedBox(height: 12),
      TextField(
        controller: messageText,
        minLines: 3,
        maxLines: 5,
        decoration: const InputDecoration(labelText: '想对 Ta 说的话', alignLabelWithHint: true),
      ),
      ListenableBuilder(
        listenable: Listenable.merge([to, messageText]),
        builder: (_, __) => GiftCardPreview(to: to.text, messageText: messageText.text),
      ),
      const Padding(
        padding: EdgeInsets.only(top: 12),
        child: Text('先填好，再付款。付完会生成兑换码，你可以发给 Ta。', style: TextStyle(color: muted, height: 1.5)),
      ),
      Row(children: [
        Expanded(child: BigButton('支付宝 ¥98', onPressed: () => pay('alipay'))),
        const SizedBox(width: 10),
        Expanded(child: BigButton('微信 ¥98', tone: BigTone.soft, onPressed: widget.wechatEnabled ? () => pay('wechat') : null)),
      ]),
    ]);
  }
}
