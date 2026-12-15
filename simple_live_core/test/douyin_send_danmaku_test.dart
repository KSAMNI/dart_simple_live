import 'dart:convert';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/platforms/douyin/douyin_message_sender.dart';
import 'package:simple_live_core/src/platforms/douyin/douyin_ticket_signer.dart';
import 'package:test/test.dart';

void main() {
  // Node.js crypto.diffieHellman + hkdfSync + createHmac 实测权威向量
  const testPrivPem = '-----BEGIN PRIVATE KEY-----\n'
      'MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQg+qpzGGKrdef49HEO\n'
      'DVdiGUWuYyC3aiAGqFKpMNeUfsihRANCAAQqSG2XXz+/5smLZjBY6sAagrqgZK0h\n'
      'orvKPoVXwHbu56Dk2zjca9nijK+825AXUkUjV83Z6mnftm+YCbsVOza6\n'
      '-----END PRIVATE KEY-----\n';
  const expectedClientPubB64 =
      'BCpIbZdfP7/myYtmMFjqwBqCuqBkrSGiu8o+hVfAdu7noOTbONxr2eKMr7zbkBdSRSNXzdnqad+2b5gJuxU7Nro=';
  const expectedSharedHex =
      '78158e7a392012eaebd08355a3c7c962d9d571d2faa470f225fce9dc52e60bc3';
  const expectedHkdfKeyHex =
      'c591792a4fa564f21fedcc51a3b233f58e47d130087c49d336f932702cdce517';
  const expectedReqSign = 'Rdc6ogTa772k+D6ia1vfeNG/bzbPtgmRjoWozIMdyuM=';
  const expectedPageSign = 'GRsAtgHWWvdOGIt7gTrd3D7pFMz98T4QOKDs5kgQqw4=';
  const testTimestampSec = 1760000000;
  const testTicket = 'test-ticket-123';

  group('DouyinTicketSigner P-256 ECDH / HKDF / bd-ticket-guard 向量对拍', () {
    test('parseEcPrivateKeyPem 与 derivePublicKeyUncompressed 与 Node.js 输出逐字节一致', () {
      final d = DouyinTicketSigner.parseEcPrivateKeyPem(testPrivPem);
      final pubBytes = DouyinTicketSigner.derivePublicKeyUncompressed(d);

      expect(pubBytes.length, 65);
      expect(pubBytes.first, 0x04);
      expect(base64Encode(pubBytes), expectedClientPubB64);
    });

    test('computeEcdhSharedSecret 与 hkdfSha256 与 Node.js 输出逐字节一致', () {
      final d = DouyinTicketSigner.parseEcPrivateKeyPem(testPrivPem);
      final peerBytes = DouyinTicketSigner.hexToBytes(kDouyinPeerPublicKeyHex);

      final shared = DouyinTicketSigner.computeEcdhSharedSecret(d, peerBytes);
      expect(DouyinTicketSigner.bytesToHex(shared), expectedSharedHex);

      final hkdfKey = DouyinTicketSigner.hkdfSha256(shared);
      expect(DouyinTicketSigner.bytesToHex(hkdfKey), expectedHkdfKeyHex);
    });

    test('signTicketHeaders 与 signPageGuardCookie 签名结果与 Node.js 完全一致', () {
      final material = DouyinSigningMaterial.fromMap(<String, dynamic>{
        'ticket': testTicket,
        'tsSign': 'ts.2.demo-sign',
        'clientCert': 'pub.$expectedClientPubB64',
        'privateKeyPem': testPrivPem,
      });
      expect(material, isNotNull);

      // 校验 bd-ticket-guard-* 请求头
      final headers = DouyinTicketSigner.signTicketHeaders(
        material: material!,
        urlPath: '/webcast/room/chat/',
        timestampSec: testTimestampSec,
      );
      expect(headers['bd-ticket-guard-ree-public-key'], expectedClientPubB64);
      expect(headers['bd-ticket-guard-web-version'], '2');
      expect(headers['bd-ticket-guard-web-sign-type'], '1');
      expect(headers['bd-ticket-guard-version'], '2');

      final clientData = jsonDecode(
        utf8.decode(base64Decode(headers['bd-ticket-guard-client-data']!)),
      ) as Map<String, dynamic>;
      expect(clientData['ts_sign'], 'ts.2.demo-sign');
      expect(clientData['req_content'], 'ticket,path,timestamp');
      expect(clientData['req_sign'], expectedReqSign);
      expect(clientData['timestamp'], testTimestampSec);
      expect(clientData['t_trust'], 1);

      // 校验 bd-web-sign-page-guard Cookie
      final pageGuard = DouyinTicketSigner.signPageGuardCookie(
        material: material,
        timestampSec: testTimestampSec,
      );
      expect(pageGuard.startsWith('bd-web-sign-page-guard='), isTrue);

      final encodedPayload = Uri.decodeComponent(
        pageGuard.substring('bd-web-sign-page-guard='.length),
      );
      final pageData = jsonDecode(
        utf8.decode(base64Decode(encodedPayload)),
      ) as Map<String, dynamic>;
      expect(pageData['req_content'], 'ticket,domain,timestamp');
      expect(pageData['req_sign'], expectedPageSign);
      expect(pageData['ree_public_key'], expectedClientPubB64);
    });

    test('DouyinSigningMaterial.fromMap 校验 clientCert 不匹配或非法 tsSign 时返回 null', () {
      expect(
        DouyinSigningMaterial.fromMap(<String, dynamic>{
          'ticket': testTicket,
          'tsSign': 'ts.2.demo',
          'clientCert': 'pub.invalid',
          'privateKeyPem': testPrivPem,
        }),
        isNull,
      );

      expect(
        DouyinSigningMaterial.fromMap(<String, dynamic>{
          'ticket': testTicket,
          'tsSign': 'bad-prefix',
          'privateKeyPem': testPrivPem,
        }),
        isNull,
      );
    });
  });

  group('DouyinMessageSender 签名与响应解析', () {
    test('signHttpQuery 生成稳定合法的 a_bogus 字符串', () {
      const ua =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
      final sig1 = DouyinMessageSender.signHttpQuery(
        'aid=6383&room_id=7376429659866598196&content=hello',
        ua,
        startMs: 1760000000100,
        endMs: 1760000000105,
        randomSeeds: const [1234, 5678, 9012],
      );
      final sig2 = DouyinMessageSender.signHttpQuery(
        'aid=6383&room_id=7376429659866598196&content=hello',
        ua,
        startMs: 1760000000100,
        endMs: 1760000000105,
        randomSeeds: const [1234, 5678, 9012],
      );

      expect(sig1, isNotEmpty);
      expect(sig1, equals(sig2));
      expect(sig1.length, greaterThan(100));
    });

    test('parseSendResponse 正确处理成功回执', () {
      final result = DouyinMessageSender.parseSendResponse(
        statusCode: 200,
        headers: const <String, List<String>>{},
        body: <String, dynamic>{
          'status_code': 0,
          'data': <String, dynamic>{
            'msg_id_str': '7456789012345678901',
            'content': '666',
            'room_id_str': '7376429659866598196',
          },
        },
        expectedText: '666',
        expectedRoomId: '7376429659866598196',
      );

      expect(result.isSuccess, isTrue);
      expect(result.cooldownMs, 5000);
    });

    test('parseSendResponse 正确识别安全验证、频控、403 与各业务错误码', () {
      final verifyHeader = DouyinMessageSender.parseSendResponse(
        statusCode: 200,
        headers: const <String, List<String>>{
          'bdturing-verify': <String>['{"type":"verify"}'],
        },
        body: const <String, dynamic>{},
        expectedText: '666',
        expectedRoomId: '7376429659866598196',
      );
      expect(verifyHeader.status, LiveSendDanmakuStatus.rejected);

      final rateLimited = DouyinMessageSender.parseSendResponse(
        statusCode: 429,
        headers: const <String, List<String>>{},
        body: const <String, dynamic>{},
        expectedText: '666',
        expectedRoomId: '7376429659866598196',
      );
      expect(rateLimited.status, LiveSendDanmakuStatus.rateLimited);

      final sharkVerify = DouyinMessageSender.parseSendResponse(
        statusCode: 200,
        headers: const <String, List<String>>{},
        body: <String, dynamic>{
          'status_code': 0,
          'data': <String, dynamic>{'shark_decision_conf': <String, dynamic>{}},
        },
        expectedText: '666',
        expectedRoomId: '7376429659866598196',
      );
      expect(sharkVerify.status, LiveSendDanmakuStatus.rejected);

      final loginExpired = DouyinMessageSender.parseSendResponse(
        statusCode: 200,
        headers: const <String, List<String>>{},
        body: const <String, dynamic>{'status_code': 20003},
        expectedText: '666',
        expectedRoomId: '7376429659866598196',
      );
      expect(loginExpired.status, LiveSendDanmakuStatus.needLogin);
      expect(loginExpired.errorCode, 20003);

      for (final code in const [50001, 50004, 50008, 40001]) {
        final rejected = DouyinMessageSender.parseSendResponse(
          statusCode: 200,
          headers: const <String, List<String>>{},
          body: <String, dynamic>{'status_code': code},
          expectedText: '666',
          expectedRoomId: '7376429659866598196',
        );
        expect(rejected.status, LiveSendDanmakuStatus.rejected);
        expect(rejected.errorCode, code);
      }

      final forbidden = DouyinMessageSender.parseSendResponse(
        statusCode: 403,
        headers: const <String, List<String>>{},
        body: const <String, dynamic>{},
        expectedText: '666',
        expectedRoomId: '7376429659866598196',
      );
      expect(forbidden.status, LiveSendDanmakuStatus.rejected);

      final missingId = DouyinMessageSender.parseSendResponse(
        statusCode: 200,
        headers: const <String, List<String>>{},
        body: const <String, dynamic>{
          'status_code': 0,
          'data': <String, dynamic>{'content': '666'},
        },
        expectedText: '666',
        expectedRoomId: '7376429659866598196',
      );
      expect(missingId.status, LiveSendDanmakuStatus.failed);
    });
  });

  group('DouyinSite 弹幕能力与前置校验', () {
    LiveRoomDetail buildDetail() {
      return LiveRoomDetail(
        roomId: '416144012050',
        title: '测试直播间',
        cover: '',
        userName: '主播',
        userAvatar: '',
        online: 1,
        status: true,
        url: 'https://live.douyin.com/416144012050',
        danmakuData: DouyinDanmakuArgs(
          webRid: '416144012050',
          roomId: '7376429659866598196',
          userId: '123456789012',
          cookie: '',
        ),
      );
    }

    test('声明支持发弹幕且最大字数为 50，校验未登录、缺签名材料、空消息、超长及清空凭证', () async {
      final site = DouyinSite();
      final detail = buildDetail();

      expect(site.supportsSendDanmaku, isTrue);
      expect(site.maxDanmakuLength, 50);

      // 未登录
      final noLogin = await site.sendDanmaku(detail: detail, message: '测试');
      expect(noLogin.status, LiveSendDanmakuStatus.needLogin);

      // 仅有 Cookie 但缺少 Web 登录签名材料
      site.setSiteAttrs(jsonEncode({'cookie': 'sessionid=abc123'}));
      final noSign = await site.sendDanmaku(detail: detail, message: '测试');
      expect(noSign.status, LiveSendDanmakuStatus.needLogin);

      // 注入完整签名材料后测试空消息与超长拦截
      site.setSiteAttrs(jsonEncode({
        'cookie': 'sessionid=abc123',
        'ticket': testTicket,
        'tsSign': 'ts.2.demo',
        'clientCert': 'pub.$expectedClientPubB64',
        'privateKeyPem': testPrivPem,
      }));
      final emptyMsg = await site.sendDanmaku(detail: detail, message: '   ');
      expect(emptyMsg.status, LiveSendDanmakuStatus.rejected);

      final tooLong = await site.sendDanmaku(detail: detail, message: 'a' * 51);
      expect(tooLong.status, LiveSendDanmakuStatus.rejected);

      // 清空 cookie 时同步清空签名材料
      site.setSiteAttrs(jsonEncode({'cookie': ''}));
      final afterLogout = await site.sendDanmaku(detail: detail, message: '测试');
      expect(afterLogout.status, LiveSendDanmakuStatus.needLogin);
    });
  });
}
