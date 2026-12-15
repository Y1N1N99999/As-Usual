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
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '如常',
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: appTheme(),
      home: problem != null
          ? Scaffold(
              body: SafeArea(
                child: PageColumn(
                  maxWidth: formMaxWidth,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        problem!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.6,
                          color: ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          : const AuthGate(),
    );
  }
}

OutlineInputBorder _fieldBorder(Color color, [double width = 1]) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(controlRadius),
      borderSide: BorderSide(color: color, width: width),
    );

ThemeData appTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xffc48b6a),
      primary: teal,
      onPrimary: Colors.white,
      secondary: const Color(0xff8d5b45),
      onSecondary: Colors.white,
      surface: pageBg,
      onSurface: ink,
      error: rose,
      onError: Colors.white,
    ),
  );
  final text = base.textTheme.apply(bodyColor: ink, displayColor: ink);
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(controlRadius),
  );
  return base.copyWith(
    scaffoldBackgroundColor: pageBg,
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 34,
        fontWeight: FontWeight.w600,
        height: 1.15,
        color: ink,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.3,
        color: ink,
      ),
      bodyLarge: text.bodyLarge?.copyWith(
        fontSize: 16,
        height: 1.55,
        color: ink,
      ),
      bodyMedium: text.bodyMedium?.copyWith(
        fontSize: 15,
        height: 1.5,
        color: ink,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: pageBg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: ink,
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
    splashColor: teal.withValues(alpha: 0.08),
    highlightColor: teal.withValues(alpha: 0.04),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: teal,
      selectionColor: tealSoft,
      selectionHandleColor: teal,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: teal),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ivory,
      hintStyle: const TextStyle(color: Color(0xff8a7768)),
      labelStyle: const TextStyle(color: muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: _fieldBorder(const Color(0x00000000)),
      enabledBorder: _fieldBorder(const Color(0x00000000)),
      focusedBorder: _fieldBorder(teal, 1.6),
      errorBorder: _fieldBorder(rose),
      focusedErrorBorder: _fieldBorder(rose, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: line,
        disabledForegroundColor: muted,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: controlShape,
      ).copyWith(backgroundBuilder: deepGreenButtonFace),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: teal,
        backgroundColor: sand,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        side: BorderSide.none,
        shape: controlShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: teal),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: ink),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return teal;
        return Colors.white;
      }),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: const BorderSide(color: muted, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: sand,
      selectedColor: teal,
      disabledColor: sand,
      side: BorderSide.none,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(
          BorderSide(color: Color(0x00000000)),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return teal;
          return sand;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return ink;
        }),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 2,
      backgroundColor: ink,
      contentTextStyle: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        height: 1.4,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(controlRadius),
      ),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ivory,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      contentTextStyle: const TextStyle(fontSize: 15, height: 1.5, color: ink),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ivory,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: muted,
      textColor: ink,
      titleTextStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: ink,
        height: 1.35,
      ),
      subtitleTextStyle: TextStyle(fontSize: 14, color: muted, height: 1.4),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Colors.transparent,
      foregroundColor: Colors.white,
      elevation: 0,
      highlightElevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    cardTheme: CardThemeData(
      color: ivory,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cardRadius),
      ),
    ),
  );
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

