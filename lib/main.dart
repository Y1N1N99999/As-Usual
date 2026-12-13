import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'docs.dart';
import 'local_audio.dart';
import 'journal.dart';
import 'notifications.dart';
import 'plan.dart';
import 'pro.dart';
import 'statements.dart';
import 'store.dart';
import 'tab_guide.dart';
import 'today.dart';
import 'ui_common.dart';
import 'visit.dart';
import 'visit_pack.dart';

const secure = FlutterSecureStorage();
const backendUrl = String.fromEnvironment('SUPABASE_URL');
const backendKey = String.fromEnvironment('SUPABASE_ANON_KEY');

class SecureSession extends LocalStorage {
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async =>
      await secure.containsKey(key: 'session');
  @override
  Future<String?> accessToken() => secure.read(key: 'session');
  @override
  Future<void> persistSession(String value) =>
      secure.write(key: 'session', value: value);
  @override
  Future<void> removePersistedSession() => secure.delete(key: 'session');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? problem;
  if (backendUrl.isEmpty || backendKey.isEmpty) {
    problem = '尚未配置云端服务。请按 README 创建项目，并使用 config.json 启动。';
  } else {
    try {
      await Supabase.initialize(
        url: backendUrl,
        anonKey: backendKey,
        authOptions: FlutterAuthClientOptions(localStorage: SecureSession()),
      );
    } catch (_) {
      problem = '云端初始化失败，请检查 config.json 的地址和公钥。';
    }
  }
  try {
    await notifications.init();
  } catch (_) {}
  await loadTabGuide();
  openDocFromActivity = (context, store, id) {
    openDoc(context, store, id);
  };
  openVisitFromActivity = (context, store, id) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotePage(store: store, id: id),
      ),
    );
  };
  runApp(App(problem: problem));
}

class App extends StatelessWidget {
  const App({super.key, this.problem});
  final String? problem;

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: teal,
        primary: teal,
        surface: pageBg,
      ),
    );
    final theme = base.copyWith(
      scaffoldBackgroundColor: pageBg,
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      appBarTheme: const AppBarTheme(
        backgroundColor: pageBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: ink,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: pageBg,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: line, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: line, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: teal, width: 2),
        ),
      ),
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '如常',
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: theme,
      home: problem != null
          ? Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(problem!),
                ),
              ),
            )
          : const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  String? _seen;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final user = Supabase.instance.client.auth.currentUser;
        final next = user?.id;
        final previous = _seen;
        if (previous != null && previous != next) {
          final leaving = previous;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            wipeLocalAccount(leaving);
          });
        }
        _seen = next;
        return user == null ? const Login() : Home(key: ValueKey(user.id));
      },
    );
  }
}

