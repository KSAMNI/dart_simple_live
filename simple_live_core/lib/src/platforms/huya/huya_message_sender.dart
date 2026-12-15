// 虎牙 TARS V3 编解码与一次性鉴权 WebSocket 弹幕发送器。
// 协议参考自 GPL-3.0 同源项目 Fy1ng/Fy1Sync。

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:simple_live_core/src/model/live_send_danmaku_result.dart';

/// 虎牙弹幕 WebSocket 服务地址
const String kHuyaWsUrl = 'wss://cdnws.api.huya.com/';

/// 虎牙 WebSocket 协议层 UA 标识
const String kHuyaWsUa = 'webh5&2611251004&websocket';

/// 虎牙桌面端浏览器 UA
const String kHuyaDesktopUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// 虎牙 WebSocket 命令字
const int kHuyaCmdWupReq = 3;
const int kHuyaCmdWupRsp = 4;
const int kHuyaCmdVerifyCookieReq = 10;
const int kHuyaCmdVerifyCookieRsp = 11;

final RegExp _huyaControlCharRegExp = RegExp(r'[\x00-\x1f\x7f]');
final RegExp _huyaPositiveIntRegExp = RegExp(r'^[1-9]\d*$');
final RegExp _huyaRateLimitRegExp = RegExp(r'频繁|太快|稍后|休息');

/// 虎牙鉴权 Cookie 解析结果
class HuyaAuthCookie {
  static const int maxCookieBytes = 16384;

  final int uid;
  final String bizToken;
  final String guid;
  final String cookie;

  const HuyaAuthCookie({
    required this.uid,
    required this.bizToken,
    required this.guid,
    required this.cookie,
  });

  /// 解析并校验虎牙 Cookie，缺少必要鉴权字段或格式非法时返回 null
  static HuyaAuthCookie? parse(String rawCookie) {
    // 1. 校验非空、控制字符与字节长度上限
    final trimmed = rawCookie.trim();
    if (trimmed.isEmpty || _huyaControlCharRegExp.hasMatch(trimmed)) {
      return null;
    }
    if (utf8.encode(trimmed).length > maxCookieBytes) {
      return null;
    }

    // 2. 提取合法键值对并过滤异常片段
    final cleanPairs = <String>[];
    String rawUid = '';
    String bizToken = '';
    String guid = '';

    for (final segment in trimmed.split(';')) {
      final item = segment.trim();
      if (item.isEmpty) {
        continue;
      }
      final eqIndex = item.indexOf('=');
      if (eqIndex <= 0) {
        continue;
      }

      final key = item.substring(0, eqIndex).trim();
      final value = item.substring(eqIndex + 1).trim();
      if (key.isEmpty || key.contains(RegExp(r'\s'))) {
        continue;
      }

      cleanPairs.add('$key=$value');
      if (key == 'udb_uid') {
        rawUid = value;
      } else if (key == 'udb_biztoken') {
        bizToken = value;
      } else if (key == 'guid') {
        guid = value;
      }
    }

    // 3. 校验必要字段：udb_uid 必须为正整数，udb_biztoken 必须非空
    if (!_huyaPositiveIntRegExp.hasMatch(rawUid) || bizToken.isEmpty) {
      return null;
    }
    final uid = int.tryParse(rawUid);
    if (uid == null || uid <= 0) {
      return null;
    }

    return HuyaAuthCookie(
      uid: uid,
      bizToken: bizToken,
      guid: guid,
      cookie: cleanPairs.join('; '),
    );
  }
}

/// 精简自包含 TARS 二进制写入器
class HuyaTarsWriter {
  final BytesBuilder _buf = BytesBuilder(copy: false);

  /// 写入 TARS 字段头（tag + type）
  void head(int tag, int type) {
    if (tag < 15) {
      _buf.addByte((tag << 4) | (type & 0x0f));
    } else {
      _buf.addByte(0xf0 | (type & 0x0f));
      _buf.addByte(tag & 0xff);
    }
  }

