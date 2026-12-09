# 验证记录

## v0.4

- Claude 的环境没有 Flutter / Dart / Deno，也不能联网，**没有编译**，也没有运行测试。
- 已做：所有 Dart 文件的括号与字符串配对检查；逐行核对接口用法；第三方接口按 2026 年 10 月的公开文档编写（Supabase Send SMS 钩子、阿里云短信 SendSms、支付宝 App 支付、微信支付 APIv3、App Store Server API）。
- 需要在本机验证：`flutter analyze`、`flutter test`、`deno test supabase/functions`；真机验证手机号登录、家人邀请（两个账号）、理赔 PDF（中文字体）、苹果沙盒付款、支付宝和微信支付的付款通知。
- 支付先用小额测试价格（`PRICE_*_FEN` 设为 1）跑通，再改回正式价格。
