// 抖音直播弹幕发送器（F2 a_bogus 签名 + msToken 引导 + 服务端时钟校准 + /webcast/room/chat/ 发送与回执解析）
// 协议参考来源：GPL-3.0 同源开源项目 Fy1ng/Fy1Sync（server/douyin/httpSigner.ts、httpToken.ts、signingResources.ts、messageSender.ts）

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/platforms/douyin/douyin_request_params.dart';
import 'package:simple_live_core/src/platforms/douyin/douyin_ticket_signer.dart';

/// 抖音直播弹幕发送器
class DouyinMessageSender {
  DouyinMessageSender._();

  static const String _origin = 'https://live.douyin.com';
  static const String _chatPath = '/webcast/room/chat/';
  static const String _chatUrl = '$_origin$_chatPath';
  static const String _tokenBootstrapUrl =
      'https://mssdk.bytedance.com/web/r/token?ms_appid=6383';
  static const String _serverTimeUrl =
      'https://live.douyin.com/passport/user_info/get_sec_ts/?aid=6383&is_from_ttaccountsdk=1';

  // F2 a_bogus 签名常量表（精确对拍 httpSigner.ts）
  static const String _standardBase64 =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  static const String _alphabet =
      'Dkdpgh2ZmsQB80/MfvV36XI1R45-WUAlEixNLwoqYTOPuzKFjJnry79HbGcaStCe';
  static const String _uaAlphabet =
      'ckdp1h4ZKsUB80/Mfvw36XIgR25+WQAlEi7NLboqYTOPuzmFjJnryx9HVGDaStCe';
  static const String _fingerprint =
      '1920|1080|1920|1080|0|0|0|0|1920|1080|1920|1080|1920|1080|24|24|Win32';

  static const List<int> _state = <int>[
    121, 243, 55, 234, 103, 36, 47, 228, 30, 231, 106, 6, 115, 95, 78, 101,
    250, 207, 198, 50, 139, 227, 220, 105, 97, 143, 34, 28, 194, 215, 18, 100,
    159, 160, 43, 8, 169, 217, 180, 120, 247, 45, 90, 11, 27, 197, 46, 3,
    84, 72, 5, 68, 62, 56, 221, 75, 144, 79, 73, 161, 178, 81, 64, 187,
    134, 117, 186, 118, 16, 241, 130, 71, 89, 147, 122, 129, 65, 40, 88, 150,
    110, 219, 199, 255, 181, 254, 48, 4, 195, 248, 208, 32, 116, 167, 69, 201,
    17, 124, 125, 104, 96, 83, 80, 127, 236, 108, 154, 126, 204, 15, 20, 135,
    112, 158, 13, 1, 188, 164, 210, 237, 222, 98, 212, 77, 253, 42, 170, 202,
    26, 22, 29, 182, 251, 10, 173, 152, 58, 138, 54, 141, 185, 33, 157, 31,
    252, 132, 233, 235, 102, 196, 191, 223, 240, 148, 39, 123, 92, 82, 128, 109,
    57, 24, 38, 113, 209, 245, 2, 119, 153, 229, 189, 214, 230, 174, 232, 63,
    52, 205, 86, 140, 66, 175, 111, 171, 246, 133, 238, 193, 99, 60, 74, 91,
    225, 51, 76, 37, 145, 211, 166, 151, 213, 206, 0, 200, 244, 176, 218, 44,
    184, 172, 49, 216, 93, 168, 53, 21, 183, 41, 67, 85, 224, 155, 226, 242,
    87, 177, 146, 70, 190, 12, 162, 19, 137, 114, 25, 165, 163, 192, 23, 59,
    9, 94, 179, 107, 35, 7, 142, 131, 239, 203, 149, 136, 61, 249, 14, 156,
  ];

