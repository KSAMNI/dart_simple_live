import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/platforms/huya/huya_message_sender.dart';
import 'package:test/test.dart';

/// 构造用于单测的 VerifyCookieRsp（cmd = 11）下行帧
Uint8List _buildVerifyCookieRsp({int? validate}) {
  final rsp = HuyaTarsWriter();
  if (validate != null) {
    rsp.writeInt(0, validate);
  }

  final cmd = HuyaTarsWriter()
    ..writeInt(0, kHuyaCmdVerifyCookieRsp)
    ..writeBytes(1, rsp.finish());
  return cmd.finish();
}

/// 构造用于单测的 WUP V3 SendMessageRsp（cmd = 4）下行帧
Uint8List _buildSendMessageRsp({
  int version = 3,
  int requestId = 1001,
  String servant = 'liveui',
  String func = 'sendMessage',
  String? frameworkCode,
  int? rpcCode,
  String rspKey = 'tRsp',
  bool includeRsp = true,
  int? status,
  String? toast,
}) {
  // 1. 构造 WUP 载荷 Map（按需写入 '' 与 tRsp/tResp）
  final entries = <MapEntry<String, Uint8List>>[];

  if (rpcCode != null) {
    final ret = HuyaTarsWriter()..writeInt(0, rpcCode);
    entries.add(MapEntry('', ret.finish()));
  }

  if (includeRsp) {
    final rsp = HuyaTarsWriter()..head(0, 10);
    if (status != null) {
      rsp.writeInt(0, status);
    }
    if (toast != null) {
      rsp.writeString(2, toast);
    }
    rsp.head(0, 11);
    entries.add(MapEntry(rspKey, rsp.finish()));
  }

  final payload = HuyaTarsWriter()
    ..head(0, 8)
    ..writeInt(0, entries.length);
  for (final entry in entries) {
    payload
      ..writeString(0, entry.key)
      ..writeBytes(1, entry.value);
  }

  // 2. 构造 RequestPacket
  final packet = HuyaTarsWriter()
    ..writeInt(1, version)
    ..writeInt(2, 0)
    ..writeInt(3, 0)
    ..writeInt(4, requestId)
    ..writeString(5, servant)
    ..writeString(6, func)
    ..writeBytes(7, payload.finish())
    ..writeInt(8, 0)
    ..head(9, 8)
    ..writeInt(0, 0);

  if (frameworkCode != null) {
    packet
      ..head(10, 8)
      ..writeInt(0, 1)
      ..writeString(0, 'STATUS_RESULT_CODE')
      ..writeString(1, frameworkCode);
  } else {
    packet
      ..head(10, 8)
      ..writeInt(0, 0);
  }

  final body = packet.finish();
  final wup = Uint8List(4 + body.length);
  ByteData.sublistView(wup, 0, 4).setUint32(0, wup.length, Endian.big);
  wup.setRange(4, wup.length, body);

  // 3. 封装外层 WebSocketCommand（cmd = 4）
  final cmd = HuyaTarsWriter()
    ..writeInt(0, kHuyaCmdWupRsp)
    ..writeBytes(1, wup);
  return cmd.finish();
}

/// 构造最小化的虎牙房间详情对象
LiveRoomDetail _huyaDetail({HuyaDanmakuArgs? args}) {
  return LiveRoomDetail(
    roomId: '660000',
    title: '测试虎牙直播间',
    cover: '',
    userName: 'anchor',
    userAvatar: '',
    online: 100,
    status: true,
    url: 'https://www.huya.com/660000',
    danmakuData: args,
  );
}