  /// 写入 32 位有符号整数（自动压缩为 zero / int8 / int16 / int32）
  void writeInt(int tag, int value) {
    if (value == 0) {
      head(tag, 12);
      return;
    }
    if (value >= -128 && value <= 127) {
      head(tag, 0);
      _buf.addByte(value & 0xff);
      return;
    }
    if (value >= -32768 && value <= 32767) {
      head(tag, 1);
      final bd = ByteData(2)..setInt16(0, value, Endian.big);
      _buf.add(bd.buffer.asUint8List());
      return;
    }
    head(tag, 2);
    final bd = ByteData(4)..setInt32(0, value, Endian.big);
    _buf.add(bd.buffer.asUint8List());
  }

  /// 写入 64 位有符号整数（int32 范围内复用压缩编码）
  void writeInt64(int tag, int value) {
    if (value >= -2147483648 && value <= 2147483647) {
      writeInt(tag, value);
      return;
    }
    head(tag, 3);
    final bd = ByteData(8)..setInt64(0, value, Endian.big);
    _buf.add(bd.buffer.asUint8List());
  }

  /// 写入 UTF-8 字符串（按字节长度选择 String1 / String4）
  void writeString(int tag, String value) {
    final bytes = utf8.encode(value);
    if (bytes.length <= 255) {
      head(tag, 6);
      _buf.addByte(bytes.length);
    } else {
      head(tag, 7);
      final bd = ByteData(4)..setUint32(0, bytes.length, Endian.big);
      _buf.add(bd.buffer.asUint8List());
    }
    _buf.add(bytes);
  }

  /// 写入 SimpleList 字节数组
  void writeBytes(int tag, Uint8List bytes) {
    head(tag, 13);
    head(0, 0);
    writeInt(0, bytes.length);
    _buf.add(bytes);
  }

  /// 导出当前已写入的字节序列
  Uint8List finish() => _buf.toBytes();
}

/// 精简自包含 TARS 二进制读取器（带包体大小与嵌套深度保护）
class HuyaTarsReader {
  static const int maxPacket = 262144;
  static const int maxDepth = 32;

  final Uint8List _data;
  int _pos = 0;

  HuyaTarsReader(this._data) {
    if (_data.length > maxPacket) {
      throw FormatException('TARS 数据包超出上限: ${_data.length}');
    }
  }

  /// 是否已读取至缓冲区末尾
  bool get done => _pos >= _data.length;

  /// 读取指定长度的字节切片
  Uint8List take(int size) {
    if (size < 0 || _pos + size > _data.length) {
      throw const FormatException('TARS 读取越界');
    }
    final slice = Uint8List.sublistView(_data, _pos, _pos + size);
    _pos += size;
    return slice;
  }

  /// 读取字段头，返回 `(tag, type)`
  (int, int) head() {
    final byte = take(1)[0];
    final type = byte & 0x0f;
    var tag = (byte >> 4) & 0x0f;
    if (tag == 15) {
      tag = take(1)[0];
    }
    return (tag, type);
  }

  /// 按 TARS 类型读取有符号整数
  int readInt(int type) {
    switch (type) {
      case 12:
        return 0;
      case 0:
        return ByteData.sublistView(take(1)).getInt8(0);
      case 1:
        return ByteData.sublistView(take(2)).getInt16(0, Endian.big);
      case 2:
        return ByteData.sublistView(take(4)).getInt32(0, Endian.big);
      case 3:
        return ByteData.sublistView(take(8)).getInt64(0, Endian.big);
      default:
        throw FormatException('无效的 TARS 整数类型: $type');
    }
  }

  /// 读取容器长度字段（tag 必须为 0）
  int readSize() {
    final (tag, type) = head();
    if (tag != 0) {
      throw FormatException('TARS 长度字段 tag 非 0: $tag');
    }
    final size = readInt(type);
    if (size < 0 || size > maxPacket) {
      throw FormatException('TARS 容器长度非法: $size');
    }
    return size;
  }