  static const List<int> _order = <int>[
    18, 20, 52, 26, 30, 34, 58, 38, 40, 53, 42, 21, 27, 54, 55, 31,
    35, 57, 39, 41, 43, 22, 28, 32, 60, 36, 23, 29, 33, 37, 44, 45,
    59, 46, 47, 48, 49, 50, 24, 25, 65, 66, 70, 71,
  ];

  // 匿名 msToken 引导静态载荷（来源于 tokenBootstrap.json）
  static const Map<String, dynamic> _tokenBootstrapPayload = <String, dynamic>{
    'magic': 538969122,
    'version': 1,
    'dataType': 8,
    'strData':
        r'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',
    'ulr': 0,
  };

  static const int _clockTtlMs = 5 * 60 * 1000;
  static const int _minTimestampSec = 1577836800;
  static const int _maxTimestampSec = 4102444800;
  static final BigInt _maxUint64 = BigInt.parse('ffffffffffffffff', radix: 16);

  static final RegExp _controlChars = RegExp(r'[\x00-\x1f\x7f]');
  static final RegExp _positiveIntPattern = RegExp(r'^[1-9]\d{0,19}$');
  static final RegExp _msTokenPattern = RegExp(r'^[A-Za-z0-9_+/=-]+$');

  // 服务端时间戳缓存与本地单调时钟增量
  static int? _cachedServerTsSec;
  static Stopwatch? _clockWatch;

  /// 清空服务端时钟缓存（用于退出登录或测试重置）
  static void resetClockCache() {
    _cachedServerTsSec = null;
    _clockWatch = null;
  }

  /// 规范化浏览器 User-Agent（剔除 Electron / Headless 标识）
  static String normalizeUserAgent(String? raw) {
    if (raw == null ||
        raw.isEmpty ||
        raw.length > 512 ||
        _controlChars.hasMatch(raw)) {
      return DouyinRequestParams.kDefaultUserAgent;
    }
    final cleaned = raw
        .replaceAll(RegExp(r'\b(?:Electron|Fy1Sync|stream-syncer)/[^\s]+\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\bHeadlessChrome/'), 'Chrome/')
        .trim();
    if (RegExp(r'\bChrome/\d+\.\d+\.\d+\.\d+\b').hasMatch(cleaned)) {
      return cleaned;
    }
    return DouyinRequestParams.kDefaultUserAgent;
  }

  /// 从 User-Agent 提取 Chrome 版本号
  static String extractBrowserVersion(String userAgent) {
    final match = RegExp(r'\bChrome/(\d+\.\d+\.\d+\.\d+)\b').firstMatch(userAgent);
    if (match != null) {
      return match.group(1)!;
    }
    final fallback = RegExp(r'\bChrome/([^\s]+)').firstMatch(DouyinRequestParams.kDefaultUserAgent);
    return fallback?.group(1) ?? '125.0.0.0';
  }

  /// 解析 Cookie 字符串为键值对映射
  static Map<String, String> parseCookieHeader(String cookie) {
    final result = <String, String>{};
    for (final segment in cookie.split(';')) {
      final trimmed = segment.trim();
      if (trimmed.isEmpty) continue;
      final eqIndex = trimmed.indexOf('=');
      if (eqIndex <= 0) continue;
      final key = trimmed.substring(0, eqIndex).trim();
      final value = trimmed.substring(eqIndex + 1).trim();
      if (key.isNotEmpty) {
        result[key] = value;
      }
    }
    return result;
  }

  // ==================== 纯 Dart SM3 与 F2 a_bogus 签名 ====================

  static int _rotl32(int value, int shift) {
    final v = value & 0xffffffff;
    final s = shift & 31;
    if (s == 0) return v;
    return ((v << s) | (v >> (32 - s))) & 0xffffffff;
  }

