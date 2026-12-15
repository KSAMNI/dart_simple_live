import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';

class DouyuUtils {
  // params
  static String _did = '10000000000000000000000000001501';

  static final int _encCacheTTL = 5 * 60;

  static Map<String, dynamic> _encKey = {};

  // api
  // douyu-enc
  static final _apiDouyuEnc = "https://www.douyu.com/wgapi/livenc/liveweb/websec/getEncryption";

  // safe auth
  static final _apiDouyuPassport = 'https://passport.douyu.com/lapi/passport/iframe/safeAuth';

  // 官方成员登录态接口
  static const String _apiDouyuMemberInfo = 'https://www.douyu.com/lapi/member/api/getInfo';

  static final douyuOrigin = 'https://www.douyu.com';

  static final douyuLoginReferer = 'https://passport.douyu.com/index/login?type=login&client_id=1';

  // douyu-live-stream
  static Map<String, String> requestHeader({String roomId = '', String cookie = '', bool isLogin = false}) {
    var referer = roomId.isEmpty ? douyuOrigin : '$douyuOrigin/$roomId';
    if (isLogin) {
      referer = douyuLoginReferer;
    }
    var res = {
      'accept': '*/*',
      'accept-encoding': 'gzip, deflate, br, zstd',
      'accept-language': 'zh-CN,zh;q=0.9,en;q=0.8,en-GB;q=0.7,en-US;q=0.6,zh-Hans;q=0.5',
      'origin': douyuOrigin,
      'referer': referer,
      "content-type": "application/x-www-form-urlencoded",
      'user-agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.43',
      'cookie': 'dy_did=$_did; acf_did=$_did',
    };
    if (cookie.isNotEmpty) {
      res['cookie'] = cookie;
    }
    return res;
  }

  static void setDyDid(String dy_did) {
    if (dy_did.isNotEmpty) {
      _did = dy_did;
    }
  }

  /// 解析斗鱼官方成员接口返回数据，提取登录态关键字段
  static Map<String, String>? parseMemberInfo(dynamic payload) {
    if (payload is! Map || payload['error'] != 0 || payload['msg'] is! Map) {
      return null;
    }

    // 校验 uid 必须为正整数，防止匿名态或异常值被误判为已登录
    final msg = payload['msg'] as Map;
    final parsedUid = int.tryParse(msg['uid']?.toString().trim() ?? '');
    if (parsedUid == null || parsedUid <= 0) {
      return null;
    }

    // 从 msg.info 中提取昵称与头像，并做好字段回退
    final info = msg['info'] is Map ? msg['info'] as Map : const <dynamic, dynamic>{};
    final rawNickname = info['nickname']?.toString().trim() ?? '';
    final nickname = rawNickname.isNotEmpty
        ? rawNickname
        : (info['nn']?.toString().trim() ?? '');

    final rawAvatar = info['avatar']?.toString().trim() ?? '';
    final avatar = rawAvatar.isNotEmpty
        ? rawAvatar
        : (info['avatar_mid']?.toString().trim() ?? '');

    return <String, String>{
      'uid': parsedUid.toString(),
      'nickname': nickname,
      'avatar': avatar,
    };
  }

  /// 请求官方成员接口权威校验 Web 登录态
  static Future<Map<String, String>?> fetchMemberInfo(String cookie) async {
    if (cookie.trim().isEmpty) {
      return null;
    }

    try {
      // 使用 getText 再手动 jsonDecode，避免服务端返回非标准 Content-Type 导致解析失败
      final header = requestHeader(cookie: cookie)
        ..['accept'] = 'application/json, text/plain, */*';
      final text = await HttpClient.instance.getText(
        _apiDouyuMemberInfo,
        queryParameters: <String, dynamic>{'client_type': '0'},
        header: header,
      );
      return parseMemberInfo(jsonDecode(text));
    } catch (e, s) {
      CoreLog.e('Douyu fetch member info error: ${e.toString()}', s);
      return null;
    }
  }

