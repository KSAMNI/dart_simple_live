import 'package:simple_live_app/app/constant.dart';

/// 多平台内置 WebView 登录配置
class WebLoginSiteConfig {
  /// 通用桌面端 Chrome UA
  static const String desktopChromeUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// 平台标识
  final String siteId;

  /// 登录页入口地址
  final String loginUrl;

  /// 需要提取并汇总 Cookie 的域名地址列表
  final List<String> cookieUrls;

  /// 必须全部存在的 Cookie 键名
  final List<String> requiredCookies;

  /// 至少存在其一的 Cookie 键名
  final List<String> anyOfCookies;

  /// WebView 使用的 User-Agent
  final String userAgent;

  const WebLoginSiteConfig({
    required this.siteId,
    required this.loginUrl,
    required this.cookieUrls,
    this.requiredCookies = const [],
    this.anyOfCookies = const [],
    this.userAgent = desktopChromeUserAgent,
  });

  /// 根据平台标识构建对应的 Web 登录配置
  factory WebLoginSiteConfig.forSite(String siteId) {
    switch (siteId) {
      case Constant.kBiliBili:
        return const WebLoginSiteConfig(
          siteId: Constant.kBiliBili,
          loginUrl: 'https://passport.bilibili.com/login',
          cookieUrls: [
            'https://bilibili.com/',
            'https://live.bilibili.com/',
          ],
          requiredCookies: ['SESSDATA', 'bili_jct'],
        );

      case Constant.kHuya:
        return const WebLoginSiteConfig(
          siteId: Constant.kHuya,
          loginUrl: 'https://www.huya.com/',
          cookieUrls: [
            'https://www.huya.com/',
            'https://huya.com/',
            'https://l.huya.com/',
          ],
          requiredCookies: ['udb_uid', 'udb_biztoken'],
          userAgent: desktopChromeUserAgent,
        );

      case Constant.kDouyin:
        return const WebLoginSiteConfig(
          siteId: Constant.kDouyin,
          loginUrl: 'https://live.douyin.com/',
          cookieUrls: [
            'https://live.douyin.com/',
            'https://www.douyin.com/',
            'https://douyin.com/',
          ],
          anyOfCookies: ['sessionid', 'sessionid_ss'],
          userAgent: desktopChromeUserAgent,
        );

      case Constant.kDouyu:
        return const WebLoginSiteConfig(
          siteId: Constant.kDouyu,
          loginUrl: 'https://www.douyu.com/',
          cookieUrls: [
            'https://douyu.com/',
            'https://www.douyu.com/',
            'https://passport.douyu.com/',
          ],
          requiredCookies: ['acf_uid'],
          anyOfCookies: ['acf_auth', 'acf_auth_wl', 'acf_dmjwt_token', 'acf_stk', 'acf_ltkid'],
          userAgent: desktopChromeUserAgent,
        );

      default:
        throw UnsupportedError('暂不支持该平台的 Web 登录: $siteId');
    }
  }

  /// 判断当前提取的 Cookie 映射是否已满足该平台的登录判定条件
  bool hasLoginCookies(Map<String, String> cookies) {
    // 校验所有必需字段均非空
    for (final key in requiredCookies) {
      if ((cookies[key] ?? '').trim().isEmpty) {
        return false;
      }
    }

    // 校验任选字段组至少命中一项
    if (anyOfCookies.isNotEmpty) {
      final matched = anyOfCookies.any((key) => (cookies[key] ?? '').trim().isNotEmpty);
      if (!matched) {
        return false;
      }
    }

    return requiredCookies.isNotEmpty || anyOfCookies.isNotEmpty
        ? true
        : cookies.isNotEmpty;
  }
}
