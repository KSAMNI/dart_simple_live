// 斗鱼直播弹幕网关发送实现
// 协议流程参考来源：Fy1ng/Fy1Sync（GPL-3.0 同源协议）

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/core_log.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/model/live_send_danmaku_result.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_danmaku.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_utils.dart';

/// 斗鱼发弹幕所需的账号凭证
class DouyuMessageCredentials {
  final String uid;
  final String did;
  final String username;
  final String password;
  final String ltkid;
  final String biz;
  final String stk;
  final String jwt;

  const DouyuMessageCredentials({
    required this.uid,
    required this.did,
    required this.username,
    this.password = '',
    this.ltkid = '',
    this.biz = '',
    this.stk = '',
    this.jwt = '',
  });

  static final RegExp _positiveIntRegExp = RegExp(r'^[1-9]\d*$');
  static final RegExp _didHexRegExp = RegExp(r'^[0-9a-fA-F]{32}$');

  /// 从 Cookie 字符串解析斗鱼弹幕登录凭证，缺失关键字段时返回 null
  static DouyuMessageCredentials? parse(
    String cookie, {
    String fallbackDid = '',
  }) {
    if (cookie.trim().isEmpty) {
      return null;
    }

    // 1. 拆分分号分隔的 Cookie 键值对
    final cookies = <String, String>{};
    for (final rawPair in cookie.split(';')) {
      final pair = rawPair.trim();
      if (pair.isEmpty) {
        continue;
      }
      final eqIndex = pair.indexOf('=');
      if (eqIndex <= 0) {
        continue;
      }
      final key = pair.substring(0, eqIndex).trim();
      final value = pair.substring(eqIndex + 1).trim();
      if (key.isNotEmpty) {
        cookies[key] = value;
      }
    }

    // 2. 校验 uid（正整数）、did（32 位十六进制）与 username
    final uid = cookies['acf_uid'] ?? '';
    if (!_positiveIntRegExp.hasMatch(uid)) {
      return null;
    }

    final did = _pickValidDid([
      cookies['acf_did'],
      cookies['dy_did'],
      cookies['did'],
      fallbackDid.trim(),
    ]);
    if (did == null) {
      return null;
    }

    final rawUsername = cookies['acf_username'] ?? '';
    final username = _safeDecodeComponent(rawUsername).trim();
    if (username.isEmpty) {
      return null;
    }

    // 3. 提取鉴权票据，至少满足 password / jwt / (ltkid + biz + stk) 之一
    final password = cookies['acf_auth_wl'] ?? '';
    final jwt = cookies['acf_dmjwt_token'] ?? '';
    final ltkid = cookies['acf_ltkid'] ?? '';
    final biz = cookies['acf_biz'] ?? '';
    final stk = cookies['acf_stk'] ?? '';

    final hasAuth = password.isNotEmpty ||
        jwt.isNotEmpty ||
        (ltkid.isNotEmpty && biz.isNotEmpty && stk.isNotEmpty);
    if (!hasAuth) {
      return null;
    }

    return DouyuMessageCredentials(
      uid: uid,
      did: did,
      username: username,
      password: password,
      ltkid: ltkid,
      biz: biz,
      stk: stk,
      jwt: jwt,
    );
  }

  static String? _pickValidDid(List<String?> candidates) {
    for (final item in candidates) {
      if (item != null && _didHexRegExp.hasMatch(item)) {
        return item;
      }
    }
    return null;
  }

  static String _safeDecodeComponent(String raw) {
    if (raw.isEmpty) {
      return '';
    }
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }
}

/// 斗鱼单个签名密钥分片（danmu / heartbeat）
class DouyuSigningKeyPart {
  final String key;
  final String version;

  const DouyuSigningKeyPart({
    required this.key,
    required this.version,
  });
}

/// 斗鱼网关签名密钥集合（来源于 getEncryption 接口）
class DouyuSigningKeys {
  final String nonce;
  final int iterations;
  final DouyuSigningKeyPart login;
  final DouyuSigningKeyPart heartbeat;

  const DouyuSigningKeys({
    required this.nonce,
    required this.iterations,
    required this.login,
    required this.heartbeat,
  });