  /// 合并两段 Cookie：保留 baseCookie 有效字段，并用 overrideCookie 中的非空同名键覆盖
  static String mergeCookies(String baseCookie, String overrideCookie) {
    final merged = <String, String>{};

    // 解析单段 Cookie 并将非空键值对写入结果表
    void apply(String raw) {
      for (final part in raw.split(';')) {
        final trimmed = part.trim();
        if (trimmed.isEmpty) continue;

        final idx = trimmed.indexOf('=');
        if (idx <= 0) continue;

        final key = trimmed.substring(0, idx).trim();
        final value = trimmed.substring(idx + 1).trim();
        if (key.isEmpty || value.isEmpty) continue;

        merged[key] = value;
      }
    }

    apply(baseCookie);
    apply(overrideCookie);

    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// 刷新并保活斗鱼 Cookie，优先保留已通过官方校验的现有 Cookie
  static Future<Map<String, dynamic>> refreshCookie({
    String did = '',
    String ltp0 = '',
    String cookie = '',
  }) async {
    // 步骤 1：若未显式提供 did，尝试从 Cookie 中回退提取 dy_did / acf_did
    if (did.isEmpty) {
      did = pickCookie(cookie, 'dy_did');
      if (did.isEmpty) {
        did = pickCookie(cookie, 'acf_did');
      }
    }
    setDyDid(did);

    // 步骤 2：先用官方成员接口验证现有 Cookie，已有效则直接原样保留，避免被 safeAuth 覆盖
    final currentMember = cookie.trim().isNotEmpty
        ? await fetchMemberInfo(cookie)
        : null;

    // 步骤 3：仅当现有 Cookie 无效且存在 LTP0 时，才调用 safeAuth 刷新并与原 Cookie 合并
    if (currentMember == null && ltp0.isNotEmpty) {
      final refreshed = await getNewCookies(did: did, ltp0: ltp0, cookie: cookie);
      cookie = refreshed.isNotEmpty ? mergeCookies(cookie, refreshed) : '';
    }

    return <String, dynamic>{
      'cookie': cookie,
      'dy_did': did,
      'LTP0': ltp0,
    };
  }

  /// 通过 passport safeAuth 接口使用 LTP0 换取新的会话 Cookie
  static Future<String> getNewCookies({
    String did = '',
    String ltp0 = '',
    String cookie = '',
  }) async {
    // 构造 safeAuth 所需的毫秒时间戳参数
    final t = DateTime.now().millisecondsSinceEpoch.toString();
    final query = <String, dynamic>{
      'client_id': '1',
      't': t,
      '_': t,
      'callback': 'axiosJsonpCallback',
    };

    // 仅在 did 非空时附带 dy_did，避免拼出空的 dy_did= 字段
    final authCookie = did.isNotEmpty ? 'dy_did=$did; LTP0=$ltp0' : 'LTP0=$ltp0';

    try {
      final resp = await HttpClient.instance.getResponse(
        _apiDouyuPassport,
        queryParameters: query,
        header: requestHeader(cookie: authCookie),
      );

      final refreshed = (resp.headers['set-cookie'] ?? const <String>[])
          .map((raw) => raw.split(';').first.trim())
          .where((s) => s.contains('='))
          .join('; ');

      // 再次通过官方成员接口校验刷新后的 Cookie 是否有效
      final isInvalid = await _validateCookie(refreshed);
      return isInvalid ? '' : refreshed;
    } catch (e, s) {
      CoreLog.e('Douyu refresh cookie error: ${e.toString()}', s);
      return '';
    }
  }

  /// 校验 Cookie 是否失效（无效/过期返回 true，有效返回 false）
  static Future<bool> _validateCookie(String cookie) async {
    final member = await fetchMemberInfo(cookie);
    return member == null;
  }

  static bool _encKeyCheck() {
    return (_encKey["expire_at"] ?? 0) > (DateTime.now().millisecondsSinceEpoch ~/ 1000);
  }

  static Future<void> _encKeyUpdate({String cookie = ''}) async {
    if (_encKeyCheck()) {
      return;
    }
    try {
      var res = await HttpClient.instance.getJson(
        _apiDouyuEnc,
        queryParameters: {
          "did": _did,
        },
        header: requestHeader(cookie: cookie),
      );
      res['data']?["expire_at"] = DateTime.now().millisecondsSinceEpoch ~/ 1000 + _encCacheTTL;
      _encKey = res['data'];
    } catch (e, s) {
      CoreLog.e('Douyu encKey update: ${e.toString()}', s);
    }
  }

  // 用于流/登录/弹幕，暂时只需要流获取
  static Future<String> sign(String rid, {int rate = -1, String cdn = "hw-h5", String cookie = ''}) async {
    var ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await _encKeyUpdate(cookie: cookie);
    String randStr = _encKey["rand_str"] ?? "";
    int encTime = _encKey["enc_time"] ?? 1;
    String salt = (_encKey['is_special'] ?? 0) == 1 ? "" : "$rid$ts";
    String key = _encKey['key'];

    String secret = randStr;
    // 其实只有一次
    for (var i = 0; i < encTime; i++) {
      secret = md5.convert(utf8.encode("$secret$key")).toString();
    }
    String auth = md5.convert(utf8.encode("$secret$key$salt")).toString();
    var postData = Uri(
      queryParameters: {
        'enc_data': _encKey['enc_data'],
        'tt': '$ts',
        'did': _did,
        'auth': auth,
        'cdn': cdn,
        'ver': 'Douyu_new',
        'rate': '$rate',
        'hevc': '1',
        'fa': '0',
        'ive': '0',
      },
    ).query;
    return postData;
  }

  // todo: 获取real_rid 暂未发现 fake_id

  // 从set-cookie中获取字段
  static String pickSetCookie(List<String> raw, String name) {
    for (final e in raw) {
      final c = Cookie.fromSetCookieValue(e);
      if (c.name == name) {
        return c.value;
      }
    }
    return '';
  }

  // 从cookie 中获取字段
  static String pickCookie(String? cookie, String name) {
    if (cookie == null || cookie.isEmpty) return '';

    for (final part in cookie.split(';')) {
      final p = part.trim();
      if (p.isEmpty) continue;
      final i = p.indexOf('=');
      if (i <= 0) continue;
      if (p.substring(0, i).trim() == name) {
        return p.substring(i + 1).trim();
      }
    }
    return '';
  }

  //生成指定长度的16进制随机字符串
  static String generateRandomString(int length) {
    var random = Random.secure();
    var values = List<int>.generate(length, (i) => random.nextInt(16));
    StringBuffer stringBuffer = StringBuffer();
    for (var item in values) {
      stringBuffer.write(item.toRadixString(16));
    }
    return stringBuffer.toString();
  }
}