const privacyUrl = String.fromEnvironment('PRIVACY_URL');
const termsUrl = String.fromEnvironment('TERMS_URL');

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final phone = TextEditingController(), code = TextEditingController();
  final email = TextEditingController(), password = TextEditingController();
  bool byPhone = true,
      register = false,
      busy = false,
      sent = false,
      agreed = false;
  int wait = 0;
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    for (final c in [phone, code, email, password]) {
      c.dispose();
    }
    super.dispose();
  }

  String get e164 => '+86${phone.text.trim()}';

  bool checkAgreed() {
    if (!agreed) message(context, '请先阅读并同意用户协议和隐私政策');
    return agreed;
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

  Future<void> sendCode() async {
    if (!checkAgreed()) return;
    if (!RegExp(r'^1\d{10}$').hasMatch(phone.text.trim())) {
      message(context, '请输入 11 位手机号');
      return;
    }
    await run(() async {
      await Supabase.instance.client.auth.signInWithOtp(phone: e164);
      setState(() {
        sent = true;
        wait = 60;
      });
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted || wait <= 1) {
          t.cancel();
          if (mounted) setState(() => wait = 0);
          return;
        }
        setState(() => wait--);
      });
      if (mounted) message(context, '验证码已发送');
    });
  }

  Future<void> verifyCode() async {
    if (!checkAgreed()) return;
    if (code.text.trim().length < 4) {
      message(context, '请输入短信里的验证码');
      return;
    }
    await run(
      () => Supabase.instance.client.auth.verifyOTP(
        phone: e164,
        token: code.text.trim(),
        type: OtpType.sms,
      ),
    );
  }

  Future<void> emailSubmit() async {
    if (!checkAgreed()) return;
    if (!email.text.contains('@') || password.text.length < 8) {
      message(context, '请输入邮箱和至少 8 位密码');
      return;
    }
    await run(() async {
      final auth = Supabase.instance.client.auth;
      if (register) {
        final r = await auth.signUp(
          email: email.text.trim(),
          password: password.text,
          emailRedirectTo: 'com.example.asusual://login-callback',
        );
        if (r.session == null && mounted) message(context, '请打开邮箱确认注册链接，再回来登录');
      } else {
        await auth.signInWithPassword(
          email: email.text.trim(),
          password: password.text,
        );
      }
    });
  }

  void openStatement(String url, Widget page) {
    if (url.isEmpty) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    } else {
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(
                  height: 40,
                  child: CustomPaint(painter: RainbowPainter()),
                ),
                const SizedBox(height: 20),
                const Text(
                  '如常',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  '帮一家人把看病的事，整理在一个地方。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 28),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('手机号')),
                    ButtonSegment(value: false, label: Text('邮箱')),
                  ],
                  selected: {byPhone},
                  onSelectionChanged: lightSelect((v) => setState(() => byPhone = v.first)),
                ),
                const SizedBox(height: 16),
                if (byPhone) ...[
                  TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    maxLength: 11,
                    decoration: const InputDecoration(
                      labelText: '手机号',
                      prefixText: '+86 ',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: code,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          decoration: const InputDecoration(
                            labelText: '验证码',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 54,
                        child: OutlinedButton(
                          onPressed: lightPress(busy || wait > 0 ? null : sendCode),
                          child: Text(
                            wait > 0 ? '$wait 秒后重发' : (sent ? '重新发送' : '获取验证码'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  BigButton(
                    busy ? '请稍候…' : '登录',
                    onPressed: busy || !sent ? null : verifyCode,
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      '没有账号的手机号，验证后会自动注册。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ),
                ] else ...[
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: '邮箱'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: '密码（至少 8 位）'),
                  ),
                  BigButton(
                    busy ? '请稍候…' : (register ? '注册' : '登录'),
                    onPressed: busy ? null : emailSubmit,
                  ),
                  TextButton(
                    onPressed: lightPress(busy ? null : () => setState(() => register = !register)),
                    child: Text(register ? '已有账号，去登录' : '没有账号，注册一个'),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Checkbox(
                      value: agreed,
                      onChanged: (v) => setState(() => agreed = v == true),
                    ),
                    Expanded(
                      child: Wrap(
                        children: [
                          const Text('我已阅读并同意'),
                          GestureDetector(
                            onTap: () =>
                                openStatement(termsUrl, const TermsPage()),
                            child: const Text(
                              '《用户协议》',
                              style: TextStyle(color: teal),
                            ),
                          ),
                          const Text('和'),
                          GestureDetector(
                            onTap: () =>
                                openStatement(privacyUrl, const PrivacyPage()),
                            child: const Text(
                              '《隐私政策》',
                              style: TextStyle(color: teal),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final RecordStore store;
  int tab = 0;
  bool syncing = false, again = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store = RecordStore(Supabase.instance.client)..addListener(changed);
    deleteUnscopedRecordings();
    store
        .start()
        .then((_) => Purchases.instance.init(store))
        .catchError((_) {});
    openVisitPackPage = (context, store) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      if (mounted) setState(() => tab = 2);
    };
    notifications.onOpen = _openFromNotification;
    final pending = notifications.pendingId;
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openFromNotification(pending),
      );
    }
  }

  String? _lastNotice;
  DateTime? _lastNoticeAt;

  void _openFromNotification(String payload) {
    if (!mounted) return;
    final now = DateTime.now();
    if (_lastNotice == payload &&
        _lastNoticeAt != null &&
        now.difference(_lastNoticeAt!) < const Duration(seconds: 2))
      return;
    _lastNotice = payload;
    _lastNoticeAt = now;
    notifications.pendingId = null;
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (payload.startsWith('prep:')) {
      setState(() => tab = 2);
      return;
    }
    setState(() => tab = 3);
  }

  void changed() {
    if (!mounted) return;
    setState(() {});
    reschedule();
  }

  Future<void> reschedule() async {
    if (syncing) {
      again = true;
      return;
    }
    syncing = true;
    try {
      do {
        again = false;
        await notifications.sync(store.remindersForThisPhone);
      } while (again && mounted);
    } catch (_) {
    } finally {
      syncing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      store.refresh().catchError((_) {});
      reschedule();
      if (isIos)
        store.client.functions
            .invoke('pay', body: {'action': 'apple_refresh'})
            .then((_) => store.refreshStatus())
            .catchError((_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    notifications.onOpen = null;
    openVisitPackPage = null;
    store.removeListener(changed);
    store.dispose();
    super.dispose();
  }

  void openAdd() {
    if (!store.canEdit()) {
      message(context, '你只能看${store.current.name}的资料，不能添加。可以先在顶部切换到自己。');
      return;
    }
    showSheet<void>(
      context,
      SheetFrame(
        title: '要记什么？',
        children: [
          BigChoice(
            icon: Icons.photo_camera_outlined,
            title: '拍报告',
            subtitle: '化验单、片子报告、出院小结',
            onTap: () {
              Navigator.pop(context);
              openShoot(context, store);
            },
          ),
          BigChoice(
            icon: Icons.edit_note,
            title: '记点什么',
            subtitle: '想到什么写什么，也可以直接说',
            onTap: () {
              Navigator.pop(context);
              openJournal(context, store);
            },
          ),
          BigChoice(
            icon: Icons.event_outlined,
            title: '加日程',
            subtitle: '检查、用药、复健或其他',
            onTap: () {
              Navigator.pop(context);
              openPlanEditor(context, store);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (store.loading) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = switch (tab) {
        0 => TodayTab(store: store, onReschedule: reschedule),
        1 => DocsTab(store: store),
        2 => VisitTab(store: store),
        _ => PlanTab(store: store),
      };
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (store.error != null)
              MaterialBanner(
                content: Text(store.error!),
                actions: [
                  TextButton(
                    onPressed: lightPress(() => store.refresh().catchError((_) {})),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ValueListenableBuilder<bool>(
              valueListenable: tabGuideVisible,
              builder: (context, show, _) {
                if (!show) return const SizedBox.shrink();
                return ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                    child: TabGuideCard(
                      onDismiss: () {
                        dismissTabGuide();
                      },
                    ),
                  ),
                );
              },
            ),
            Expanded(child: body),
          ],
        ),
      ),
      floatingActionButton: SizedBox(
        width: 62,
        height: 62,
        child: FloatingActionButton(
          onPressed: lightPress(openAdd),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          backgroundColor: teal,
          foregroundColor: Colors.white,
          elevation: 2,
          tooltip: '添加',
          child: const Icon(Icons.add, size: 30),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: HomeNavBar(
        tab: tab,
        onSelect: (i) => setState(() => tab = i),
      ),
    );
  }
}

/// 底部四个页面。高度跟着系统字号长高，避免字被底栏裁掉。
double homeNavBarHeight(TextScaler scaler) {
  final text = scaler.scale(13) * 1.45;
  final height = 8 + 27 + 6 + text + 12;
  return height < 72 ? 72 : height;
}

class HomeNavBar extends StatelessWidget {
  const HomeNavBar({super.key, required this.tab, required this.onSelect});
  final int tab;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconData icon, String label) {
      final on = tab == i;
      return Expanded(
        child: InkWell(
          onTap: lightPress(() => onSelect(i)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: on ? teal : muted, size: 27),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: on ? teal : muted,
                    fontWeight: on ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return BottomAppBar(
      color: Colors.white,
      height: homeNavBarHeight(MediaQuery.textScalerOf(context)),
      padding: EdgeInsets.zero,
      shape: const AutomaticNotchedShape(
        RoundedRectangleBorder(),
        RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
      ),
      notchMargin: 6,
      child: Row(
        children: [
          item(0, Icons.wb_sunny_outlined, '今天'),
          item(1, Icons.description_outlined, '报告'),
          const SizedBox(width: 72),
          item(2, Icons.medical_services_outlined, '就诊'),
          item(3, Icons.event_note_outlined, '日程'),
        ],
      ),
    );
  }
}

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