  /// 读取 UTF-8 字符串
  String readString(int type) {
    switch (type) {
      case 6:
        final len = take(1)[0];
        return utf8.decode(take(len), allowMalformed: true);
      case 7:
        final len = ByteData.sublistView(take(4)).getUint32(0, Endian.big);
        if (len > maxPacket) {
          throw FormatException('TARS 字符串长度超限: $len');
        }
        return utf8.decode(take(len), allowMalformed: true);
      default:
        throw FormatException('无效的 TARS 字符串类型: $type');
    }
  }

  /// 读取 SimpleList 字节数组
  Uint8List readBytes(int type) {
    if (type != 13) {
      throw FormatException('无效的 TARS SimpleList 类型: $type');
    }
    final (_, elemType) = head();
    if (elemType != 0) {
      throw FormatException('TARS SimpleList 元素类型非法: $elemType');
    }
    final size = readSize();
    return Uint8List.fromList(take(size));
  }

  /// 跳过未知字段（含嵌套 Map / List / Struct 深度限制）
  void skip(int type, [int depth = 0]) {
    if (depth >= maxDepth) {
      throw const FormatException('TARS 嵌套深度超限');
    }

    switch (type) {
      case 0:
        take(1);
        return;
      case 1:
        take(2);
        return;
      case 2:
      case 4:
        take(4);
        return;
      case 3:
      case 5:
        take(8);
        return;
      case 6:
        take(take(1)[0]);
        return;
      case 7:
        final len = ByteData.sublistView(take(4)).getUint32(0, Endian.big);
        if (len > maxPacket) {
          throw FormatException('TARS 字符串跳过长度超限: $len');
        }
        take(len);
        return;
      case 8:
        final size = readSize();
        for (var i = 0; i < size; i++) {
          final (_, kType) = head();
          skip(kType, depth + 1);
          final (_, vType) = head();
          skip(vType, depth + 1);
        }
        return;
      case 9:
        final size = readSize();
        for (var i = 0; i < size; i++) {
          final (_, eType) = head();
          skip(eType, depth + 1);
        }
        return;
      case 10:
        while (!done) {
          final (_, fieldType) = head();
          if (fieldType == 11) {
            return;
          }
          skip(fieldType, depth + 1);
        }
        throw const FormatException('TARS 结构体缺少结束标记');
      case 11:
      case 12:
        return;
      case 13:
        final (_, elemType) = head();
        if (elemType != 0) {
          throw FormatException('TARS SimpleList 元素类型非法: $elemType');
        }
        take(readSize());
        return;
      default:
        throw FormatException('未知的 TARS 字段类型: $type');
    }
  }
}

/// 编码虎牙 Cookie 鉴权请求帧（cmd = 10）
Uint8List encodeVerifyCookieRequest({
  required int uid,
  required String cookie,
  String guid = '',
  String ua = kHuyaWsUa,
}) {
  // 1. 构造内层 WSVerifyCookieReq
  final req = HuyaTarsWriter()
    ..writeInt64(0, uid)
    ..writeString(1, ua)
    ..writeString(2, cookie)
    ..writeString(3, guid)
    ..writeInt(4, 1)
    ..writeString(5, '');

  // 2. 封装外层 WebSocketCommand（cmd = 10）
  final cmd = HuyaTarsWriter()
    ..writeInt(0, kHuyaCmdVerifyCookieReq)
    ..writeBytes(1, req.finish())
    ..writeInt64(2, 0);

  return cmd.finish();
}