  /// 纯 Dart GB/T 32905-2016 SM3 哈希实现（输出 32 字节摘要）
  static Uint8List douyinSm3(Uint8List input) {
    final paddedLen = ((input.length + 9 + 63) ~/ 64) * 64;
    final padded = Uint8List(paddedLen);
    padded.setAll(0, input);
    padded[input.length] = 0x80;

    final view = ByteData.sublistView(padded);
    final bitLen = input.length * 8;
    view.setUint32(paddedLen - 8, (bitLen ~/ 0x100000000) & 0xffffffff, Endian.big);
    view.setUint32(paddedLen - 4, bitLen & 0xffffffff, Endian.big);

    final hash = <int>[
      0x7380166f, 0x4914b2b9, 0x172442d7, 0xda8a0600,
      0xa96f30bc, 0x163138aa, 0xe38dee4d, 0xb0fb0e4e,
    ];

    for (var offset = 0; offset < paddedLen; offset += 64) {
      final words = Uint32List(68);
      for (var i = 0; i < 16; i++) {
        words[i] = view.getUint32(offset + i * 4, Endian.big);
      }
      for (var i = 16; i < 68; i++) {
        final x = words[i - 16] ^ words[i - 9] ^ _rotl32(words[i - 3], 15);
        words[i] = (x ^
                _rotl32(x, 15) ^
                _rotl32(x, 23) ^
                _rotl32(words[i - 13], 7) ^
                words[i - 6]) &
            0xffffffff;
      }

      var a = hash[0];
      var b = hash[1];
      var c = hash[2];
      var d = hash[3];
      var e = hash[4];
      var f = hash[5];
      var g = hash[6];
      var h = hash[7];

      for (var i = 0; i < 64; i++) {
        final tj = i < 16 ? 0x79cc4519 : 0x7a879d8a;
        final ss1 = _rotl32((_rotl32(a, 12) + e + _rotl32(tj, i)) & 0xffffffff, 7);
        final ss2 = (ss1 ^ _rotl32(a, 12)) & 0xffffffff;
        final ff = i < 16 ? (a ^ b ^ c) : ((a & b) | (a & c) | (b & c));
        final gg = i < 16 ? (e ^ f ^ g) : ((e & f) | ((~e & 0xffffffff) & g));
        final tt1 = (ff + d + ss2 + (words[i] ^ words[i + 4])) & 0xffffffff;
        final tt2 = (gg + h + ss1 + words[i]) & 0xffffffff;

        d = c;
        c = _rotl32(b, 9);
        b = a;
        a = tt1;
        h = g;
        g = _rotl32(f, 19);
        f = e;
        e = (tt2 ^ _rotl32(tt2, 9) ^ _rotl32(tt2, 17)) & 0xffffffff;
      }

      hash[0] = (hash[0] ^ a) & 0xffffffff;
      hash[1] = (hash[1] ^ b) & 0xffffffff;
      hash[2] = (hash[2] ^ c) & 0xffffffff;
      hash[3] = (hash[3] ^ d) & 0xffffffff;
      hash[4] = (hash[4] ^ e) & 0xffffffff;
      hash[5] = (hash[5] ^ f) & 0xffffffff;
      hash[6] = (hash[6] ^ g) & 0xffffffff;
      hash[7] = (hash[7] ^ h) & 0xffffffff;
    }

    final result = Uint8List(32);
    final outView = ByteData.sublistView(result);
    for (var i = 0; i < 8; i++) {
      outView.setUint32(i * 4, hash[i], Endian.big);
    }
    return result;
  }

  /// 使用自定义字符表做 Base64 字符替换
  static String _encodeCustomBase64(Uint8List bytes, String alphabet) {
    final encoded = base64Encode(bytes);
    final buffer = StringBuffer();
    for (var i = 0; i < encoded.length; i++) {
      final ch = encoded[i];
      final idx = _standardBase64.indexOf(ch);
      buffer.write(idx >= 0 ? alphabet[idx] : ch);
    }
    return buffer.toString();
  }

