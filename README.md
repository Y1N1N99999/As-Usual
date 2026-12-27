# 如常

如常帮助家人管理日程、报告与就诊资料。此分支以 Android 为验证平台。原有数据库无需为本次界面改动清空或重建。

## 功能

- **今天**集中展示个人或家庭日程。点年月打开全年日历。时间按 24 小时制显示。
- **报告**默认打开近一个月的检验。可按类型、日期或关键词查找，打开原件或查看有原始异常标记的指标对比。
- **就诊**集中管理问题、当前用药和就诊资料。可以直接点「已就诊」命名保存，也可以结束录音后再命名。原有就诊记录可以查询。
- **加号**提供加日程、拍报告、我想问医生三个入口。历史数据照常保留。
- **家人一起看**：6 位邀请码，权限“只能看 / 可以帮忙改”，只能看指定的那一位家人，随时取消；有新报告、新看病笔记时，对方打开 App 能看到“家人动态”。（家庭版）
- **看病录音**：录音、转文字、整理成笔记，要做的事一键加进日程。（每月 20 次，免费版也能用）
- **家庭版与价格**：苹果手机用苹果内购（¥12/月、¥98/年，自动续订）；安卓用支付宝、微信支付（一次买一个月或一年）；礼品卡（安卓）；兑换码。
- **登录**：手机号验证码（阿里云短信）或邮箱。
- **我们的承诺**、大字模式、日程提醒、删除全部原件。
- 免费版：只管自己；报告识别每月 30 页、每小时 30 页；看病录音每月 20 次；原件空间 1 GB（家庭版 20 GB，识别每月 600 页）。额度都在云端按实际页数计数。

## 一、Android 工程

已有 Android 工程与字体位于仓库中。使用 Flutter、JDK 和 Android SDK，直接在项目根目录执行下列命令。请保留已有测试与原工程签名。

```bat
flutter pub get
flutter analyze
flutter test
```

独立预览包用模拟数据，无需账号，进程退出后重置。不要填写真实资料。

```bat
flutter build apk --profile --target=tool/preview.dart --target-platform android-arm64
```

正常使用请从原开发机读取未纳入版本控制的 `config.json`，使用默认入口构建。请不要上传任何签名文件或服务端密钥。

```bat
flutter build apk --release --dart-define-from-file=config.json
```

## 二、云端（Supabase）

1. SQL Editor 依次执行 `supabase/migrations/001`、`002`、`003`。
2. 部署云函数：

```text
supabase functions deploy recognize
supabase functions deploy visit
supabase functions deploy pay
supabase functions deploy pay-notify --no-verify-jwt
supabase functions deploy sms-hook --no-verify-jwt
```

3. 复制 `config.example.json` 为 `config.json` 并填写。`WECHAT_APP_ID` 没有可留空（微信支付按钮会不可点）；`PRIVACY_URL`、`TERMS_URL` 填你们的用户协议和隐私政策网页，上架前必须有。

## 三、手机号登录（阿里云短信）

1. 阿里云短信服务：申请签名和验证码模板（模板变量名为 `code`），创建 AccessKey（建议用只授权短信的子账号）。
2. Supabase → Authentication → Providers 打开 Phone；→ Hooks 添加 **Send SMS** 钩子，类型 HTTPS，地址为 `https://你的项目.supabase.co/functions/v1/sms-hook`，生成密钥。短信的全局条数在 Authentication → Rate Limits 里设置；人机验证在 Bot and Abuse Protection 里打开（需要你自己的 hCaptcha 或 Turnstile 密钥，仓库里没有，也不能代开）。App 未勾选协议不会发验证码。`sms-hook` 另外把每个手机号限制为每小时 5 条、两条至少间隔 60 秒，这要在应用迁移并部署 `sms-hook` 之后才生效。
3. 设置密钥：

```text
supabase secrets set SEND_SMS_HOOK_SECRET="v1,whsec_钩子密钥"
supabase secrets set ALIYUN_ACCESS_KEY_ID=… ALIYUN_ACCESS_KEY_SECRET=… ALIYUN_SMS_SIGN=短信签名 ALIYUN_SMS_TEMPLATE=SMS_模板编号
```

## 四、收费

### 苹果内购（iOS）
1. App Store Connect 里建一个订阅组，两个自动续订订阅：`family.monthly`（¥12/月）、`family.yearly`（¥98/年）。Xcode 里给 Runner 打开 In-App Purchase 能力。
2. 用户与访问 → 集成 → App Store Connect API，创建 **In-App Purchase** 密钥，下载 .p8。
3. `supabase secrets set APPLE_ISSUER_ID=… APPLE_KEY_ID=… APPLE_BUNDLE_ID=com.example.asUsual APPLE_PRIVATE_KEY="$(cat 密钥.p8)"`

按苹果规定，iOS 上卖会员只能用苹果内购；App 内用自有兑换码解锁功能可能过不了审核，所以兑换码入口默认只在安卓显示（`REDEEM_ON_IOS`）。保险公司客户、礼品卡在安卓兑换后，同一账号在苹果手机上也能用。

### 支付宝（安卓）
开放平台创建应用、开通“App 支付”，用 RSA2 密钥：
`supabase secrets set ALIPAY_APP_ID=… ALIPAY_APP_PRIVATE_KEY="PKCS8 格式应用私钥" ALIPAY_PUBLIC_KEY="支付宝公钥"`

### 微信支付（安卓）
开放平台创建移动应用（填安卓包名和签名）拿到 AppID，与商户号绑定；商户平台设置 APIv3 密钥、下载商户证书、开通微信支付公钥：
`supabase secrets set WECHAT_APP_ID=… WECHAT_MCH_ID=… WECHAT_MCH_SERIAL=商户证书序列号 WECHAT_MCH_PRIVATE_KEY="商户私钥" WECHAT_API_V3_KEY=… WECHAT_PAY_PUBLIC_KEY="微信支付公钥"`
并把 AppID 填进 `config.json` 的 `WECHAT_APP_ID`。

价格默认 ¥12 / ¥98 / 礼品卡 ¥98，可用 `PRICE_MONTH_FEN`、`PRICE_YEAR_FEN`、`PRICE_GIFT_FEN` 修改（单位：分），App 上显示的价格要同步改。

### 兑换码（试用）
在 SQL Editor 里执行，例如发放 500 个一年码：

```sql
select public.make_codes(500, 365, 'trial', '试用-2026Q4');
```

## 五、阿里云百炼

同 v0.3：`supabase secrets set DASHSCOPE_API_KEY=…`，模型可用 `OCR_MODEL`、`ASR_MODEL`、`NOTE_MODEL` 修改。

## 六、运行

```bat
flutter run --dart-define-from-file=config.json
```

## 文件

`lib/`：`main.dart`（登录和主导航）、`family.dart`（家人、邀请、动态、承诺）、`pro.dart`（家庭版和付款）、`today.dart`、`docs.dart`、`visit.dart`、`plan.dart`、`domain.dart`、`store.dart`、`ui_common.dart`、`notifications.dart`。
`supabase/`：迁移、云函数 `recognize`、`visit`、`pay`、`pay-notify`、`sms-hook` 和共用代码 `_shared`。