/// 编码虎牙发送弹幕请求帧（cmd = 3，WUP V3 liveui.sendMessage）
Uint8List encodeSendMessageRequest({
  required int uid,
  required String cookie,
  required int topSid,
  required int subSid,
  required int presenterUid,
  required String content,
  required int requestId,
  int fontColor = -1,
  String guid = '',
  String ua = kHuyaWsUa,
}) {
  // 1. 构造 SendMessageReq（外层以 struct tag 0 包裹）
  final req = HuyaTarsWriter()..head(0, 10);

  // 1.1 tag 0: UserId
  req
    ..head(0, 10)
    ..writeInt64(0, uid)
    ..writeString(1, guid)
    ..writeString(2, '')
    ..writeString(3, ua)
    ..writeString(4, cookie)
    ..writeInt(5, 0)
    ..writeString(6, 'Chrome')
    ..writeString(7, '')
    ..head(0, 11);

  // 1.2 tag 1~4: 频道与弹幕内容
  req
    ..writeInt64(1, topSid)
    ..writeInt64(2, subSid)
    ..writeString(3, content)
    ..writeInt(4, 0);

  // 1.3 tag 5: ContentFormat
  req
    ..head(5, 10)
    ..writeInt(0, -1)
    ..writeInt(1, 4)
    ..writeInt(2, 0)
    ..writeInt(3, -1)
    ..writeInt(4, -1)
    ..writeInt(5, -1)
    ..head(0, 11);

  // 1.4 tag 6: BulletFormat（含嵌套子结构体与空列表）
  req
    ..head(6, 10)
    ..writeInt(0, fontColor)
    ..writeInt(1, 4)
    ..writeInt(2, 0)
    ..writeInt(3, 1)
    ..writeInt(4, 0)
    ..head(5, 10)
    ..writeInt(0, 0)
    ..writeInt(1, 0)
    ..writeInt(2, -1)
    ..writeInt(3, 100)
    ..writeInt(4, -1)
    ..writeInt(5, 100)
    ..writeString(6, '')
    ..writeInt(7, -1)
    ..writeInt(8, -1)
    ..head(0, 11)
    ..head(6, 9)
    ..writeInt(0, 0)
    ..writeInt(7, 0)
    ..writeInt(8, -1)
    ..head(0, 11);

  // 1.5 tag 7~11: 扩展字段与 SendMessageFormat
  req
    ..head(7, 9)
    ..writeInt(0, 0)
    ..writeInt64(8, presenterUid)
    ..head(9, 9)
    ..writeInt(0, 0)
    ..head(10, 10)
    ..writeInt(0, 0)
    ..writeInt64(1, 0)
    ..writeInt64(2, 0)
    ..head(0, 11)
    ..writeInt(11, 0)
    ..head(0, 11);

  // 2. 打包为 WUP V3 载荷 Map {'tReq': reqBytes}
  final payload = HuyaTarsWriter()
    ..head(0, 8)
    ..writeInt(0, 1)
    ..writeString(0, 'tReq')
    ..writeBytes(1, req.finish());

  // 3. 构造 RequestPacket 并前缀 4 字节大端总长
  final packet = HuyaTarsWriter()
    ..writeInt(1, 3)
    ..writeInt(2, 0)
    ..writeInt(3, 0)
    ..writeInt(4, requestId)
    ..writeString(5, 'liveui')
    ..writeString(6, 'sendMessage')
    ..writeBytes(7, payload.finish())
    ..writeInt(8, 0)
    ..head(9, 8)
    ..writeInt(0, 0)
    ..head(10, 8)
    ..writeInt(0, 0);

  final packetBody = packet.finish();
  final wup = Uint8List(4 + packetBody.length);
  ByteData.sublistView(wup, 0, 4).setUint32(0, wup.length, Endian.big);
  wup.setRange(4, wup.length, packetBody);

  // 4. 封装外层 WebSocketCommand（cmd = 3，携带 WUP MD5）
  final cmd = HuyaTarsWriter()
    ..writeInt(0, kHuyaCmdWupReq)
    ..writeBytes(1, wup)
    ..writeInt64(2, 0)
    ..writeString(3, '')
    ..writeInt(4, 0)
    ..writeInt64(5, 0)
    ..writeString(6, md5.convert(wup).toString());

  return cmd.finish();
}

/// 虎牙发送链路下行帧类型
enum HuyaSendFrameKind {
  empty,
  other,
  invalid,
  verifyCookie,
  sendMessage,
}

/// 虎牙发送链路下行帧解码模型
class HuyaSendFrame {
  final HuyaSendFrameKind kind;
  final int? cmdType;
  final int? validate;
  final bool explicitValidate;
  final int? requestId;
  final int? frameworkCode;
  final int? rpcCode;
  final int? status;
  final bool explicitStatus;
  final String toast;
  final String? error;

  const HuyaSendFrame._({
    required this.kind,
    this.cmdType,
    this.validate,
    this.explicitValidate = false,
    this.requestId,
    this.frameworkCode,
    this.rpcCode,
    this.status,
    this.explicitStatus = false,
    this.toast = '',
    this.error,
  });