  /// 对 User-Agent 做 RC4 混淆（固定密钥 [0, 1, 14]）
  static Uint8List _uaBytes(String value) {
    final state = List<int>.generate(256, (i) => i);
    const key = <int>[0, 1, 14];
    var j = 0;
    for (var i = 0; i < 256; i++) {
      j = (j + state[i] + key[i % 3]) & 255;
      final tmp = state[i];
      state[i] = state[j];
      state[j] = tmp;
    }

    final input = utf8.encode(value);
    final out = Uint8List(input.length);
    var i = 0;
    j = 0;
    for (var k = 0; k < input.length; k++) {
      i = (i + 1) & 255;
      j = (j + state[i]) & 255;
      final tmp = state[i];
      state[i] = state[j];
      state[j] = tmp;
      out[k] = input[k] ^ state[(state[i] + state[j]) & 255];
    }
    return out;
  }

  /// 计算 F2 a_bogus 签名（对已编码 query 字符串签名，不含 a_bogus 参数本身）
  static String signHttpQuery(
    String query,
    String userAgent, {
    int? startMs,
    int? endMs,
    List<int>? randomSeeds,
  }) {
    if (query.isEmpty ||
        query.length > 16384 ||
        RegExp(r'[^\x21-\x7e]').hasMatch(query) ||
        RegExp(r'(?:^|&)a_bogus=').hasMatch(query)) {
      throw ArgumentError('无效的待签 query 字符串');
    }
    if (userAgent.isEmpty ||
        userAgent.length > 512 ||
        RegExp(r'[^\x20-\x7e]').hasMatch(userAgent)) {
      throw ArgumentError('无效的 User-Agent 字符串');
    }

    // 步骤 1：计算 query、空 body 与混淆 UA 的 SM3 摘要
    final start = startMs ?? DateTime.now().millisecondsSinceEpoch;
    Uint8List doubleSm3(String value) =>
        douyinSm3(douyinSm3(Uint8List.fromList(utf8.encode('${value}cus'))));

    final params = doubleSm3(query);
    final body = doubleSm3('');
    final ua = douyinSm3(
      Uint8List.fromList(
        utf8.encode(_encodeCustomBase64(_uaBytes(userAgent), _uaAlphabet)),
      ),
    );
    final end = endMs ?? DateTime.now().millisecondsSinceEpoch;

    final List<int> random;
    if (randomSeeds != null) {
      if (randomSeeds.length != 3 ||
          randomSeeds.any((v) => v < 0 || v >= 10000)) {
        throw ArgumentError('randomSeeds 必须包含 3 个 [0, 9999] 整数');
      }
      random = randomSeeds;
    } else {
      final rng = Random.secure();
      random = <int>[rng.nextInt(10000), rng.nextInt(10000), rng.nextInt(10000)];
    }

    const maxTs = 1 << 48;
    if (start < 0 || start >= maxTs || end < start || end >= maxTs) {
      throw ArgumentError('签名时间戳超出合法范围');
    }

    // 步骤 2：按字段顺序拼装 44 字节头 + 浏览器指纹 + XOR 校验字节
    final fields = <int, int>{
      18: 44,
      31: 1,
      37: 14,
      38: params[21],
      39: params[22],
      40: body[21],
      41: body[22],
      42: ua[23],
      43: ua[24],
      48: 3,
      57: 6383 & 255,
      58: 6383 >> 8,
      65: _fingerprint.length,
    };
    for (var i = 0; i < 4; i++) {
      final shift = (3 - i) * 8;
      fields[20 + i] = (start >> shift) & 255;
      fields[44 + i] = (end >> shift) & 255;
    }
    fields[24] = (start >> 32) & 255;
    fields[25] = (start >> 40) & 255;
    fields[49] = (end >> 32) & 255;
    fields[50] = (end >> 40) & 255;

    final bytes = <int>[for (final id in _order) fields[id] ?? 0];
    var checksum = 0;
    for (final b in bytes) {
      checksum ^= b;
    }
    bytes
      ..addAll(utf8.encode(_fingerprint))
      ..add(checksum & 255);

    // 步骤 3：使用固定置换表进行流式异或加密
    final state = List<int>.from(_state);
    final encrypted = Uint8List(bytes.length);
    var index = state[1];
    var initial = 0;
    var next = 0;
    for (var offset = 0; offset < bytes.length; offset++) {
      final int sum;
      if (offset == 0) {
        initial = state[index];
        sum = index + initial;
        state[1] = initial;
        state[index] = index;
      } else {
        sum = initial + next;
      }
      encrypted[offset] = (bytes[offset] ^ state[sum & 255]) & 255;
      next = state[(offset + 2) & 255];
      final swapped = (index + next) & 255;
      initial = state[swapped];
      state[swapped] = state[(offset + 2) & 255];
      state[(offset + 2) & 255] = initial;
      index = swapped;
    }

    // 步骤 4：生成 12 字节随机熵前缀并做自定义 Base64 编码
    final combined = Uint8List(12 + encrypted.length);
    var pos = 0;
    for (final n in random) {
      combined[pos++] = (n & 255 & 170) | 1;
      combined[pos++] = (n & 255 & 85) | 2;
      combined[pos++] = ((n >> 8) & 170) | 5;
      combined[pos++] = ((n >> 8) & 85) | 40;
    }
    combined.setAll(12, encrypted);
    return _encodeCustomBase64(combined, _alphabet);
  }