  /// 解析 getEncryption 返回的 JSON 数据
  static DouyuSigningKeys? parse(dynamic payload) {
    final root = _asJsonMap(payload);
    if (root == null || root['error'] != 0) {
      return null;
    }

    final data = root['data'];
    if (data is! Map) {
      return null;
    }

    final nonce = data['rand_str']?.toString().trim() ?? '';
    final iterations = _parseInt(data['enc_time']);
    if (nonce.isEmpty ||
        iterations == null ||
        iterations < 0 ||
        iterations > 10000) {
      return null;
    }

    final cpp = data['cpp'];
    if (cpp is! Map) {
      return null;
    }

    final login = _parseKeyPart(cpp['danmu']);
    final heartbeat = _parseKeyPart(cpp['heartbeat']);
    if (login == null || heartbeat == null) {
      return null;
    }

    return DouyuSigningKeys(
      nonce: nonce,
      iterations: iterations,
      login: login,
      heartbeat: heartbeat,
    );
  }

  /// 生成网关握手（lsigreq）或心跳（keeplive）签名参数
  static Map<String, String> signGateway({
    required bool isHeartbeat,
    required DouyuSigningKeys keys,
    required String roomId,
    required String did,
    required int timestampSec,
    String? challengeNonce,
    int? challengeIterations,
  }) {
    final part = isHeartbeat ? keys.heartbeat : keys.login;
    final iterations = (challengeIterations != null && challengeIterations > 0)
        ? challengeIterations
        : keys.iterations;

    // 按指定迭代次数链式计算 MD5 哈希
    var hash = (challengeNonce != null && challengeNonce.isNotEmpty)
        ? challengeNonce
        : keys.nonce;
    for (var i = 0; i < iterations; i++) {
      hash = md5.convert(utf8.encode('$hash${part.key}')).toString();
    }

    // 拼接房间号、设备 ID 与时间戳生成最终签名
    final sig = md5
        .convert(utf8.encode('$hash${part.key}$roomId$did$timestampSec'))
        .toString();

    return <String, String>{
      'alg_ver': '1.0',
      'key_ver': part.version,
      'sig': sig,
    };
  }

  static DouyuSigningKeyPart? _parseKeyPart(dynamic raw) {
    if (raw is! Map) {
      return null;
    }
    final key = raw['key']?.toString() ?? '';
    final version = raw['key_ver']?.toString() ?? '';
    if (key.isEmpty || version.isEmpty) {
      return null;
    }
    return DouyuSigningKeyPart(key: key, version: version);
  }
}

/// 斗鱼二进制流帧解码器，支持粘包拆分与半包缓存
class DouyuFrameDecoder {
  static const int _headerSize = 12;
  static const int _serverToClientType = 690;
  static const int _maxFrameLength = 1024 * 1024;

  final List<int> _buffer = <int>[];

  /// 喂入新到达的字节分片，返回本次完整解析出的 STT 消息列表
  List<Map<String, String>> feed(List<int> chunk) {
    if (chunk.isNotEmpty) {
      _buffer.addAll(chunk);
    }

    final messages = <Map<String, String>>[];
    var offset = 0;

    while (_buffer.length - offset >= _headerSize) {
      final headerBytes = Uint8List.fromList(
        _buffer.sublist(offset, offset + _headerSize),
      );
      final header = ByteData.view(headerBytes.buffer);
      final len1 = header.getUint32(0, Endian.little);
      final len2 = header.getUint32(4, Endian.little);
      final packType = header.getUint16(8, Endian.little);

      // 两份长度不一致或长度越界时认为流已错位，丢弃当前残余缓冲
      if (len1 != len2 || len1 < 9 || len1 > _maxFrameLength) {
        _buffer.clear();
        return messages;
      }

      final totalLen = 4 + len1;
      if (_buffer.length - offset < totalLen) {
        // 半包数据尚未到齐，保留剩余字节等待下次 feed
        break;
      }

      final payloadStart = offset + _headerSize;
      var payloadEnd = offset + totalLen - 1;
      offset += totalLen;

      // 跳过非服务端下发消息帧（packType != 690）
      if (packType != _serverToClientType) {
        continue;
      }

      // 去除负载末尾可能附带的空终止字节
      while (payloadEnd > payloadStart && _buffer[payloadEnd - 1] == 0) {
        payloadEnd--;
      }

      // 对非关键帧的编码或 STT 解析异常做安全跳过，避免中断后续合法帧
      try {
        final text = utf8.decode(_buffer.sublist(payloadStart, payloadEnd));
        final parsed = DouyuMessageSender.parseSttFlat(text);
        if (parsed != null) {
          messages.add(parsed);
        }
      } catch (_) {
        continue;
      }
    }

    if (offset > 0) {
      _buffer.removeRange(0, offset);
    }
    return messages;
  }
}