  const HuyaSendFrame.empty() : this._(kind: HuyaSendFrameKind.empty);

  const HuyaSendFrame.other({int? cmdType})
      : this._(kind: HuyaSendFrameKind.other, cmdType: cmdType);

  const HuyaSendFrame.invalid([String? error])
      : this._(kind: HuyaSendFrameKind.invalid, error: error);

  const HuyaSendFrame.verifyCookie({
    required int validate,
    required bool explicitValidate,
  }) : this._(
          kind: HuyaSendFrameKind.verifyCookie,
          cmdType: kHuyaCmdVerifyCookieRsp,
          validate: validate,
          explicitValidate: explicitValidate,
        );

  const HuyaSendFrame.sendMessage({
    required int requestId,
    int? frameworkCode,
    int? rpcCode,
    int? status,
    bool explicitStatus = false,
    String toast = '',
  }) : this._(
          kind: HuyaSendFrameKind.sendMessage,
          cmdType: kHuyaCmdWupRsp,
          requestId: requestId,
          frameworkCode: frameworkCode,
          rpcCode: rpcCode,
          status: status,
          explicitStatus: explicitStatus,
          toast: toast,
        );
}

/// 解码虎牙发送链路下行帧（兼容 VerifyCookieRsp 与 WUP V3 SendMessageRsp）
HuyaSendFrame decodeHuyaSendFrame(Uint8List data) {
  if (data.isEmpty) {
    return const HuyaSendFrame.empty();
  }

  try {
    // 1. 解码外层 WebSocketCommand
    final cmdReader = HuyaTarsReader(data);
    int? cmdType;
    Uint8List? cmdData;

    while (!cmdReader.done) {
      final (tag, type) = cmdReader.head();
      if (tag == 0) {
        cmdType = cmdReader.readInt(type);
      } else if (tag == 1) {
        cmdData = cmdReader.readBytes(type);
      } else {
        cmdReader.skip(type);
      }
    }

    if (cmdType == null) {
      return const HuyaSendFrame.invalid('缺少 cmdType');
    }

    // 2. 处理 VerifyCookieRsp（cmd = 11）
    if (cmdType == kHuyaCmdVerifyCookieRsp) {
      var validate = 0;
      var explicitValidate = false;

      if (cmdData != null && cmdData.isNotEmpty) {
        final rspReader = HuyaTarsReader(cmdData);
        while (!rspReader.done) {
          final (tag, type) = rspReader.head();
          if (tag == 0) {
            validate = rspReader.readInt(type);
            explicitValidate = true;
          } else {
            rspReader.skip(type);
          }
        }
      }

      return HuyaSendFrame.verifyCookie(
        validate: validate,
        explicitValidate: explicitValidate,
      );
    }

    // 3. 忽略非 WUP 响应帧（如心跳、广播推送等）
    if (cmdType != kHuyaCmdWupRsp) {
      return HuyaSendFrame.other(cmdType: cmdType);
    }

    // 4. 校验 WUP 响应头长度并解码 RequestPacket
    if (cmdData == null || cmdData.length < 4) {
      return const HuyaSendFrame.invalid('WUP 响应长度不足');
    }
    final totalLen = ByteData.sublistView(cmdData, 0, 4).getUint32(0, Endian.big);
    if (totalLen != cmdData.length) {
      return HuyaSendFrame.invalid('WUP 响应总长不匹配: $totalLen != ${cmdData.length}');
    }

    final pktReader = HuyaTarsReader(Uint8List.sublistView(cmdData, 4));
    var version = 0;
    var requestId = 0;
    var servant = '';
    var func = '';
    Uint8List? sBuffer;
    var statusMap = const <String, String>{};

    while (!pktReader.done) {
      final (tag, type) = pktReader.head();
      switch (tag) {
        case 1:
          version = pktReader.readInt(type);
        case 4:
          requestId = pktReader.readInt(type);
        case 5:
          servant = pktReader.readString(type);
        case 6:
          func = pktReader.readString(type);
        case 7:
          sBuffer = pktReader.readBytes(type);
        case 10:
          statusMap = _readStringMap(pktReader, type);
        default:
          pktReader.skip(type);
      }
    }

    // 非 liveui.sendMessage 的 WUP 响应按 other 跳过
    if (servant != 'liveui' || func != 'sendMessage') {
      return HuyaSendFrame.other(cmdType: cmdType);
    }
    if (version != 3) {
      return HuyaSendFrame.invalid('非 WUP V3 协议版本: $version');
    }

    final rawFrameworkCode = statusMap['STATUS_RESULT_CODE'];
    final frameworkCode =
        rawFrameworkCode != null ? int.tryParse(rawFrameworkCode.trim()) : null;

    // 5. 解码 WUP V3 载荷 Map（提取 rpcCode 与 SendMessageRsp）
    int? rpcCode;
    int? status;
    var explicitStatus = false;
    var toast = '';

    if (sBuffer != null && sBuffer.isNotEmpty) {
      final payloadMap = _decodeWupPayloadMap(sBuffer);

      // 5.1 提取 RPC 返回码（key 为空串）
      final retBytes = payloadMap[''];
      if (retBytes != null && retBytes.isNotEmpty) {
        final retReader = HuyaTarsReader(retBytes);
        while (!retReader.done) {
          final (tag, type) = retReader.head();
          if (tag == 0) {
            rpcCode = retReader.readInt(type);
          } else {
            retReader.skip(type);
          }
        }
      }

      // 5.2 提取 SendMessageRsp（key 为 tRsp 或 tResp）
      final rspBytes = payloadMap['tRsp'] ?? payloadMap['tResp'];
      if (rspBytes != null && rspBytes.isNotEmpty) {
        final parsed = _decodeSendMessageRsp(rspBytes);
        status = parsed.status;
        explicitStatus = parsed.explicitStatus;
        toast = parsed.toast;
      }
    }

    return HuyaSendFrame.sendMessage(
      requestId: requestId,
      frameworkCode: frameworkCode,
      rpcCode: rpcCode,
      status: status,
      explicitStatus: explicitStatus,
      toast: toast,
    );
  } catch (e) {
    return HuyaSendFrame.invalid(e.toString());
  }
}