  // ==================== 匿名 msToken 引导与服务端时钟校准 ====================

  /// 向 mssdk 匿名引导获取 164/184 长度的合法 msToken
  static Future<String?> acquireMsToken(String userAgent) async {
    final effectiveUa = normalizeUserAgent(userAgent);
    final payload = <String, dynamic>{
      ..._tokenBootstrapPayload,
      'tspFromClient': DateTime.now().millisecondsSinceEpoch,
    };

    try {
      final response = await HttpClient.instance.dio.post<dynamic>(
        _tokenBootstrapUrl,
        data: jsonEncode(payload),
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 500,
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
          headers: <String, dynamic>{
            'User-Agent': effectiveUa,
            'Content-Type': 'application/json; charset=utf-8',
            'Origin': _origin,
            'Referer': '$_origin/',
          },
        ),
      );

      if ((response.statusCode ?? 0) < 200 || (response.statusCode ?? 0) >= 300) {
        return null;
      }

      // 优先合并 x-ms-token 响应头与 Set-Cookie 中的 msToken
      final candidates = <String>{};
      final headerToken = response.headers.value('x-ms-token')?.trim();
      if (headerToken != null && headerToken.isNotEmpty) {
        candidates.add(headerToken);
      }
      for (final rawCookie in response.headers['set-cookie'] ?? const <String>[]) {
        final match = RegExp(r'^msToken=([^;]+)(?:;|$)').firstMatch(rawCookie.trim());
        if (match != null && match.group(1) != null) {
          candidates.add(match.group(1)!.trim());
        }
      }

      for (final token in candidates) {
        if (_msTokenPattern.hasMatch(token) &&
            (token.length == 164 || token.length == 184)) {
          return token;
        }
      }
    } catch (e) {
      CoreLog.error(e);
    }
    return null;
  }

  /// 获取抖音服务端校准秒级时间戳（内存缓存 5 分钟 + 本地单调增量，失败时回退本地时钟）
  static Future<int> fetchServerTimestampSec(String userAgent) async {
    final cachedTs = _cachedServerTsSec;
    final watch = _clockWatch;
    if (cachedTs != null &&
        watch != null &&
        watch.elapsedMilliseconds < _clockTtlMs) {
      return cachedTs + (watch.elapsedMilliseconds ~/ 1000);
    }

    final effectiveUa = normalizeUserAgent(userAgent);
    try {
      final response = await HttpClient.instance.dio.post<dynamic>(
        _serverTimeUrl,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 500,
          receiveTimeout: const Duration(seconds: 3),
          sendTimeout: const Duration(seconds: 3),
          headers: <String, dynamic>{
            'User-Agent': effectiveUa,
            'Accept': 'application/json',
            'Origin': _origin,
            'Referer': '$_origin/',
          },
        ),
      );

      final rawTs = response.headers.value('bd-ticket-guard-ts')?.trim();
      final age = response.headers.value('age')?.trim();
      final ts = rawTs == null ? null : int.tryParse(rawTs);
      if ((response.statusCode ?? 0) >= 200 &&
          (response.statusCode ?? 0) < 300 &&
          ts != null &&
          ts >= _minTimestampSec &&
          ts < _maxTimestampSec &&
          (age == null || age == '0')) {
        _cachedServerTsSec = ts;
        _clockWatch = Stopwatch()..start();
        return ts;
      }
    } catch (e) {
      CoreLog.error(e);
    }

    return DateTime.now().millisecondsSinceEpoch ~/ 1000;
  }

  // ==================== 弹幕发送与回执解析 ====================

  /// 发送抖音直播间文字弹幕
  static Future<LiveSendDanmakuResult> send({
    required String roomId,
    required String webRid,
    required String message,
    required String cookie,
    required DouyinSigningMaterial? signingMaterial,
    String? userAgent,
  }) async {
    // 步骤 1：校验弹幕正文（拒控制字符，trim 后 1..50 字）与 19 位 roomId
    if (_controlChars.hasMatch(message)) {
      return LiveSendDanmakuResult.rejected(message: '弹幕内容包含不支持的控制字符');
    }
    final text = message.trim();
    if (text.isEmpty) {
      return LiveSendDanmakuResult.rejected(message: '弹幕内容不能为空');
    }
    if (text.length > 50) {
      return LiveSendDanmakuResult.rejected(message: '弹幕内容不能超过 50 个字符');
    }

    final trimmedRoomId = roomId.trim();
    if (!_isValidPositiveUint64(trimmedRoomId)) {
      return LiveSendDanmakuResult.rejected(message: '无法获取有效的抖音直播间 ID');
    }

    // 步骤 2：校验登录态 Cookie（必须包含 sessionid 或 sessionid_ss）
    final cookieMap = parseCookieHeader(cookie);
    final hasSession = (cookieMap['sessionid']?.isNotEmpty ?? false) ||
        (cookieMap['sessionid_ss']?.isNotEmpty ?? false);
    if (!hasSession) {
      return LiveSendDanmakuResult.needLogin(message: '请先登录抖音账号');
    }

    // 步骤 3：校验发送签名凭证
    if (signingMaterial == null) {
      return LiveSendDanmakuResult.needLogin(
        message: '请通过「Web登录」重新登录抖音以获取发送签名凭证',
      );
    }

    final effectiveUa = normalizeUserAgent(userAgent ?? signingMaterial.userAgent);

    // 步骤 4：读取或匿名引导获取合法 msToken
    var msToken = cookieMap['msToken'] ?? '';
    final isCookieTokenValid = msToken.isNotEmpty &&
        msToken.length <= 4096 &&
        _msTokenPattern.hasMatch(msToken);
    if (!isCookieTokenValid) {
      msToken = await acquireMsToken(effectiveUa) ?? '';
      if (msToken.isEmpty) {
        return LiveSendDanmakuResult.failed(message: '获取抖音安全令牌失败，请检查网络后重试');
      }
    }

    // 步骤 5：按序组装查询参数并计算 F2 a_bogus 签名
    final queryParams = <String, String>{
      'aid': '6383',
      'app_name': 'douyin_web',
      'live_id': '1',
      'device_platform': 'web',
      'language': 'zh-CN',
      'enter_from': 'web_live',
      'cookie_enabled': 'true',
      'screen_width': '1920',
      'screen_height': '1080',
      'browser_language': 'zh-CN',
      'browser_platform': 'Win32',
      'browser_name': 'Chrome',
      'browser_version': extractBrowserVersion(effectiveUa),
      'os_name': 'Windows',
      'os_version': '10',
      'room_id': trimmedRoomId,
      'content': text,
      'type': '0',
      'rtf_content': '',
      'paste_edit_method': 'non_paste',
      'msToken': msToken,
    };
    final query = queryParams.entries
        .map((e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final abogus = signHttpQuery(query, effectiveUa);
    final url = '$_chatUrl?$query&a_bogus=${Uri.encodeQueryComponent(abogus)}';

    // 步骤 6：校准服务端时间并附加 PageGuard Cookie 与 bd-ticket-guard 请求头
    final tsSec = await fetchServerTimestampSec(effectiveUa);
    final pageGuardCookie = DouyinTicketSigner.signPageGuardCookie(
      material: signingMaterial,
      timestampSec: tsSec,
    );
    final filteredCookie = cookie
        .split(';')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.startsWith('bd-web-sign-page-guard='))
        .join('; ');
    final signedCookie = filteredCookie.isNotEmpty
        ? '$filteredCookie; $pageGuardCookie'
        : pageGuardCookie;

    final ticketHeaders = DouyinTicketSigner.signTicketHeaders(
      material: signingMaterial,
      urlPath: _chatPath,
      timestampSec: tsSec,
    );

    final trimmedWebRid = webRid.trim();
    final referer =
        trimmedWebRid.isNotEmpty ? '$_origin/$trimmedWebRid' : '$_origin/';
    final reqHeaders = <String, dynamic>{
      'User-Agent': effectiveUa,
      'Origin': _origin,
      'Referer': referer,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'x-tt-argus': '1',
      'Cookie': signedCookie,
      ...ticketHeaders,
    };
    final uifid = cookieMap['UIFID'] ?? cookieMap['UIFID_TEMP'] ?? '';
    if (uifid.isNotEmpty) {
      reqHeaders['uifid'] = uifid;
    }

    // 步骤 7：发送 GET 请求并严格解析抖音回执
    try {
      final response = await HttpClient.instance.dio.get<dynamic>(
        url,
        options: Options(
          headers: reqHeaders,
          followRedirects: false,
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          receiveTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 15),
        ),
      );
      return parseSendResponse(
        statusCode: response.statusCode ?? 0,
        headers: response.headers.map,
        body: response.data,
        expectedText: text,
        expectedRoomId: trimmedRoomId,
      );
    } catch (e) {
      CoreLog.error(e);
      return LiveSendDanmakuResult.failed(message: '抖音弹幕发送请求失败，请检查网络后重试');
    }
  }

  /// 解析抖音 `/webcast/room/chat/` 响应头与回执体（纯函数，便于单测）
  static LiveSendDanmakuResult parseSendResponse({
    required int statusCode,
    required Map<String, List<String>> headers,
    required dynamic body,
    required String expectedText,
    required String expectedRoomId,
  }) {
    // 1. 响应头风控验证挑战拦截
    if (_hasNonEmptyHeader(headers, 'bdturing-verify') ||
        _hasNonEmptyHeader(headers, 'x-tt-verify-passport-decision')) {
      return LiveSendDanmakuResult.rejected(
        message: '抖音触发安全验证，请到官方直播间完成验证后再试',
      );
    }

    // 2. HTTP 429 频率限制
    if (statusCode == 429) {
      return LiveSendDanmakuResult.rateLimited(
        message: '发送过于频繁，请稍后再试',
        cooldownMs: 10000,
      );
    }

    // 3. 解析 JSON 响应体
    Map<String, dynamic>? root;
    if (body is Map) {
      root = Map<String, dynamic>.from(body);
    } else if (body is String && body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          root = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        root = null;
      }
    }

    final rawData = root?['data'];
    final data = rawData is Map ? Map<String, dynamic>.from(rawData) : null;

    // 4. 业务体中的风控决策配置
    final sharkConf = data?['shark_decision_conf'];
    if (sharkConf != null && sharkConf != '' && sharkConf != false) {
      return LiveSendDanmakuResult.rejected(
        message: '抖音触发安全验证，请到官方直播间完成验证后再试',
      );
    }

    // 5. 平台业务错误码映射
    final rawCode = root?['status_code'];
    final int? platformCode =
        rawCode is int ? rawCode : (rawCode is num && rawCode == rawCode.toInt() ? rawCode.toInt() : null);

    if (platformCode != null && platformCode != 0) {
      switch (platformCode) {
        case 20003:
          return LiveSendDanmakuResult.needLogin(
            message: '抖音登录已失效，请重新登录',
            errorCode: 20003,
          );
        case 50001:
          return LiveSendDanmakuResult.rejected(
            message: '当前抖音账号已被禁言',
            errorCode: 50001,
          );
        case 50004:
          return LiveSendDanmakuResult.rejected(
            message: '抖音拒绝了本次弹幕内容',
            errorCode: 50004,
          );
        case 50008:
          return LiveSendDanmakuResult.rejected(
            message: '弹幕超过抖音当前长度限制',
            errorCode: 50008,
          );
        case 40001:
          return LiveSendDanmakuResult.rejected(
            message: '抖音拒绝了本次发言权限',
            errorCode: 40001,
          );
        default:
          final statusMsg =
              (root?['status_msg']?.toString() ?? root?['message']?.toString() ?? '').trim();
          return LiveSendDanmakuResult.rejected(
            message: statusMsg.isNotEmpty
                ? statusMsg
                : '抖音未受理本次弹幕（错误码 $platformCode）',
            errorCode: platformCode,
          );
      }
    }

    // 6. HTTP 403 拒绝
    if (statusCode == 403) {
      return LiveSendDanmakuResult.rejected(
        message: '抖音拒绝了本次发送，请尝试重新 Web 登录',
      );
    }

    // 7. 严格校验成功回执（status_code == 0 + 有效 msg_id + 回显文本与房间匹配）
    if (statusCode >= 200 &&
        statusCode < 300 &&
        platformCode == 0 &&
        data != null) {
      final hasValidMsgId = _extractValidMsgId(data) != null;
      final contentMatched = data['content']?.toString() == expectedText;
      final respRoomId = data['room_id_str']?.toString().trim();
      final roomMatched = respRoomId == null ||
          respRoomId.isEmpty ||
          respRoomId == expectedRoomId;

      if (hasValidMsgId && contentMatched && roomMatched) {
        return LiveSendDanmakuResult.success(cooldownMs: 5000);
      }
    }

    return LiveSendDanmakuResult.failed(
      message: '未能确认抖音发送结果，请到官方直播间核对',
    );
  }

  static bool _hasNonEmptyHeader(
    Map<String, List<String>> headers,
    String targetName,
  ) {
    final lowerTarget = targetName.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lowerTarget) {
        if (entry.value.any((v) => v.trim().isNotEmpty)) {
          return true;
        }
      }
    }
    return false;
  }

  static String? _extractValidMsgId(Map<String, dynamic> data) {
    final msgIdStr = data['msg_id_str']?.toString().trim();
    if (msgIdStr != null && _isValidPositiveUint64(msgIdStr)) {
      return msgIdStr;
    }
    final msgId = data['msg_id'];
    if (msgId is int && msgId > 0) {
      return msgId.toString();
    }
    if (msgId is String && _isValidPositiveUint64(msgId.trim())) {
      return msgId.trim();
    }
    return null;
  }

  static bool _isValidPositiveUint64(String value) {
    if (!_positiveIntPattern.hasMatch(value)) {
      return false;
    }
    final parsed = BigInt.tryParse(value);
    return parsed != null && parsed > BigInt.zero && parsed <= _maxUint64;
  }
}
