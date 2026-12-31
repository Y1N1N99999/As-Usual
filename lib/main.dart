import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'docs.dart';
import 'domain.dart';
import 'local_audio.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoThemeData, CupertinoTextThemeData;
import 'notifications.dart';
import 'plan.dart';
import 'pro.dart';
import 'statements.dart';
import 'store.dart';
import 'rc_theme.dart';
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
  runApp(const StartupApp());
}

class StartupApp extends StatefulWidget {
  const StartupApp({super.key});
  @override
  State<StartupApp> createState() => _StartupAppState();
}

class _StartupAppState extends State<StartupApp> {
  late Future<String?> _boot = _initialize();

  void _retry() => setState(() => _boot = _initialize());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _boot,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) {
          return Directionality(
            textDirection: TextDirection.ltr,
            child: ColoredBox(
              color: rcPaper,
              child: Center(
                child: Text(
                  '如常',
                  style: rcWordmarkStyle(390).copyWith(
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          );
        }
        if (s.hasError) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(),
            home: Scaffold(
              body: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          '初始化失败，请重试',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16, height: 1.6, color: ink),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: _retry, child: const Text('重试')),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return App(problem: s.data);
      },
    );
  }
}

Future<String?> _initialize() async {
  final ready = Future.wait([
    notifications.init().catchError((_) {}),
    loadTabGuide(),
  ]);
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
  await ready;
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
  return problem;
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),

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
    fontFamily: rcData,
    colorScheme: ColorScheme.fromSeed(
      seedColor: rcPine,
      primary: rcPine,
      onPrimary: rcReverse,
      secondary: const Color(0xff8d5b45),
      onSecondary: Colors.white,
      surface: pageBg,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: pageBg,
      surfaceContainerLow: pageBg,
      surfaceContainer: pageBg,
      surfaceContainerHigh: sand,
      surfaceContainerHighest: sand,
      primaryContainer: tealSoft,
      onPrimaryContainer: teal,
      secondaryContainer: tealSoft,
      onSecondaryContainer: teal,
      outlineVariant: line,
      onSurfaceVariant: muted,
      outline: muted,
      onSurface: ink,
      error: rose,
      onError: Colors.white,
    ),
  );
  final text = base.textTheme.apply(
    bodyColor: ink,
    displayColor: ink,
    fontFamily: rcData,
    fontFamilyFallback: const [rcSong, ...rcSongFallback],
  );
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(controlRadius),
  );
  return base.copyWith(
    scaffoldBackgroundColor: rcPaper,
    canvasColor: pageBg,
    splashFactory: InkRipple.splashFactory,
    cupertinoOverrideTheme: const CupertinoThemeData(
      primaryColor: rcPine,
      scaffoldBackgroundColor: pageBg,
      barBackgroundColor: pageBg,
      textTheme: CupertinoTextThemeData(
        dateTimePickerTextStyle: TextStyle(
          color: ink,
          fontFamily: rcData,
          fontFamilyFallback: rcSongFallback,
          fontSize: 20,
        ),
      ),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: pageBg,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
    ),
    menuTheme: const MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(pageBg),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: pageBg,
      headerBackgroundColor: pageBg,
      headerForegroundColor: ink,
      surfaceTintColor: Colors.transparent,
    ),
    timePickerTheme: const TimePickerThemeData(
      backgroundColor: pageBg,
      dialBackgroundColor: tealSoft,
      dialHandColor: teal,
    ),

    textTheme: text.copyWith(
      headlineMedium: rcPageTitleStyle(),
      titleLarge: rcSectionTitleStyle(),
      bodyLarge: rcBodyStyle(),
      bodyMedium: rcBodyStyle(),
      bodySmall: rcSongStyle(size: 12.5, height: 1.7, trackingEm: 0.02, color: rcSoft),
      labelLarge: rcSongStyle(
        size: 16,
        weight: FontWeight.w600,
        height: 1.7,
        trackingEm: 0.10,
      ),
      titleMedium: rcSongStyle(
        size: 16,
        weight: FontWeight.w600,
        height: 1.48,
        trackingEm: 0.06,
      ),
      titleSmall: rcSongStyle(
        size: 14,
        weight: FontWeight.w600,
        height: 1.48,
        trackingEm: 0.05,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: pageBg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: ink,
      titleTextStyle: rcPageTitleStyle().copyWith(fontSize: 22),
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
      fillColor: sand,
      hintStyle: const TextStyle(color: muted),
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
        backgroundColor: rcPine,
        foregroundColor: rcReverse,
        disabledBackgroundColor: line,
        disabledForegroundColor: muted,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: controlShape,
      ),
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
        return pageBg;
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      titleTextStyle: rcPanelTitleStyle(),
      contentTextStyle: rcBodyStyle(),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ivory,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: muted,
      textColor: ink,
      titleTextStyle: TextStyle(
        fontFamily: rcData,
        fontFamilyFallback: rcSongFallback,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: ink,
        height: 1.35,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: rcData,
        fontFamilyFallback: rcSongFallback,
        fontSize: 12.5,
        color: muted,
        height: 1.7,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: teal,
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
      backgroundColor: Colors.transparent,
      body: JournalScaffold(
        child: SafeArea(
          child: PageColumn(
            maxWidth: formMaxWidth,
            child: SoftArrive(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 38),
                    const Center(child: RcSignature()),
                    const SizedBox(height: 8),
                    const Text(
                      '帮一家人把看病的事，整理在一个地方。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, fontSize: 15, height: 1.5),
                    ),
                    const SizedBox(height: 28),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment(value: true, label: Text('手机号')),
                              ButtonSegment(value: false, label: Text('邮箱')),
                            ],
                            selected: {byPhone},
                            onSelectionChanged: lightSelect(
                              (v) => setState(() => byPhone = v.first),
                            ),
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
                              decoration: const InputDecoration(labelText: '邮箱'),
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
                                    : () => setState(() => register = !register),
                              ),
                              child: Text(register ? '已有账号，去登录' : '没有账号，注册一个'),
                            ),
                          ],
                        ],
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
      ),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key, this.preview});
  final RecordStore? preview;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final RecordStore store;
  int tab = 0;
  bool syncing = false, again = false;
  final _tabKeys = List.generate(3, (_) => GlobalKey());
  final _todayHeading = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.preview != null) {
      store = widget.preview!..addListener(changed);
      openVisitPackPage = (context, store) {
        Navigator.of(context).popUntil((r) => r.isFirst);
        if (mounted) setState(() => tab = 2);
      };
      return;
    }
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

  int _noticeGen = 0;
  String? lockedMemberId;
  String? lockedEventId;
  String? noticeError;
  int? _reminderFingerprint;
  String? _reminderDay;
  String _todayDate = newDay();

  Future<void> _openFromNotification(String payload) async {
    if (!mounted) return;
    final now = DateTime.now();
    if (_lastNotice == payload &&
        _lastNoticeAt != null &&
        now.difference(_lastNoticeAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastNotice = payload;
    _lastNoticeAt = now;
    notifications.pendingId = null;
    final gen = ++_noticeGen;
    setState(() {
      noticeError = null;
      lockedMemberId = null;
      lockedEventId = null;
    });
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (store.loading) {
      await store.start().catchError((_) {});
    }
    if (!mounted || gen != _noticeGen) return;
    final id = payload.startsWith('prep:') ? payload.substring(5) : payload;
    final event = store.byId(id);
    if (event == null ||
        event.kind != 'reminder' ||
        store.memberById(event.memberId) == null ||
        !store.visibleMembers.any((m) => m.id == event.memberId)) {
      setState(() {
        noticeError = '这条日程已删除或无法查看';
        tab = payload.startsWith('prep:') ? 2 : 0;
      });
      return;
    }
    await store.setCurrent(event.memberId);
    if (!mounted || gen != _noticeGen) return;
    setState(() {
      lockedMemberId = event.memberId;
      lockedEventId = event.id;
      tab = payload.startsWith('prep:') ? 2 : 0;
    });
  }

  void changed() {
    if (!mounted) return;
    setState(() {});
    if (store.loading || store.error != null || store.isPreview) return;
    final today = newDay();
    final fingerprint = Object.hash(
      today,
      Object.hashAllUnordered(
        store.remindersForThisPhone.map((r) => Object.hash(r.id, r.revision)),
      ),
    );
    if (fingerprint == _reminderFingerprint && today == _reminderDay) return;
    unawaited(reschedule(fingerprint: fingerprint, day: today));
  }

  Future<void> reschedule({int? fingerprint, String? day}) async {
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
      if (fingerprint != null) {
        _reminderFingerprint = fingerprint;
        _reminderDay = day;
      }
    } catch (_) {
      // Keep the previous fingerprint unset so the next change or resume retries.
      _reminderFingerprint = null;
      _reminderDay = null;
    } finally {
      syncing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !store.isPreview) {
      store.refresh().catchError((_) {});
      if (!store.loading && store.error == null) unawaited(reschedule());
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

  Future<void> openAdd() async {
    if (store.loading || store.members.isEmpty || !store.agendaReady) {
      message(context, '正在读取档案，请稍候');
      return;
    }
    var memberId = store.current.id;
    if (tab == 0 && store.familyOverview) {
      final writable = [
        for (final m in store.visibleMembers)
          if (store.canEdit(m.id)) m,
      ];
      if (writable.isEmpty) {
        message(context, '现在没有可以写入的家人档案');
        return;
      }
      final picked = await showSheet<String>(
        context,
        SheetFrame(
          title: '这次为谁添加？',
          children: [
            for (final m in writable)
              ListTile(
                title: Text(store.displayName(m)),
                onTap: () => Navigator.pop(context, m.id),
              ),
          ],
        ),
      );
      if (picked == null) return;
      memberId = picked;
      await store.setCurrent(memberId);
    }
    if (!store.canEdit(memberId)) {
      message(context, '你只能看${store.displayName(store.current)}的资料，不能添加。');
      return;
    }
    if (!mounted) return;
    showSheet<void>(
      context,
      SheetFrame(
        title: '添加',
        children: addChoices(
          context,
          store,
          memberId: memberId,
          date: tab == 0 ? _todayDate : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if ((store.loading && !(tab == 0 && store.agendaReady)) ||
        (store.error != null && !store.agendaReady)) {
      body = Center(
        child: Text(
          '如常',
          style: rcWordmarkStyle(390),
        ),
      );
    } else {
      body = switch (tab) {
        0 => TodayTab(
          store: store,
          onReschedule: reschedule,
          headingKey: _todayHeading,
          lockedEventId: lockedEventId,
          noticeError: noticeError,
          onDateChanged: (value) => _todayDate = value,
        ),
        1 => DocsTab(key: ValueKey(store.current.id), store: store),
        _ => VisitTab(
          store: store,
          lockedMemberId: lockedMemberId,
          lockedEventId: lockedEventId,
          noticeError: noticeError,
        ),
      };
    }
    final home = Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (store.isPreview)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  '离线预览 · 示例数据，退出后不保存',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ),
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
            Expanded(child: body),
          ],
        ),
      ),
      bottomNavigationBar: HomeNavBar(
        tab: tab,
        onSelect: (i) => setState(() {
          tab = i;
          store.familyOverview = false;
          noticeError = null;
          lockedMemberId = null;
          lockedEventId = null;
        }),
        onAdd: openAdd,
        itemKeys: _tabKeys,
      ),
    );
    return Stack(
      children: [
        RcPaper(
          surface: tab == 0 ? RcSurface.home : RcSurface.inner,
          child: const SizedBox.expand(),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: home,
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: tabWalkthroughVisible,
          builder: (context, show, _) {
            if (!show || store.loading || store.error != null)
              return const SizedBox.shrink();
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

List<Widget> addChoices(
  BuildContext context,
  RecordStore store, {
  String? memberId,
  String? date,
}) {
  return [
    BigChoice(
      icon: Icons.event_outlined,
      title: '加日程',
      subtitle: '就诊、检查、治疗、用药或其他',
      onTap: () {
        Navigator.pop(context);
        openPlanEditor(
          context,
          store,
          preset: date == null ? null : {'date': date},
        );
      },
    ),
    BigChoice(
      icon: Icons.photo_camera_outlined,
      title: '拍报告',
      subtitle: '拍照或从相册、文件导入',
      onTap: () {
        Navigator.pop(context);
        openShoot(context, store, memberId: memberId);
      },
    ),
    BigChoice(
      icon: Icons.edit_note,
      title: '我想问医生',
      subtitle: '保存在「就诊」里',
      onTap: () {
        Navigator.pop(context);
        openQuestion(context, store);
      },
    ),
  ];
}

/// 底部三个页面和添加入口。高度跟着系统字号长高，避免字被底栏裁掉。
double homeNavBarHeight(TextScaler scaler) {
  final text = scaler.scale(12) * 1.8;
  final height = 8 + 20 + 2 + text + 8;
  return height < 76 ? 76 : height;
}

class HomeNavBar extends StatelessWidget {
  const HomeNavBar({
    super.key,
    required this.tab,
    required this.onSelect,
    required this.onAdd,
    this.itemKeys,
  });
  final int tab;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;
  final List<GlobalKey>? itemKeys;

  @override
  Widget build(BuildContext context) {
    Widget item(int i, String label, String icon) {
      final on = tab == i;
      return Expanded(
        child: InkWell(
          key: itemKeys?[i],
          onTap: lightPress(() => onSelect(i)),
          child: SizedBox(
            height: homeNavBarHeight(MediaQuery.textScalerOf(context)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                RcSvg(
                  icon,
                  color: on ? rcPine : rcSoft,
                  width: 20,
                  height: 20,
                  strokeWidth: on ? 1.85 : 1.55,
                  fillOpacity: on ? 0.15 : 0,
                ),
                const SizedBox(height: 2),
                Text(label, style: rcNavStyle(selected: on)),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: rcNavLine, width: 0.5)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: homeNavBarHeight(MediaQuery.textScalerOf(context)),
            child: Row(
              children: [
                item(0, '今天', 'assets/icons/home.svg'),
                const SizedBox(width: 12),
                item(1, '报告', 'assets/icons/page.svg'),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: lightPress(onAdd),
                    child: SizedBox(
                      height: homeNavBarHeight(
                        MediaQuery.textScalerOf(context),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const RcSvg(
                            'assets/icons/plus.svg',
                            color: rcPine,
                            width: 20,
                            height: 20,
                          ),
                          const SizedBox(height: 2),
                          Text('+', style: rcNavStyle(selected: true)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                item(2, '就诊', 'assets/icons/archive.svg'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