/// 将解码后的虎牙发送响应帧分类为统一的弹幕发送结果
LiveSendDanmakuResult classifySendResponse(HuyaSendFrame frame) {
  if (frame.kind != HuyaSendFrameKind.sendMessage) {
    return LiveSendDanmakuResult.failed(
      message: '未能确认虎牙发送结果，请到官方直播间核对',
    );
  }

  // 1. 检查框架层与 RPC 层返回码
  if (frame.frameworkCode != null && frame.frameworkCode != 0) {
    return LiveSendDanmakuResult.rejected(
      message: '虎牙发送通道未受理本次弹幕',
      errorCode: frame.frameworkCode,
    );
  }
  if (frame.rpcCode != null && frame.rpcCode != 0) {
    return LiveSendDanmakuResult.rejected(
      message: '虎牙发送通道未受理本次弹幕',
      errorCode: frame.rpcCode,
    );
  }

  // 2. 校验业务状态是否可确认（省略默认 0 时需由 rpcCode == 0 或 frameworkCode == 0 佐证）
  final status = frame.status;
  if (status == null ||
      (!frame.explicitStatus && frame.rpcCode != 0 && frame.frameworkCode != 0)) {
    return LiveSendDanmakuResult.failed(
      message: '未能确认虎牙发送结果，请到官方直播间核对',
    );
  }

  // 3. 映射特定业务错误码与提示文案
  if (status == 905) {
    return LiveSendDanmakuResult.rejected(
      message: '虎牙要求绑定手机号后才能发言',
      errorCode: 905,
    );
  }

  if (status != 0) {
    final toast = frame.toast.trim();
    if (toast.isNotEmpty && _huyaRateLimitRegExp.hasMatch(toast)) {
      return LiveSendDanmakuResult.rateLimited(
        message: toast,
        errorCode: status,
        cooldownMs: 5000,
      );
    }
    if (toast.isNotEmpty && toast.contains('登录')) {
      return LiveSendDanmakuResult.needLogin(
        message: toast,
        errorCode: status,
      );
    }
    return LiveSendDanmakuResult.rejected(
      message: toast.isNotEmpty ? toast : '虎牙拒绝了本次弹幕（错误码：$status）',
      errorCode: status,
    );
  }

  // 4. 发送成功
  return LiveSendDanmakuResult.success(cooldownMs: 3000);
}