/// 登录页的手机号 / 邮箱切换。选中的一段用深青绿渐变。
class _LoginModeSwitch extends StatelessWidget {
  const _LoginModeSwitch({required this.byPhone, required this.onChanged});
  final bool byPhone;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget segment(String label, bool selected, bool value) {
      return Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: selected ? deepGreenGradient : null,
            color: selected ? null : sand,
          ),
          child: InkWell(
            onTap: selected ? () {} : lightPress(() => onChanged(value)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (selected) ...[
                    const Icon(Icons.check, size: 18, color: Colors.white),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? Colors.white : ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          segment('手机号', byPhone, true),
          segment('邮箱', !byPhone, false),
        ],
      ),
    );
  }
}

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
    return JournalScaffold(
      child: SafeArea(
        child: PageColumn(
          maxWidth: formMaxWidth,
          child: SoftArrive(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(
                    height: 52,
                    child: CustomPaint(painter: RainbowPainter()),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    '如常',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 42,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 8,
                      height: 1.1,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '帮一家人把看病的事，整理在一个地方。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 15, height: 1.5),
                  ),
                  const SizedBox(height: 28),
                  DecoratedBox(
                    decoration: paperCard(radius: 24),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _LoginModeSwitch(
                            byPhone: byPhone,
                            onChanged: (value) =>
                                setState(() => byPhone = value),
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
                                    onPressed: lightPress(
                                      busy || wait > 0 ? null : sendCode,
                                    ),
                                    child: Text(
                                      wait > 0
                                          ? '$wait 秒后重发'
                                          : (sent ? '重新发送' : '获取验证码'),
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
                              padding: EdgeInsets.only(top: 6, bottom: 8),
                              child: Text(
                                '没有账号的手机号，验证后会自动注册。',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 13,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ] else ...[
                            TextField(
                              controller: email,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: '邮箱',
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: password,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: '密码（至少 8 位）',
                              ),
                            ),
                            BigButton(
                              busy ? '请稍候…' : (register ? '注册' : '登录'),
                              onPressed: busy ? null : emailSubmit,
                            ),
                            TextButton(
                              onPressed: lightPress(
                                busy
                                    ? null
                                    : () =>
                                          setState(() => register = !register),
                              ),
                              child: Text(register ? '已有账号，去登录' : '没有账号，注册一个'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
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
                              onTap: () => openStatement(
                                privacyUrl,
                                const PrivacyPage(),
                              ),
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
  final _tabKeys = List.generate(4, (_) => GlobalKey());
  final _todayHeading = GlobalKey();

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
      SheetFrame(title: '要记什么？', children: addChoices(context, store)),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (store.loading) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = switch (tab) {
        0 => TodayTab(
          store: store,
          onReschedule: reschedule,
          headingKey: _todayHeading,
        ),
        1 => DocsTab(store: store),
        2 => VisitTab(store: store),
        _ => PlanTab(store: store),
      };
    }
    final home = Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (store.error != null)
              MaterialBanner(
                content: Text(store.error!),
                backgroundColor: amberSoft,
                contentTextStyle: const TextStyle(color: amber, height: 1.4),
                actions: [
                  TextButton(
                    onPressed: lightPress(
                      () => store.refresh().catchError((_) {}),
                    ),
                    child: const Text('重试'),
                  ),
                ],
              ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                child: KeyedSubtree(
                  key: ValueKey(store.loading ? 'loading' : tab),
                  child: body,
                ),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          gradient: deepGreenGradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
              color: Color(0x380F4C54),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: FloatingActionButton(
          onPressed: lightPress(openAdd),
          elevation: 0,
          highlightElevation: 0,
          hoverElevation: 0,
          focusElevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          tooltip: '添加',
          child: const Icon(Icons.add, size: 28),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: HomeNavBar(
        tab: tab,
        onSelect: (i) => setState(() => tab = i),
        itemKeys: _tabKeys,
      ),
    );
    return Stack(
      children: [
        const ColoredBox(color: pageBg, child: SizedBox.expand()),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: home,
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: tabWalkthroughVisible,
          builder: (context, show, _) {
            if (!show) return const SizedBox.shrink();
            return Positioned.fill(
              child: TabWalkthrough(
                tabKeys: _tabKeys,
                headingKey: _todayHeading,
                onFinished: dismissTabWalkthrough,
              ),
            );
          },
        ),
      ],
    );
  }
}

List<Widget> addChoices(BuildContext context, RecordStore store) {
  return [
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
      subtitle: '想到什么写什么',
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
  ];
}

/// 底部四个页面。高度跟着系统字号长高，避免字被底栏裁掉。
double homeNavBarHeight(TextScaler scaler) {
  final text = scaler.scale(13) * 1.45;
  final height = 6 + 32 + 4 + text + 8;
  return height < 72 ? 72 : height;
}

class HomeNavBar extends StatelessWidget {
  const HomeNavBar({
    super.key,
    required this.tab,
    required this.onSelect,
    this.itemKeys,
  });
  final int tab;
  final ValueChanged<int> onSelect;
  final List<GlobalKey>? itemKeys;

  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconData icon, IconData selected, String label) {
      final on = tab == i;
      return Expanded(
        child: InkWell(
          key: itemKeys?[i],
          onTap: lightPress(() => onSelect(i)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  width: 48,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: on ? sand : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    on ? selected : icon,
                    color: on ? teal : muted,
                    size: 24,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.15,
                    color: on ? teal : muted,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: ivory,
      elevation: 8,
      shadowColor: const Color(0x144A3428),
      child: DecoratedBox(
        decoration: const BoxDecoration(color: ivory),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: homeNavBarHeight(MediaQuery.textScalerOf(context)),
            child: Row(
              children: [
                item(0, Icons.wb_sunny_outlined, Icons.wb_sunny, '今天'),
                item(1, Icons.description_outlined, Icons.description, '报告'),
                const SizedBox(width: 76),
                item(
                  2,
                  Icons.medical_services_outlined,
                  Icons.medical_services,
                  '就诊',
                ),
                item(3, Icons.event_note_outlined, Icons.event_note, '日程'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