void main() {
  group('HuyaAuthCookie.parse', () {
    test('正常解析 udb_uid、udb_biztoken、guid 并过滤非法片段', () {
      const raw =
          ' udb_uid=123456789 ; broken_segment ; udb_biztoken=tok_abc== ; guid=g_001 ; extra=1 ';

      final parsed = HuyaAuthCookie.parse(raw);

      expect(parsed, isNotNull);
      expect(parsed!.uid, 123456789);
      expect(parsed.bizToken, 'tok_abc==');
      expect(parsed.guid, 'g_001');
      expect(
        parsed.cookie,
        'udb_uid=123456789; udb_biztoken=tok_abc==; guid=g_001; extra=1',
      );
    });

    test('缺少必要字段、UID 非正整数、含控制字符或超长时返回 null', () {
      expect(HuyaAuthCookie.parse(''), isNull);
      expect(HuyaAuthCookie.parse('udb_uid=0; udb_biztoken=abc'), isNull);
      expect(HuyaAuthCookie.parse('udb_uid=-5; udb_biztoken=abc'), isNull);
      expect(HuyaAuthCookie.parse('udb_uid=abc; udb_biztoken=abc'), isNull);
      expect(HuyaAuthCookie.parse('udb_uid=1001; guid=g1'), isNull);
      expect(
        HuyaAuthCookie.parse('udb_uid=1001; udb_biztoken=abc\r\nfoo=bar'),
        isNull,
      );
      expect(
        HuyaAuthCookie.parse('udb_uid=1001; udb_biztoken=${'a' * 16400}'),
        isNull,
      );
    });
  });

  group('encodeVerifyCookieRequest', () {
    test('编码外层 cmd=10 与内层 WSVerifyCookieReq 全部 tag 正确', () {
      const uid = 5000000001;
      const cookie = 'udb_uid=5000000001; udb_biztoken=tok';
      const guid = 'guid_xyz';

      final bytes = encodeVerifyCookieRequest(
        uid: uid,
        cookie: cookie,
        guid: guid,
      );

      // 1. 校验外层 WebSocketCommand
      final cmdReader = HuyaTarsReader(bytes);
      int? cmdType;
      Uint8List? reqBytes;
      int? traceFlag;

      while (!cmdReader.done) {
        final (tag, type) = cmdReader.head();
        if (tag == 0) {
          cmdType = cmdReader.readInt(type);
        } else if (tag == 1) {
          reqBytes = cmdReader.readBytes(type);
        } else if (tag == 2) {
          traceFlag = cmdReader.readInt(type);
        } else {
          cmdReader.skip(type);
        }
      }

      expect(cmdType, kHuyaCmdVerifyCookieReq);
      expect(traceFlag, 0);
      expect(reqBytes, isNotNull);

      // 2. 校验内层 WSVerifyCookieReq 各字段
      final reqReader = HuyaTarsReader(reqBytes!);
      final fields = <int, Object>{};
      while (!reqReader.done) {
        final (tag, type) = reqReader.head();
        if (tag == 0 || tag == 4) {
          fields[tag] = reqReader.readInt(type);
        } else {
          fields[tag] = reqReader.readString(type);
        }
      }

      expect(fields[0], uid);
      expect(fields[1], kHuyaWsUa);
      expect(fields[2], cookie);
      expect(fields[3], guid);
      expect(fields[4], 1);
      expect(fields[5], '');
    });
  });

  group('encodeSendMessageRequest', () {
    test('编码外层 cmd=3、MD5 与 WUP V3 SendMessageReq 结构正确', () {
      const uid = 9876543210;
      const cookie = 'udb_uid=9876543210; udb_biztoken=biz';
      const topSid = 12345678;
      const subSid = 87654321;
      const presenterUid = 3344556677;
      const content = '虎牙弹幕测试 666';
      const requestId = 4242;

      final bytes = encodeSendMessageRequest(
        uid: uid,
        cookie: cookie,
        topSid: topSid,
        subSid: subSid,
        presenterUid: presenterUid,
        content: content,
        requestId: requestId,
        fontColor: 0xff0000,
        guid: 'g_999',
      );

      // 1. 校验外层 WebSocketCommand 与 MD5
      final cmdReader = HuyaTarsReader(bytes);
      int? cmdType;
      Uint8List? wup;
      String? wupMd5;

      while (!cmdReader.done) {
        final (tag, type) = cmdReader.head();
        if (tag == 0) {
          cmdType = cmdReader.readInt(type);
        } else if (tag == 1) {
          wup = cmdReader.readBytes(type);
        } else if (tag == 6) {
          wupMd5 = cmdReader.readString(type);
        } else {
          cmdReader.skip(type);
        }
      }

      expect(cmdType, kHuyaCmdWupReq);
      expect(wup, isNotNull);
      expect(wupMd5, md5.convert(wup!).toString());

      // 2. 校验 WUP V3 前缀长度与 RequestPacket
      final totalLen = ByteData.sublistView(wup, 0, 4).getUint32(0, Endian.big);
      expect(totalLen, wup.length);

      final pktReader = HuyaTarsReader(Uint8List.sublistView(wup, 4));
      int? version;
      int? decodedReqId;
      String? servant;
      String? func;
      Uint8List? sBuffer;

      while (!pktReader.done) {
        final (tag, type) = pktReader.head();
        switch (tag) {
          case 1:
            version = pktReader.readInt(type);
          case 4:
            decodedReqId = pktReader.readInt(type);
          case 5:
            servant = pktReader.readString(type);
          case 6:
            func = pktReader.readString(type);
          case 7:
            sBuffer = pktReader.readBytes(type);
          default:
            pktReader.skip(type);
        }
      }

      expect(version, 3);
      expect(decodedReqId, requestId);
      expect(servant, 'liveui');
      expect(func, 'sendMessage');
      expect(sBuffer, isNotNull);

      // 3. 校验 WUP 载荷 Map {'tReq': reqBytes} 与 SendMessageReq 关键字段
      final bufReader = HuyaTarsReader(sBuffer!);
      final (mapTag, mapType) = bufReader.head();
      expect(mapTag, 0);
      expect(mapType, 8);
      expect(bufReader.readSize(), 1);
      final (_, kType) = bufReader.head();
      expect(bufReader.readString(kType), 'tReq');
      final (_, vType) = bufReader.head();
      final reqBytes = bufReader.readBytes(vType);

      final reqReader = HuyaTarsReader(reqBytes);
      final (outerTag, outerType) = reqReader.head();
      expect(outerTag, 0);
      expect(outerType, 10);

      int? decodedUid;
      String? decodedCookie;
      int? decodedTopSid;
      int? decodedSubSid;
      String? decodedContent;
      int? decodedFontColor;
      int? decodedPresenterUid;

      while (!reqReader.done) {
        final (tag, type) = reqReader.head();
        if (type == 11) {
          break;
        }
        if (tag == 0 && type == 10) {
          while (!reqReader.done) {
            final (uTag, uType) = reqReader.head();
            if (uType == 11) break;
            if (uTag == 0) {
              decodedUid = reqReader.readInt(uType);
            } else if (uTag == 4) {
              decodedCookie = reqReader.readString(uType);
            } else {
              reqReader.skip(uType);
            }
          }
        } else if (tag == 1) {
          decodedTopSid = reqReader.readInt(type);
        } else if (tag == 2) {
          decodedSubSid = reqReader.readInt(type);
        } else if (tag == 3) {
          decodedContent = reqReader.readString(type);
        } else if (tag == 6 && type == 10) {
          while (!reqReader.done) {
            final (bTag, bType) = reqReader.head();
            if (bType == 11) break;
            if (bTag == 0) {
              decodedFontColor = reqReader.readInt(bType);
            } else {
              reqReader.skip(bType);
            }
          }
        } else if (tag == 8) {
          decodedPresenterUid = reqReader.readInt(type);
        } else {
          reqReader.skip(type);
        }
      }

      expect(decodedUid, uid);
      expect(decodedCookie, cookie);
      expect(decodedTopSid, topSid);
      expect(decodedSubSid, subSid);
      expect(decodedContent, content);
      expect(decodedFontColor, 0xff0000);
      expect(decodedPresenterUid, presenterUid);
    });
  });

  group('decodeHuyaSendFrame', () {
    test('空帧与非目标命令帧正确分类', () {
      expect(decodeHuyaSendFrame(Uint8List(0)).kind, HuyaSendFrameKind.empty);

      final pushCmd = HuyaTarsWriter()
        ..writeInt(0, 7)
        ..writeBytes(1, Uint8List.fromList([1, 2, 3]));
      final other = decodeHuyaSendFrame(pushCmd.finish());
      expect(other.kind, HuyaSendFrameKind.other);
      expect(other.cmdType, 7);
    });

    test('VerifyCookieRsp 显式成功、省略默认 0 与校验失败', () {
      final ok = decodeHuyaSendFrame(_buildVerifyCookieRsp(validate: 0));
      expect(ok.kind, HuyaSendFrameKind.verifyCookie);
      expect(ok.validate, 0);
      expect(ok.explicitValidate, isTrue);

      final omitted = decodeHuyaSendFrame(_buildVerifyCookieRsp());
      expect(omitted.kind, HuyaSendFrameKind.verifyCookie);
      expect(omitted.validate, 0);
      expect(omitted.explicitValidate, isFalse);

      final failed = decodeHuyaSendFrame(_buildVerifyCookieRsp(validate: -1));
      expect(failed.kind, HuyaSendFrameKind.verifyCookie);
      expect(failed.validate, -1);
      expect(failed.explicitValidate, isTrue);
    });

    test('SendMessageRsp 覆盖显式 0、省略 status+rpcCode=0、905、限流、登录失效与 tResp', () {
      final explicitOk = decodeHuyaSendFrame(
        _buildSendMessageRsp(requestId: 101, status: 0),
      );
      expect(explicitOk.kind, HuyaSendFrameKind.sendMessage);
      expect(explicitOk.requestId, 101);
      expect(explicitOk.status, 0);
      expect(explicitOk.explicitStatus, isTrue);

      final omittedOk = decodeHuyaSendFrame(
        _buildSendMessageRsp(
          requestId: 102,
          rpcCode: 0,
          rspKey: 'tResp',
          frameworkCode: '0',
        ),
      );
      expect(omittedOk.kind, HuyaSendFrameKind.sendMessage);
      expect(omittedOk.requestId, 102);
      expect(omittedOk.frameworkCode, 0);
      expect(omittedOk.rpcCode, 0);
      expect(omittedOk.status, 0);
      expect(omittedOk.explicitStatus, isFalse);

      final needPhone = decodeHuyaSendFrame(
        _buildSendMessageRsp(requestId: 103, status: 905, toast: '请绑定手机号'),
      );
      expect(needPhone.status, 905);
      expect(needPhone.toast, '请绑定手机号');

      final rateLimited = decodeHuyaSendFrame(
        _buildSendMessageRsp(requestId: 104, status: 1002, toast: '发言太快，请稍后再试'),
      );
      expect(rateLimited.status, 1002);
      expect(rateLimited.toast, '发言太快，请稍后再试');

      final loginExpired = decodeHuyaSendFrame(
        _buildSendMessageRsp(requestId: 105, status: 1003, toast: '登录状态已失效'),
      );
      expect(loginExpired.status, 1003);
      expect(loginExpired.toast, '登录状态已失效');
    });

    test('畸形帧（截断、长度不匹配、非 V3、未闭合结构体）返回 invalid', () {
      expect(
        decodeHuyaSendFrame(Uint8List.fromList([0x06, 0x10, 0x41])).kind,
        HuyaSendFrameKind.invalid,
      );

      final badLenCmd = HuyaTarsWriter()
        ..writeInt(0, kHuyaCmdWupRsp)
        ..writeBytes(1, Uint8List.fromList([0x00, 0x00, 0x00, 0x20, 0x01]));
      expect(
        decodeHuyaSendFrame(badLenCmd.finish()).kind,
        HuyaSendFrameKind.invalid,
      );

      final badVer = _buildSendMessageRsp(version: 2, status: 0);
      expect(decodeHuyaSendFrame(badVer).kind, HuyaSendFrameKind.invalid);
    });
  });

  group('classifySendResponse', () {
    test('显式 status=0 与省略 status+rpcCode=0 均返回 success(cooldownMs: 3000)', () {
      final explicitOk = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 1,
          status: 0,
          explicitStatus: true,
        ),
      );
      expect(explicitOk.status, LiveSendDanmakuStatus.success);
      expect(explicitOk.cooldownMs, 3000);

      final omittedOk = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 2,
          rpcCode: 0,
          status: 0,
          explicitStatus: false,
        ),
      );
      expect(omittedOk.status, LiveSendDanmakuStatus.success);
      expect(omittedOk.cooldownMs, 3000);
    });

    test('框架码或 RPC 码非 0 返回 rejected', () {
      final badFramework = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 1,
          frameworkCode: -7,
          status: 0,
          explicitStatus: true,
        ),
      );
      expect(badFramework.status, LiveSendDanmakuStatus.rejected);
      expect(badFramework.message, '虎牙发送通道未受理本次弹幕');
      expect(badFramework.errorCode, -7);

      final badRpc = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 2,
          rpcCode: -3,
          status: 0,
          explicitStatus: true,
        ),
      );
      expect(badRpc.status, LiveSendDanmakuStatus.rejected);
      expect(badRpc.message, '虎牙发送通道未受理本次弹幕');
      expect(badRpc.errorCode, -3);
    });

    test('缺失 status 或省略 status 且无 0 返回码佐证时返回 failed', () {
      final noStatus = classifySendResponse(
        const HuyaSendFrame.sendMessage(requestId: 1, rpcCode: 0),
      );
      expect(noStatus.status, LiveSendDanmakuStatus.failed);
      expect(noStatus.message, contains('未能确认虎牙发送结果'));

      final unconfirmed = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 2,
          status: 0,
          explicitStatus: false,
        ),
      );
      expect(unconfirmed.status, LiveSendDanmakuStatus.failed);
      expect(unconfirmed.message, contains('未能确认虎牙发送结果'));
    });

    test('905 未绑手机、限流 toast、登录失效 toast 与普通错误码正确分类', () {
      final phone = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 1,
          status: 905,
          explicitStatus: true,
        ),
      );
      expect(phone.status, LiveSendDanmakuStatus.rejected);
      expect(phone.errorCode, 905);
      expect(phone.message, '虎牙要求绑定手机号后才能发言');

      final rateLimit = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 2,
          status: 1001,
          explicitStatus: true,
          toast: '您发言过于频繁，请休息一下',
        ),
      );
      expect(rateLimit.status, LiveSendDanmakuStatus.rateLimited);
      expect(rateLimit.cooldownMs, 5000);
      expect(rateLimit.errorCode, 1001);

      final needLogin = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 3,
          status: 1002,
          explicitStatus: true,
          toast: '请重新登录后再发言',
        ),
      );
      expect(needLogin.status, LiveSendDanmakuStatus.needLogin);
      expect(needLogin.errorCode, 1002);

      final rejected = classifySendResponse(
        const HuyaSendFrame.sendMessage(
          requestId: 4,
          status: 1009,
          explicitStatus: true,
          toast: '您已被禁言',
        ),
      );
      expect(rejected.status, LiveSendDanmakuStatus.rejected);
      expect(rejected.message, '您已被禁言');
      expect(rejected.errorCode, 1009);
    });
  });

  group('HuyaSite 前置校验', () {
    test('声明支持发弹幕且最大字数 30，校验空内容/超长/登录态/通道参数', () async {
      final site = HuyaSite();
      expect(site.supportsSendDanmaku, isTrue);
      expect(site.maxDanmakuLength, 30);

      final validDetail = _huyaDetail(
        args: HuyaDanmakuArgs(ayyuid: 100, topSid: 200, subSid: 300),
      );

      expect(
        (await site.sendDanmaku(detail: validDetail, message: '   ')).status,
        LiveSendDanmakuStatus.rejected,
      );
      expect(
        (await site.sendDanmaku(detail: validDetail, message: '弹' * 31)).status,
        LiveSendDanmakuStatus.rejected,
      );
      expect(
        (await site.sendDanmaku(detail: validDetail, message: '你好')).status,
        LiveSendDanmakuStatus.needLogin,
      );

      // 注入合法 Cookie 后若缺少有效频道参数则返回 rejected
      site.setSiteAttrs(
        jsonEncode({'cookie': 'udb_uid=12345; udb_biztoken=valid_tok'}),
      );
      final missingArgs = await site.sendDanmaku(
        detail: _huyaDetail(
          args: HuyaDanmakuArgs(ayyuid: 0, topSid: 0, subSid: 0),
        ),
        message: '你好',
      );
      expect(missingArgs.status, LiveSendDanmakuStatus.rejected);

      // 空 cookie 退出登录可安全重置
      site.setSiteAttrs(jsonEncode({'cookie': ''}));
      final afterLogout = await site.sendDanmaku(
        detail: validDetail,
        message: '你好',
      );
      expect(afterLogout.status, LiveSendDanmakuStatus.needLogin);
    });
  });
}