/// 虎牙一次性鉴权 WebSocket 弹幕发送器
class HuyaMessageSender {
  static const Duration defaultTimeout = Duration(seconds: 12);

  /// 建立一次性 WSS 连接完成 Cookie 鉴权并发送单条弹幕
  static Future<LiveSendDanmakuResult> send({
    required HuyaAuthCookie auth,
    required int topSid,
    required int subSid,
    required int presenterUid,
    required String content,
    int fontColor = -1,
    String ua = kHuyaWsUa,
    Duration timeout = defaultTimeout,
  }) async {
    final deadline = DateTime.now().add(timeout);
    Duration remaining() {
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) {
        throw TimeoutException('虎牙发送弹幕超时', timeout);
      }
      return left;
    }

    var requestId = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
    if (requestId == 0) {
      requestId = 1;
    }

    WebSocket? ws;
    StreamSubscription<dynamic>? sub;
    StreamController<Uint8List>? controller;
    StreamIterator<Uint8List>? iterator;

    try {
      // 1. 建立 WebSocket 连接并立即缓冲下行二进制帧
      ws = await WebSocket.connect(
        kHuyaWsUrl,
        headers: <String, dynamic>{
          'Origin': 'https://www.huya.com',
          'User-Agent': kHuyaDesktopUa,
        },
      ).timeout(remaining());

      final frameController = StreamController<Uint8List>();
      controller = frameController;
      sub = ws.listen(
        (event) {
          if (frameController.isClosed) {
            return;
          }
          if (event is Uint8List) {
            frameController.add(event);
          } else if (event is List<int>) {
            frameController.add(Uint8List.fromList(event));
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!frameController.isClosed) {
            frameController.addError(error, stackTrace);
          }
        },
        onDone: () {
          if (!frameController.isClosed) {
            frameController.close();
          }
        },
      );
      iterator = StreamIterator<Uint8List>(frameController.stream);

      // 2. 发送 Cookie 鉴权请求并等待 VerifyCookieRsp
      ws.add(
        encodeVerifyCookieRequest(
          uid: auth.uid,
          cookie: auth.cookie,
          guid: auth.guid,
          ua: ua,
        ),
      );

      HuyaSendFrame? verifyFrame;
      while (await iterator.moveNext().timeout(remaining())) {
        final frame = decodeHuyaSendFrame(iterator.current);
        if (frame.kind == HuyaSendFrameKind.verifyCookie) {
          verifyFrame = frame;
          break;
        }
        if (frame.kind == HuyaSendFrameKind.invalid) {
          return LiveSendDanmakuResult.failed(message: '虎牙鉴权响应解析失败');
        }
      }

      if (verifyFrame == null) {
        return LiveSendDanmakuResult.failed(message: '虎牙连接在鉴权完成前已断开');
      }
      if (verifyFrame.validate != 0) {
        return LiveSendDanmakuResult.needLogin(
          message: '虎牙登录凭证已失效，请重新登录',
          errorCode: verifyFrame.validate,
        );
      }

      // 3. 发送 WUP V3 弹幕请求并等待匹配的 SendMessageRsp
      ws.add(
        encodeSendMessageRequest(
          uid: auth.uid,
          cookie: auth.cookie,
          topSid: topSid,
          subSid: subSid,
          presenterUid: presenterUid,
          content: content,
          requestId: requestId,
          fontColor: fontColor,
          guid: auth.guid,
          ua: ua,
        ),
      );

      while (await iterator.moveNext().timeout(remaining())) {
        final frame = decodeHuyaSendFrame(iterator.current);
        if (frame.kind == HuyaSendFrameKind.sendMessage &&
            frame.requestId == requestId) {
          return classifySendResponse(frame);
        }
        if (frame.kind == HuyaSendFrameKind.invalid) {
          return LiveSendDanmakuResult.failed(message: '虎牙发送响应解析失败');
        }
      }

      return LiveSendDanmakuResult.failed(message: '虎牙连接在确认发送结果前已断开');
    } on TimeoutException {
      return LiveSendDanmakuResult.failed(message: '发送虎牙弹幕超时，请稍后重试');
    } on SocketException {
      return LiveSendDanmakuResult.failed(message: '连接虎牙弹幕服务失败，请检查网络');
    } on WebSocketException {
      return LiveSendDanmakuResult.failed(message: '虎牙弹幕通道异常，请稍后重试');
    } catch (_) {
      return LiveSendDanmakuResult.failed(message: '发送虎牙弹幕失败，请稍后重试');
    } finally {
      // 4. 确保释放一次性连接与流订阅资源
      try {
        await iterator?.cancel();
      } catch (_) {}
      try {
        await sub?.cancel();
      } catch (_) {}
      try {
        await controller?.close();
      } catch (_) {}
      try {
        await ws?.close();
      } catch (_) {}
    }
  }
}

