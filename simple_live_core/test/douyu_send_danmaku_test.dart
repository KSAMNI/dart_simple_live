import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_message_sender.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_utils.dart';
import 'package:test/test.dart';

/// 构造服务端下发二进制帧（packType 默认 690）用于解码器测试
Uint8List _buildServerFrame(String payload, {int packType = 690}) {
  final body = utf8.encode(payload);
  final frameLen = 4 + 4 + body.length + 1;
  final bytes = Uint8List(4 + frameLen);
  final header = ByteData.view(bytes.buffer);
  header.setUint32(0, frameLen, Endian.little);
  header.setUint32(4, frameLen, Endian.little);
  header.setUint16(8, packType, Endian.little);
  bytes[10] = 0;
  bytes[11] = 0;
  bytes.setRange(12, 12 + body.length, body);
  bytes[bytes.length - 1] = 0;
  return bytes;
}

/// 构造最小化的房间详情对象
LiveRoomDetail _detailOf({String roomId = '9999'}) {
  return LiveRoomDetail(
    roomId: roomId,
    title: '斗鱼测试间',
    cover: '',
    userName: 'tester',
    userAvatar: '',
    online: 0,
    status: true,
    url: 'https://www.douyu.com/$roomId',
  );
}

void main() {
  const validDid = '10000000000000000000000000001501';

  group('DouyuDanmaku 帧长度与 STT 编解码', () {
    test('serializeDouyu 正确按 UTF-8 字节长度计算中文帧头', () {
      const body = 'type@=chatmessage/content@=你好斗鱼/';
      final utf8Len = utf8.encode(body).length;
      final expectedFrameLen = 4 + 4 + utf8Len + 1;

      final frame = Uint8List.fromList(DouyuDanmaku().serializeDouyu(body));
      final header = ByteData.view(frame.buffer);

      expect(frame.length, 4 + expectedFrameLen);
      expect(header.getUint32(0, Endian.little), expectedFrameLen);
      expect(header.getUint32(4, Endian.little), expectedFrameLen);
      expect(header.getUint16(8, Endian.little), 689);
      expect(frame.last, 0);
      expect(utf8.decode(frame.sublist(12, frame.length - 1)), body);
    });

    test('escapeStt / serializeStt / parseSttFlat 互逆并正确处理 @ 与 /', () {
      expect(DouyuDanmaku.escapeStt('a@b/c@S'), 'a@Ab@Sc@AS');

      final encoded = DouyuDanmaku.serializeStt(<String, Object>{
        'type': 'chatmessage',
        'content': '你好@世界/100%@S',
        'empty': '',
      });
      expect(
        encoded,
        'type@=chatmessage/content@=你好@A世界@S100%@AS/empty@=/',
      );

      final parsed = DouyuMessageSender.parseSttFlat(encoded);
      expect(parsed, <String, String>{
        'type': 'chatmessage',
        'content': '你好@世界/100%@S',
        'empty': '',
      });

      // 非法 STT 文本返回 null
      expect(DouyuMessageSender.parseSttFlat(''), isNull);
      expect(DouyuMessageSender.parseSttFlat('type@=chatres'), isNull);
      expect(DouyuMessageSender.parseSttFlat('invalid/'), isNull);
    });

    test('encodeFrame 构造 689 客户端帧且长度与负载正确', () {
      final frame = DouyuMessageSender.encodeFrame(<String, Object>{
        'type': 'chatmessage',
        'content': '中文弹幕',
      });
      final header = ByteData.view(frame.buffer);
      const expectedPayload = 'type@=chatmessage/content@=中文弹幕/';
      final expectedLen = 4 + 4 + utf8.encode(expectedPayload).length + 1;

      expect(header.getUint32(0, Endian.little), expectedLen);
      expect(header.getUint32(4, Endian.little), expectedLen);
      expect(header.getUint16(8, Endian.little), 689);
      expect(frame.last, 0);
      expect(utf8.decode(frame.sublist(12, frame.length - 1)), expectedPayload);
    });

    test('normalizeMessageText 规范化反斜杠并拒绝控制字符与超长内容', () {
      expect(DouyuMessageSender.normalizeMessageText('  a\\b  '), 'a＼b');
      expect(DouyuMessageSender.normalizeMessageText('   '), isNull);
      expect(DouyuMessageSender.normalizeMessageText('line1\nline2'), isNull);
      expect(DouyuMessageSender.normalizeMessageText('a\u2028b'), isNull);
      expect(DouyuMessageSender.normalizeMessageText('中' * 667), isNull);
      expect(DouyuMessageSender.normalizeMessageText('中' * 666), isNotNull);
    });
  });

  group('DouyuMessageCredentials.parse', () {
    test('支持 jwt 鉴权并解码 acf_username', () {
      const cookie =
          'acf_uid=123456; acf_did=$validDid; acf_username=%E6%96%97%E9%B1%BC%E7%94%A8%E6%88%B7; acf_dmjwt_token=jwt_val';

      final creds = DouyuMessageCredentials.parse(cookie);
      expect(creds, isNotNull);
      expect(creds!.uid, '123456');
      expect(creds.did, validDid);
      expect(creds.username, '斗鱼用户');
      expect(creds.jwt, 'jwt_val');
    });

    test('支持 auth_wl（password）并支持 fallbackDid 回退', () {
      const cookie = 'acf_uid=98765; acf_username=auto_user; acf_auth_wl=pwd_token';

      final creds = DouyuMessageCredentials.parse(
        cookie,
        fallbackDid: validDid,
      );
      expect(creds, isNotNull);
      expect(creds!.did, validDid);
      expect(creds.password, 'pwd_token');
    });

    test('支持 ltkid + biz + stk 三元组鉴权并优先读取 dy_did', () {
      const cookie =
          'acf_uid=555; dy_did=$validDid; acf_username=u1; acf_ltkid=lt1; acf_biz=1; acf_stk=st1';

      final creds = DouyuMessageCredentials.parse(cookie);
      expect(creds, isNotNull);
      expect(creds!.ltkid, 'lt1');
      expect(creds.biz, '1');
      expect(creds.stk, 'st1');
    });

    test('缺少关键字段或鉴权票据不完整时返回 null', () {
      // uid 非正整数
      expect(
        DouyuMessageCredentials.parse(
          'acf_uid=0; acf_did=$validDid; acf_username=u1; acf_dmjwt_token=jwt',
        ),
        isNull,
      );
      // did 不满足 32 位十六进制且无合法 fallbackDid
      expect(
        DouyuMessageCredentials.parse(
          'acf_uid=123; acf_did=short_did; acf_username=u1; acf_dmjwt_token=jwt',
          fallbackDid: 'invalid',
        ),
        isNull,
      );
      // 缺少 username
      expect(
        DouyuMessageCredentials.parse(
          'acf_uid=123; acf_did=$validDid; acf_dmjwt_token=jwt',
        ),
        isNull,
      );
      // ltkid/biz/stk 三元组不完整且无 jwt/password
      expect(
        DouyuMessageCredentials.parse(
          'acf_uid=123; acf_did=$validDid; acf_username=u1; acf_ltkid=lt1; acf_biz=1',
        ),
        isNull,
      );
    });
  });

  group('DouyuSigningKeys.parse 与 signGateway', () {
    final validEncPayload = <String, dynamic>{
      'error': 0,
      'data': <String, dynamic>{
        'rand_str': 'seed_nonce',
        'enc_time': 2,
        'cpp': <String, dynamic>{
          'danmu': <String, dynamic>{'key': 'login_secret', 'key_ver': '101'},
          'heartbeat': <String, dynamic>{'key': 'hb_secret', 'key_ver': '202'},
        },
      },
    };

    test('正确解析 getEncryption 并按迭代次数计算登录与心跳签名', () {
      final keys = DouyuSigningKeys.parse(validEncPayload);
      expect(keys, isNotNull);
      expect(keys!.nonce, 'seed_nonce');
      expect(keys.iterations, 2);

      // 校验登录签名（2 次迭代）
      final loginSign = DouyuSigningKeys.signGateway(
        isHeartbeat: false,
        keys: keys,
        roomId: '9999',
        did: validDid,
        timestampSec: 1700000000,
      );
      final h1 = md5.convert(utf8.encode('seed_noncelogin_secret')).toString();
      final h2 = md5.convert(utf8.encode('${h1}login_secret')).toString();
      final expectedLoginSig = md5
          .convert(utf8.encode('${h2}login_secret9999${validDid}1700000000'))
          .toString();

      expect(loginSign, <String, String>{
        'alg_ver': '1.0',
        'key_ver': '101',
        'sig': expectedLoginSig,
      });

      // 校验心跳签名并覆盖挑战 nonce 与迭代次数
      final hbSign = DouyuSigningKeys.signGateway(
        isHeartbeat: true,
        keys: keys,
        roomId: '9999',
        did: validDid,
        timestampSec: 1700000005,
        challengeNonce: 'chal_nonce',
        challengeIterations: 1,
      );
      final hbH1 = md5.convert(utf8.encode('chal_noncehb_secret')).toString();
      final expectedHbSig = md5
          .convert(utf8.encode('${hbH1}hb_secret9999${validDid}1700000005'))
          .toString();

      expect(hbSign, <String, String>{
        'alg_ver': '1.0',
        'key_ver': '202',
        'sig': expectedHbSig,
      });
    });

    test('异常 error 或越界 enc_time 返回 null', () {
      expect(DouyuSigningKeys.parse({'error': 1, 'data': {}}), isNull);
      expect(
        DouyuSigningKeys.parse({
          'error': 0,
          'data': {
            'rand_str': 'abc',
            'enc_time': 10001,
            'cpp': {
              'danmu': {'key': 'k1', 'key_ver': '1'},
              'heartbeat': {'key': 'k2', 'key_ver': '2'},
            },
          },
        }),
        isNull,
      );
    });

    test('buildLoginReq 正确计算 vk 并包含协议必填字段', () {
      const creds = DouyuMessageCredentials(
        uid: '12345',
        did: validDid,
        username: 'tester',
        jwt: 'jwt_token',
      );
      final req = DouyuMessageSender.buildLoginReq(
        roomId: '9999',
        credentials: creds,
        timestampSec: 1700000123,
      );
      const salt = r"r5*^5;}2#${XF[h+;'./.Q'1;,-]f'p[";
      final expectedVk = md5
          .convert(utf8.encode('1700000123$salt$validDid'))
          .toString();

      expect(req['type'], 'loginreq');
      expect(req['roomid'], '9999');
      expect(req['devid'], validDid);
      expect(req['jwt'], 'jwt_token');
      expect(req['rt'], 1700000123);
      expect(req['vk'], expectedVk);
      expect(req['dmbt'], 'chrome');
      expect(req['dmbv'], '144');
    });
  });

  group('DouyuMessageSender.parseGatewayAddress', () {
    test('解析合法 List / Map 网关地址并校验域名与端口范围 6671..6675', () {
      final fromList = DouyuMessageSender.parseGatewayAddress({
        'error': 0,
        'data': {
          'wss': [
            {'domain': 'evil.example.com', 'port': 6671},
            {'domain': 'wsproxy.douyu.com', 'port': '6673'},
          ],
        },
      });
      expect(fromList, 'wss://wsproxy.douyu.com:6673/');

      final fromMap = DouyuMessageSender.parseGatewayAddress({
        'error': 0,
        'data': {
          'wss': {'domain': 'wsproxy.douyu.com', 'port': 6675},
        },
      });
      expect(fromMap, 'wss://wsproxy.douyu.com:6675/');
    });

    test('拒绝非白名单域名、越界端口或非 0 错误码', () {
      expect(
        DouyuMessageSender.parseGatewayAddress({
          'error': 1,
          'data': {
            'wss': [
              {'domain': 'wsproxy.douyu.com', 'port': 6671},
            ],
          },
        }),
        isNull,
      );
      expect(
        DouyuMessageSender.parseGatewayAddress({
          'error': 0,
          'data': {
            'wss': [
              {'domain': 'wsproxy.douyu.com', 'port': 6670},
              {'domain': 'wsproxy.douyu.com', 'port': 6676},
              {'domain': 'other.douyu.com', 'port': 6672},
            ],
          },
        }),
        isNull,
      );
    });
  });

  group('DouyuFrameDecoder 粘包与半包解析', () {
    test('单次 feed 支持多帧粘包拆分，并安全跳过非 690 帧与畸形帧', () {
      final decoder = DouyuFrameDecoder();
      final frame1 = _buildServerFrame('type@=loginres/userid@=12345/');
      final ignoredType = _buildServerFrame('type@=ignored/', packType: 689);
      final malformedStt = _buildServerFrame('not_valid_stt_payload');
      final frame2 = _buildServerFrame('type@=chatres/res@=288/cd@=4/');

      final combined = <int>[
        ...frame1,
        ...ignoredType,
        ...malformedStt,
        ...frame2,
      ];

      final decoded = decoder.feed(combined);
      expect(decoded.length, 2);
      expect(decoded[0]['type'], 'loginres');
      expect(decoded[0]['userid'], '12345');
      expect(decoded[1]['type'], 'chatres');
      expect(decoded[1]['res'], '288');
      expect(decoded[1]['cd'], '4');
    });

    test('分片半包在字节凑齐后完整解出', () {
      final decoder = DouyuFrameDecoder();
      final f1 = _buildServerFrame('type@=initcl/maxl@=50/cd@=3/');
      final f2 = _buildServerFrame('type@=keeplive/tick@=1700000000/');
      final stream = <int>[...f1, ...f2];

      final collected = <Map<String, String>>[];
      // 每次仅喂入 5 字节，模拟极端半包切分
      for (var i = 0; i < stream.length; i += 5) {
        final end = (i + 5 > stream.length) ? stream.length : i + 5;
        collected.addAll(decoder.feed(stream.sublist(i, end)));
      }

      expect(collected.length, 2);
      expect(collected[0], <String, String>{
        'type': 'initcl',
        'maxl': '50',
        'cd': '3',
      });
      expect(collected[1], <String, String>{
        'type': 'keeplive',
        'tick': '1700000000',
      });
    });
  });

  group('DouyuMessageSender.mapChatRes', () {
    test('成功码 288 与 356 正确解析冷却时间与默认 3000ms', () {
      final r288 = DouyuMessageSender.mapChatRes({'res': '288'});
      expect(r288.status, LiveSendDanmakuStatus.success);
      expect(r288.cooldownMs, 3000);

      final r356 = DouyuMessageSender.mapChatRes({'res': '356', 'cd': '5'});
      expect(r356.status, LiveSendDanmakuStatus.success);
      expect(r356.cooldownMs, 5000);
    });

    test('完整映射常见业务拒绝、频控与未知状态码', () {
      final rejectedCodes = <int>[2, 5, 6, 206, 208, 289, 308, 391];
      for (final code in rejectedCodes) {
        final result = DouyuMessageSender.mapChatRes({'res': '$code'});
        expect(result.status, LiveSendDanmakuStatus.rejected, reason: 'res=$code');
        expect(result.errorCode, code);
      }

      final limited = DouyuMessageSender.mapChatRes({'res': '290', 'cd': '8'});
      expect(limited.status, LiveSendDanmakuStatus.rateLimited);
      expect(limited.errorCode, 290);
      expect(limited.cooldownMs, 8000);

      final unknown = DouyuMessageSender.mapChatRes({'res': '9999'});
      expect(unknown.status, LiveSendDanmakuStatus.failed);
      expect(unknown.errorCode, 9999);
      expect(unknown.message, contains('9999'));

      final missing = DouyuMessageSender.mapChatRes({});
      expect(missing.status, LiveSendDanmakuStatus.failed);
    });
  });

  group('DouyuSite 弹幕能力与 setSiteAttrs', () {
    test('声明支持发弹幕且最大字数为 50，清空凭证后返回 needLogin', () async {
      final site = DouyuSite();
      expect(site.supportsSendDanmaku, isTrue);
      expect(site.maxDanmakuLength, 50);

      await site.setSiteAttrs(jsonEncode({
        'cookie': 'acf_uid=123; acf_did=$validDid; acf_username=u1; acf_dmjwt_token=jwt',
        'dy_did': validDid,
        'LTP0': 'ltp_val',
      }));

      // 传入空串时正确清空内部凭证
      await site.setSiteAttrs(jsonEncode({
        'cookie': '',
        'dy_did': '',
        'LTP0': '',
      }));

      final res = await site.sendDanmaku(
        detail: _detailOf(),
        message: '你好斗鱼',
      );
      expect(res.status, LiveSendDanmakuStatus.needLogin);
      expect(res.message, '请先登录斗鱼账号');
    });
  });

  group('DouyuUtils.parseMemberInfo 登录态解析', () {
    test('有效登录态正确提取 uid、nickname 与 avatar', () {
      final member = DouyuUtils.parseMemberInfo(<String, dynamic>{
        'error': 0,
        'msg': <String, dynamic>{
          'uid': 12345678,
          'info': <String, dynamic>{
            'nickname': '斗鱼测试号',
            'nn': '备用昵称',
            'avatar': 'https://apic.douyucdn.cn/upload/avatar_big.jpg',
            'avatar_mid': 'https://apic.douyucdn.cn/upload/avatar_mid.jpg',
          },
        },
      });

      expect(member, <String, String>{
        'uid': '12345678',
        'nickname': '斗鱼测试号',
        'avatar': 'https://apic.douyucdn.cn/upload/avatar_big.jpg',
      });
    });

    test('nickname 与 avatar 缺失时自动回退至 nn 与 avatar_mid', () {
      final member = DouyuUtils.parseMemberInfo(<String, dynamic>{
        'error': 0,
        'msg': <String, dynamic>{
          'uid': '98765',
          'info': <String, dynamic>{
            'nickname': '',
            'nn': '回退昵称',
            'avatar_mid': 'https://apic.douyucdn.cn/upload/fallback_mid.jpg',
          },
        },
      });

      expect(member, <String, String>{
        'uid': '98765',
        'nickname': '回退昵称',
        'avatar': 'https://apic.douyucdn.cn/upload/fallback_mid.jpg',
      });
    });

    test('匿名态 error=1 或异常 payload 返回 null', () {
      // 匿名态返回 error 非 0
      expect(
        DouyuUtils.parseMemberInfo(<String, dynamic>{
          'error': 1,
          'msg': <String, dynamic>{'uid': 123},
        }),
        isNull,
      );

      // 非 Map 或缺少 msg
      expect(DouyuUtils.parseMemberInfo(null), isNull);
      expect(DouyuUtils.parseMemberInfo('invalid'), isNull);
      expect(DouyuUtils.parseMemberInfo(<String, dynamic>{'error': 0}), isNull);

      // uid 非正整数
      expect(
        DouyuUtils.parseMemberInfo(<String, dynamic>{
          'error': 0,
          'msg': <String, dynamic>{'uid': 0},
        }),
        isNull,
      );
      expect(
        DouyuUtils.parseMemberInfo(<String, dynamic>{
          'error': 0,
          'msg': <String, dynamic>{'uid': -10},
        }),
        isNull,
      );
      expect(
        DouyuUtils.parseMemberInfo(<String, dynamic>{
          'error': 0,
          'msg': <String, dynamic>{'uid': 'abc'},
        }),
        isNull,
      );
    });
  });

  group('DouyuUtils.mergeCookies Cookie 合并', () {
    test('保留旧键、覆盖同名非空新键并忽略空片段与非法片段', () {
      const base =
          'dy_did=$validDid; acf_uid=100; acf_dmjwt_token=jwt_old; acf_username=old_user; ; invalid_part';
      const override =
          ' ; acf_uid=200; acf_dmjwt_token=; acf_auth=new_auth; =no_key;  ';

      final merged = DouyuUtils.mergeCookies(base, override);

      // 同名非空键被覆盖，空值不冲掉旧键，原有关键字段被完整保留
      expect(
        merged,
        'dy_did=$validDid; acf_uid=200; acf_dmjwt_token=jwt_old; acf_username=old_user; acf_auth=new_auth',
      );
    });

    test('任一侧为空串时安全返回另一侧的有效字段', () {
      expect(
        DouyuUtils.mergeCookies('', ' ; acf_uid=123; acf_stk=abc; '),
        'acf_uid=123; acf_stk=abc',
      );
      expect(
        DouyuUtils.mergeCookies('dy_did=$validDid; ', ''),
        'dy_did=$validDid',
      );
    });
  });
}