/// 斗鱼 WebSocket 网关弹幕发送器（一次性连接完成握手与发送）
class DouyuMessageSender {
  static const int _clientToServerType = 689;
  static const int _maxMessageUtf8Bytes = 2000;
  static const String _loginSalt = r"r5*^5;}2#${XF[h+;'./.Q'1;,-]f'p[";
  static const String _defaultUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36';

  static final RegExp _controlCharRegExp = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u2028\u2029]',
  );

  /// 校验并规范化待发送的弹幕文本：拒绝控制字符、trim 后非空、转全角反斜杠并限制 UTF-8 字节数
  static String? normalizeMessageText(String raw) {
    if (_controlCharRegExp.hasMatch(raw)) {
      return null;
    }

    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    final normalized = trimmed.replaceAll('\\', '＼');
    if (utf8.encode(normalized).length > _maxMessageUtf8Bytes) {
      return null;
    }
    return normalized;
  }

  /// 解析 gateway/web/{room}?isH5=1 接口返回的弹幕网关 WSS 地址
  static String? parseGatewayAddress(dynamic payload) {
    final root = _asJsonMap(payload);
    if (root == null || root['error'] != 0) {
      return null;
    }

    final data = root['data'];
    if (data is! Map) {
      return null;
    }

    final wss = data['wss'];
    if (wss is List) {
      for (final item in wss) {
        final address = _parseGatewayEntry(item);
        if (address != null) {
          return address;
        }
      }
      return null;
    }
    return _parseGatewayEntry(wss);
  }

  /// 构造网关登录请求（loginreq）字段表
  static Map<String, Object> buildLoginReq({
    required String roomId,
    required DouyuMessageCredentials credentials,
    required int timestampSec,
  }) {
    final vk = md5
        .convert(utf8.encode('$timestampSec$_loginSalt${credentials.did}'))
        .toString();

    return <String, Object>{
      'type': 'loginreq',
      'roomid': roomId,
      'dfl': '',
      'username': credentials.username,
      'password': credentials.password,
      'ltkid': credentials.ltkid,
      'biz': credentials.biz,
      'stk': credentials.stk,
      'jwt': credentials.jwt,
      'devid': credentials.did,
      'ct': 0,
      'pt': 2,
      'cvr': '0',
      'tvr': '7',
      'apd': '',
      'rt': timestampSec,
      'vk': vk,
      'ver': '20220825',
      'aver': '218101901',
      'dmbt': 'chrome',
      'dmbv': '144',
    };
  }

  /// 将字段表编码为斗鱼客户端上行二进制帧（packType = 689）
  static Uint8List encodeFrame(Map<String, Object> fields) {
    final payload = DouyuDanmaku.serializeStt(fields);
    final bodyBytes = utf8.encode(payload);
    final frameLen = 4 + 4 + bodyBytes.length + 1;

    final frame = Uint8List(4 + frameLen);
    final header = ByteData.view(frame.buffer);
    header.setUint32(0, frameLen, Endian.little);
    header.setUint32(4, frameLen, Endian.little);
    header.setUint16(8, _clientToServerType, Endian.little);
    frame[10] = 0;
    frame[11] = 0;
    frame.setRange(12, 12 + bodyBytes.length, bodyBytes);
    frame[frame.length - 1] = 0;
    return frame;
  }

  /// 解析以 `/` 结尾的一级 `k@=v/` STT 文本并反转义 `@S -> /`、`@A -> @`
  static Map<String, String>? parseSttFlat(String payload) {
    if (payload.isEmpty || !payload.endsWith('/')) {
      return null;
    }

    final result = <String, String>{};
    final body = payload.substring(0, payload.length - 1);
    if (body.isEmpty) {
      return null;
    }

    for (final segment in body.split('/')) {
      if (segment.isEmpty) {
        continue;
      }
      final sep = segment.indexOf('@=');
      if (sep <= 0) {
        return null;
      }
      final key = _unescapeStt(segment.substring(0, sep));
      final value = _unescapeStt(segment.substring(sep + 2));
      result[key] = value;
    }

    return result.isEmpty ? null : result;
  }

  /// 将网关返回的 chatres 消息映射为统一的弹幕发送结果
  static LiveSendDanmakuResult mapChatRes(Map<String, String> msg) {
    final res = int.tryParse(msg['res'] ?? '');
    if (res == null) {
      return LiveSendDanmakuResult.failed(message: '斗鱼未返回有效的发送状态');
    }

    final cdSec = int.tryParse(msg['cd'] ?? '');
    final cooldownMs = (cdSec != null && cdSec > 0) ? cdSec * 1000 : null;

    switch (res) {
      case 288:
      case 356:
        return LiveSendDanmakuResult.success(cooldownMs: cooldownMs ?? 3000);
      case 2:
        return LiveSendDanmakuResult.rejected(
          message: '你在当前直播间已被禁言',
          errorCode: res,
          cooldownMs: cooldownMs,
        );
      case 5:
        return LiveSendDanmakuResult.rejected(
          message: '当前账号已被全站禁言',
          errorCode: res,
          cooldownMs: cooldownMs,
        );
      case 6:
        return LiveSendDanmakuResult.rejected(
          message: '当前直播间仅粉丝可发言',
          errorCode: res,
          cooldownMs: cooldownMs,
        );
      case 206:
        return LiveSendDanmakuResult.rejected(
          message: '当前内容或账号状态被平台拒绝发言',
          errorCode: res,
          cooldownMs: cooldownMs,
        );
      case 208:
        return LiveSendDanmakuResult.rejected(
          message: '未找到目标直播间',
          errorCode: res,
          cooldownMs: cooldownMs,
        );
      case 289:
        return LiveSendDanmakuResult.rejected(
          message: '请勿重复发送相同弹幕',
          errorCode: res,
          cooldownMs: cooldownMs,
        );
      case 290:
        return LiveSendDanmakuResult.rateLimited(
          message: '发言过于频繁，请稍后再试',
          errorCode: res,
          cooldownMs: cooldownMs ?? 3000,
        );
      case 308:
        return LiveSendDanmakuResult.rejected(
          message: '当前弹幕样式不被允许',
          errorCode: res,
          cooldownMs: cooldownMs,
        );
      case 391:
        return LiveSendDanmakuResult.rejected(
          message: '当前账号需前往斗鱼官方完成安全验证',
          errorCode: res,
          cooldownMs: cooldownMs,
        );
      default:
        return LiveSendDanmakuResult.failed(
          message: '斗鱼返回未知发送状态（错误码 $res）',
          errorCode: res,
        );
    }
  }

  /// 通过斗鱼网关建立一次性 WebSocket 连接并发送单条弹幕
  static Future<LiveSendDanmakuResult> send({
    required String roomId,
    required String message,
    required String cookie,
    String fallbackDid = '',
    Duration timeout = const Duration(seconds: 12),
  }) async {
    // 1. 校验房间号、弹幕内容与账号凭证
    final normalizedRoomId = roomId.trim();
    if (normalizedRoomId.isEmpty) {
      return LiveSendDanmakuResult.rejected(message: '直播间信息异常，无法发送弹幕');
    }

    final text = normalizeMessageText(message);
    if (text == null) {
      if (_controlCharRegExp.hasMatch(message)) {
        return LiveSendDanmakuResult.rejected(message: '弹幕内容包含非法控制字符');
      }
      if (message.trim().isEmpty) {
        return LiveSendDanmakuResult.rejected(message: '弹幕内容不能为空');
      }
      return LiveSendDanmakuResult.rejected(message: '弹幕内容超出最大长度限制');
    }

    final credentials = DouyuMessageCredentials.parse(
      cookie,
      fallbackDid: fallbackDid,
    );
    if (credentials == null) {
      return LiveSendDanmakuResult.needLogin(message: '请先登录斗鱼账号');
    }

    final stopwatch = Stopwatch()..start();
    Duration remainingTime() {
      final left = timeout - stopwatch.elapsed;
      return left > Duration.zero ? left : const Duration(milliseconds: 1);
    }

    WebSocket? ws;
    StreamSubscription<dynamic>? subscription;

    try {
      // 2. 并发获取网关签名密钥与 WebSocket 接入地址
      final headers = DouyuUtils.requestHeader(
        roomId: normalizedRoomId,
        cookie: cookie,
      );
      final httpTimeout = remainingTime();
      final responses = await Future.wait<dynamic>([
        HttpClient.instance.getJson(
          'https://www.douyu.com/wgapi/livenc/liveweb/websec/getEncryption',
          queryParameters: {'did': credentials.did},
          header: headers,
          timeout: httpTimeout,
        ),
        HttpClient.instance.postJson(
          'https://www.douyu.com/lapi/live/gateway/web/$normalizedRoomId',
          queryParameters: {'isH5': '1'},
          data: const <String, dynamic>{},
          formUrlEncoded: true,
          header: headers,
          timeout: httpTimeout,
        ),
      ]);

      final signingKeys = DouyuSigningKeys.parse(responses[0]);
      if (signingKeys == null) {
        return LiveSendDanmakuResult.failed(message: '获取斗鱼签名密钥失败');
      }

      final endpoint = parseGatewayAddress(responses[1]);
      if (endpoint == null) {
        return LiveSendDanmakuResult.failed(message: '获取斗鱼弹幕网关地址失败');
      }

      // 3. 建立 WebSocket 连接并驱动握手与发送状态机
      ws = await WebSocket.connect(
        endpoint,
        headers: <String, dynamic>{
          'Origin': DouyuUtils.douyuOrigin,
          'User-Agent': _defaultUserAgent,
        },
      ).timeout(remainingTime());

      final decoder = DouyuFrameDecoder();
      final completer = Completer<LiveSendDanmakuResult>();

      var loggedIn = false;
      var livresReady = false;
      var keepliveReady = false;
      var initclReady = false;
      var chatSent = false;

      String? keepliveTick;
      String? sentCst;
      int? serverMaxLen;
      int? initCooldownMs;

      void finish(LiveSendDanmakuResult result) {
        if (!completer.isCompleted) {
          completer.complete(result);
        }
      }

      void sendFrame(Map<String, Object> fields) {
        ws?.add(encodeFrame(fields));
      }

      final loginTs = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      // 四条件均就绪后校验房间字数上限并发送 chatmessage
      void trySendChatMessage() {
        if (chatSent ||
            !loggedIn ||
            !livresReady ||
            !keepliveReady ||
            !initclReady) {
          return;
        }
        if (serverMaxLen != null && text.runes.length > serverMaxLen!) {
          finish(LiveSendDanmakuResult.rejected(
            message: '弹幕内容超出直播间字数限制（最多 $serverMaxLen 字）',
          ));
          return;
        }

        chatSent = true;
        sentCst = DateTime.now().millisecondsSinceEpoch.toString();
        sendFrame(<String, Object>{
          'type': 'chatmessage',
          'content': text,
          'sender': credentials.uid,
          'dy': credentials.did,
          'col': 0,
          'pe': 0,
          'ifs': 0,
          'nc': 0,
          'dat': 0,
          'rev': 0,
          'tts': 0,
          'admzq': 0,
          'cst': sentCst!,
        });
      }

      void handleMessage(Map<String, String> msg) {
        if (completer.isCompleted) {
          return;
        }

        switch (msg['type']) {
          case 'loginres':
            // 校验登录态与账号限制状态
            if ((msg['userid'] ?? '') != credentials.uid) {
              finish(LiveSendDanmakuResult.needLogin(
                message: '斗鱼登录态已失效，请重新登录',
              ));
              return;
            }
            if ((int.tryParse(msg['npv'] ?? '0') ?? 0) != 0) {
              finish(LiveSendDanmakuResult.rejected(
                message: '当前斗鱼账号未完成手机号验证，无法发送弹幕',
              ));
              return;
            }
            if ((int.tryParse(msg['is_illegal'] ?? '0') ?? 0) != 0) {
              final reason = msg['ill_ct']?.trim() ?? '';
              finish(LiveSendDanmakuResult.rejected(
                message: reason.isNotEmpty
                    ? '当前斗鱼账号受限：$reason'
                    : '当前斗鱼账号处于受限状态，无法发送弹幕',
              ));
              return;
            }

            loggedIn = true;

            // 登录成功后发起 livreq 挑战请求与首包签名心跳 keeplive
            sendFrame(<String, Object>{
              'type': 'livreq',
              'alg_ver': '1.0',
              'key_ver': signingKeys.login.version,
            });

            final hbTs = DateTime.now().millisecondsSinceEpoch ~/ 1000;
            keepliveTick = hbTs.toString();
            final hbSign = DouyuSigningKeys.signGateway(
              isHeartbeat: true,
              keys: signingKeys,
              roomId: normalizedRoomId,
              did: credentials.did,
              timestampSec: hbTs,
            );
            sendFrame(<String, Object>{
              'type': 'keeplive',
              'vbw': 0,
              'cdn': '',
              'tick': hbTs,
              'kd': '',
              'alg_ver': hbSign['alg_ver']!,
              'key_ver': hbSign['key_ver']!,
              'sig': hbSign['sig']!,
            });
            trySendChatMessage();
            break;

          case 'livres':
            // 收到登录挑战后计算并上报 lsigreq 签名帧
            final challengeTs = DateTime.now().millisecondsSinceEpoch ~/ 1000;
            final challengeNonce = _firstNonEmpty(
              msg,
              const ['nonce', 'rand_str'],
            );
            final challengeIterations = _firstPositiveInt(
              msg,
              const ['its', 'enc_time'],
            );
            final loginSign = DouyuSigningKeys.signGateway(
              isHeartbeat: false,
              keys: signingKeys,
              roomId: normalizedRoomId,
              did: credentials.did,
              timestampSec: challengeTs,
              challengeNonce: challengeNonce,
              challengeIterations: challengeIterations,
            );
            sendFrame(<String, Object>{
              'type': 'lsigreq',
              'sig': loginSign['sig']!,
              'ts': challengeTs,
            });
            livresReady = true;
            trySendChatMessage();
            break;

          case 'keeplive':
            if (keepliveTick != null && msg['tick']?.trim() == keepliveTick) {
              keepliveReady = true;
              trySendChatMessage();
            }
            break;

          case 'initcl':
            final initUid = msg['uid']?.trim() ?? '';
            if (initUid.isNotEmpty && initUid != credentials.uid) {
              break;
            }
            final parsedMaxl = int.tryParse(msg['maxl']?.trim() ?? '');
            if (parsedMaxl != null && parsedMaxl > 0) {
              serverMaxLen = parsedMaxl;
            }
            final parsedCd = int.tryParse(msg['cd']?.trim() ?? '');
            if (parsedCd != null && parsedCd > 0) {
              initCooldownMs = parsedCd >= 100 ? parsedCd : parsedCd * 1000;
            }
            initclReady = true;
            trySendChatMessage();
            break;

          case 'chatres':
            if (!_matchesSentChat(
              msg: msg,
              chatSent: chatSent,
              sentCst: sentCst,
              uid: credentials.uid,
              roomId: normalizedRoomId,
              text: text,
            )) {
              return;
            }
            var result = mapChatRes(msg);
            if (result.isSuccess &&
                (msg['cd'] == null || msg['cd']!.isEmpty) &&
                initCooldownMs != null) {
              result = LiveSendDanmakuResult.success(
                message: result.message,
                cooldownMs: initCooldownMs,
              );
            }
            finish(result);
            break;

          case 'error':
            finish(_mapGatewayError(msg));
            break;
        }
      }

      subscription = ws.listen(
        (dynamic raw) {
          final List<int> chunk;
          if (raw is List<int>) {
            chunk = raw;
          } else if (raw is String) {
            chunk = utf8.encode(raw);
          } else {
            return;
          }
          for (final msg in decoder.feed(chunk)) {
            handleMessage(msg);
          }
        },
        onError: (Object error) {
          CoreLog.error(error);
          finish(LiveSendDanmakuResult.failed(message: '斗鱼弹幕连接异常，请稍后重试'));
        },
        onDone: () {
          finish(LiveSendDanmakuResult.failed(message: '斗鱼弹幕连接已断开，未收到发送确认'));
        },
      );

      // 发送首包 loginreq 启动握手
      sendFrame(buildLoginReq(
        roomId: normalizedRoomId,
        credentials: credentials,
        timestampSec: loginTs,
      ));

      return await completer.future.timeout(remainingTime());
    } on TimeoutException {
      return LiveSendDanmakuResult.failed(message: '发送弹幕超时，请稍后重试');
    } on CoreError catch (e) {
      return LiveSendDanmakuResult.failed(
        message: e.message.isNotEmpty ? e.message : '弹幕发送失败，请稍后重试',
        errorCode: e.statusCode == 0 ? null : e.statusCode,
      );
    } catch (e) {
      CoreLog.error(e);
      return LiveSendDanmakuResult.failed(message: '弹幕发送失败，请稍后重试');
    } finally {
      // 4. 释放 WebSocket 监听与连接资源
      try {
        await subscription?.cancel();
      } catch (_) {}
      try {
        await ws?.close();
      } catch (_) {}
    }
  }

  static String? _parseGatewayEntry(dynamic entry) {
    if (entry is! Map) {
      return null;
    }
    final domain = entry['domain']?.toString().trim() ?? '';
    final port = _parseInt(entry['port']);
    if (domain != 'wsproxy.douyu.com' ||
        port == null ||
        port < 6671 ||
        port > 6675) {
      return null;
    }
    return 'wss://wsproxy.douyu.com:$port/';
  }

  static String _unescapeStt(String value) {
    return value.replaceAll('@S', '/').replaceAll('@A', '@');
  }

  static bool _matchesSentChat({
    required Map<String, String> msg,
    required bool chatSent,
    required String? sentCst,
    required String uid,
    required String roomId,
    required String text,
  }) {
    if (!chatSent) {
      return false;
    }

    final respCst = msg['cst'] ?? '';
    if (respCst.isNotEmpty) {
      return respCst == sentCst;
    }

    final respUid = msg['uid'] ?? '';
    final respRid = msg['rid'] ?? '';
    final respTxt = msg['txt'] ?? '';
    if (respUid.isNotEmpty || respRid.isNotEmpty || respTxt.isNotEmpty) {
      final uidOk = respUid.isEmpty || respUid == uid;
      final ridOk = respRid.isEmpty || respRid == roomId;
      final txtOk = respTxt.isEmpty || respTxt == text;
      return uidOk && ridOk && txtOk;
    }
    return true;
  }

  static LiveSendDanmakuResult _mapGatewayError(Map<String, String> msg) {
    final code = int.tryParse(msg['code']?.trim() ?? '');
    if (code == 59) {
      return LiveSendDanmakuResult.needLogin(
        message: '斗鱼账号已在别处登录，请重新登录',
        errorCode: code,
      );
    }
    if (code == 51 ||
        code == 52 ||
        code == 53 ||
        code == 54 ||
        code == 55 ||
        code == 205) {
      return LiveSendDanmakuResult.needLogin(
        message: '斗鱼登录态已失效，请重新登录',
        errorCode: code,
      );
    }
    if (code == 267) {
      return LiveSendDanmakuResult.failed(
        message: '斗鱼弹幕网关已终止本次连接',
        errorCode: code,
      );
    }

    final detail = _firstNonEmpty(msg, const ['msg', 'txt']) ?? '';
    if (detail.isNotEmpty) {
      return LiveSendDanmakuResult.failed(
        message: '斗鱼网关返回错误：$detail',
        errorCode: code,
      );
    }
    return LiveSendDanmakuResult.failed(
      message: code != null ? '斗鱼网关返回错误（错误码 $code）' : '斗鱼网关返回异常错误',
      errorCode: code,
    );
  }

  static String? _firstNonEmpty(Map<String, String> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key]?.trim() ?? '';
      if (value.isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  static int? _firstPositiveInt(Map<String, String> map, List<String> keys) {
    for (final key in keys) {
      final value = int.tryParse(map[key]?.trim() ?? '');
      if (value != null && value > 0) {
        return value;
      }
    }
    return null;
  }
}

int? _parseInt(dynamic raw) {
  if (raw is int) {
    return raw;
  }
  if (raw == null) {
    return null;
  }
  return int.tryParse(raw.toString().trim());
}

Map<dynamic, dynamic>? _asJsonMap(dynamic payload) {
  if (payload is Map) {
    return payload;
  }
  if (payload is String) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        return decoded;
      }
    } catch (_) {}
  }
  return null;
}