/// 读取 TARS `Map<String, String>`
Map<String, String> _readStringMap(HuyaTarsReader reader, int type) {
  if (type != 8) {
    throw FormatException('无效的 TARS Map 类型: $type');
  }
  final size = reader.readSize();
  final map = <String, String>{};
  for (var i = 0; i < size; i++) {
    final (kt, kType) = reader.head();
    if (kt != 0) {
      throw FormatException('TARS Map 键 tag 非 0: $kt');
    }
    final key = reader.readString(kType);

    final (vt, vType) = reader.head();
    if (vt != 1) {
      throw FormatException('TARS Map 值 tag 非 1: $vt');
    }
    map[key] = reader.readString(vType);
  }
  return map;
}

/// 解码 WUP V3 载荷 `Map<String, Uint8List>`（tag 0）
Map<String, Uint8List> _decodeWupPayloadMap(Uint8List buffer) {
  final reader = HuyaTarsReader(buffer);
  final map = <String, Uint8List>{};

  while (!reader.done) {
    final (tag, type) = reader.head();
    if (tag == 0 && type == 8) {
      final size = reader.readSize();
      for (var i = 0; i < size; i++) {
        final (kt, kType) = reader.head();
        if (kt != 0) {
          throw FormatException('WUP 载荷键 tag 非 0: $kt');
        }
        final key = reader.readString(kType);

        final (vt, vType) = reader.head();
        if (vt != 1) {
          throw FormatException('WUP 载荷值 tag 非 1: $vt');
        }
        map[key] = reader.readBytes(vType);
      }
    } else {
      reader.skip(type);
    }
  }

  return map;
}

/// 解码 SendMessageRsp 结构体（外层 tag 0 type 10，内层 tag 0 iStatus、tag 2 sToast）
({int? status, bool explicitStatus, String toast}) _decodeSendMessageRsp(
  Uint8List bytes,
) {
  final reader = HuyaTarsReader(bytes);
  int? status;
  var explicitStatus = false;
  var toast = '';

  while (!reader.done) {
    final (tag, type) = reader.head();
    if (tag == 0 && type == 10) {
      // 进入结构体，未显式编码 iStatus 时 TARS 默认值为 0
      status = 0;
      var closed = false;

      while (!reader.done) {
        final (fieldTag, fieldType) = reader.head();
        if (fieldType == 11) {
          closed = true;
          break;
        }
        if (fieldTag == 0) {
          status = reader.readInt(fieldType);
          explicitStatus = true;
        } else if (fieldTag == 2) {
          toast = reader.readString(fieldType);
        } else {
          reader.skip(fieldType);
        }
      }

      if (!closed) {
        throw const FormatException('SendMessageRsp 结构体缺少结束标记');
      }
    } else {
      reader.skip(type);
    }
  }

  return (status: status, explicitStatus: explicitStatus, toast: toast);
}
