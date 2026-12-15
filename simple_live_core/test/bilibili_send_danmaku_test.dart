import 'dart:convert';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

/// 构造用于弹幕发送单测的最小房间详情对象
LiveRoomDetail _detailOf({String roomId = '123456'}) {
  return LiveRoomDetail(
    roomId: roomId,
    title: '测试直播间',
    cover: '',
    userName: 'tester',
    userAvatar: '',
    online: 0,
    status: true,
    url: 'https://live.bilibili.com/$roomId',
  );
}

void main() {
  group('BiliBiliSite.extractCookieValue', () {
    test('正常提取字段并忽略多余空白与值内等号', () {
      const rawCookie =
          ' DedeUserID=10086 ; SESSDATA=abc%2Cdef== ; bili_jct=csrf_token_01 ';

      expect(BiliBiliSite.extractCookieValue(rawCookie, 'SESSDATA'), 'abc%2Cdef==');
      expect(BiliBiliSite.extractCookieValue(rawCookie, 'bili_jct'), 'csrf_token_01');
      expect(BiliBiliSite.extractCookieValue(rawCookie, 'DedeUserID'), '10086');
    });

    test('精确匹配键名，避免前缀包含或空值误判', () {
      const rawCookie = 'my_bili_jct=wrong; bili_jct=; SESSDATA=valid_sess';

      expect(BiliBiliSite.extractCookieValue(rawCookie, 'bili_jct'), '');
      expect(BiliBiliSite.extractCookieValue(rawCookie, 'SESSDATA'), 'valid_sess');
      expect(BiliBiliSite.extractCookieValue('', 'SESSDATA'), '');
      expect(BiliBiliSite.extractCookieValue(rawCookie, ''), '');
    });
  });

  group('BiliBiliSite.parseSendDanmakuResponse', () {
    test('code == 0 且无静默拦截提示时判定发送成功', () {
      final result = BiliBiliSite.parseSendDanmakuResponse({
        'code': 0,
        'message': '',
        'msg': '',
        'data': <String, dynamic>{},
      });

      expect(result.status, LiveSendDanmakuStatus.success);
      expect(result.isSuccess, isTrue);
      expect(result.cooldownMs, 1500);
    });

    test('非 Map 或缺失 code 时返回 failed', () {
      expect(
        BiliBiliSite.parseSendDanmakuResponse('invalid').status,
        LiveSendDanmakuStatus.failed,
      );
      expect(
        BiliBiliSite.parseSendDanmakuResponse(<String, dynamic>{}).status,
        LiveSendDanmakuStatus.failed,
      );
    });

    test('错误码 -101 / -111 映射为 needLogin', () {
      final notLogin = BiliBiliSite.parseSendDanmakuResponse({
        'code': -101,
        'message': '账号未登录',
      });
      final csrfFailed = BiliBiliSite.parseSendDanmakuResponse({
        'code': -111,
        'message': 'csrf 校验失败',
      });

      expect(notLogin.status, LiveSendDanmakuStatus.needLogin);
      expect(notLogin.errorCode, -101);
      expect(csrfFailed.status, LiveSendDanmakuStatus.needLogin);
      expect(csrfFailed.errorCode, -111);
    });

    test('错误码 10031 映射为 rateLimited，1003212 映射为 rejected', () {
      final limited = BiliBiliSite.parseSendDanmakuResponse({
        'code': 10031,
        'message': '您发送弹幕的频率过快',
      });
      final tooLong = BiliBiliSite.parseSendDanmakuResponse({
        'code': 1003212,
        'message': '超出限制长度',
      });

      expect(limited.status, LiveSendDanmakuStatus.rateLimited);
      expect(limited.errorCode, 10031);
      expect(limited.cooldownMs, 3000);

      expect(tooLong.status, LiveSendDanmakuStatus.rejected);
      expect(tooLong.errorCode, 1003212);
    });

    test('其他非 0 错误码优先展示 message 或 msg', () {
      final byMessage = BiliBiliSite.parseSendDanmakuResponse({
        'code': 10030,
        'message': '您已被禁言',
        'msg': 'fallback',
      });
      final byMsg = BiliBiliSite.parseSendDanmakuResponse({
        'code': 10030,
        'message': '',
        'msg': '发言等级不足',
      });

      expect(byMessage.status, LiveSendDanmakuStatus.rejected);
      expect(byMessage.message, '您已被禁言');
      expect(byMessage.errorCode, 10030);

      expect(byMsg.status, LiveSendDanmakuStatus.rejected);
      expect(byMsg.message, '发言等级不足');
      expect(byMsg.errorCode, 10030);
    });

    test('code == 0 时的静默频率拦截（msg in 1s / f）', () {
      final inOneSec = BiliBiliSite.parseSendDanmakuResponse({
        'code': 0,
        'message': 'msg in 1s',
        'msg': 'msg in 1s',
      });
      final flagF = BiliBiliSite.parseSendDanmakuResponse({
        'code': 0,
        'message': '',
        'msg': 'f',
      });

      expect(inOneSec.status, LiveSendDanmakuStatus.rateLimited);
      expect(inOneSec.errorCode, 0);
      expect(inOneSec.cooldownMs, 2000);

      expect(flagF.status, LiveSendDanmakuStatus.rateLimited);
      expect(flagF.errorCode, 0);
      expect(flagF.cooldownMs, 2000);
    });

    test('code == 0 时的静默内容拦截（k / msg repeat / max limit exceeded / 其他）', () {
      final blockedWord = BiliBiliSite.parseSendDanmakuResponse({
        'code': 0,
        'message': 'k',
      });
      final repeat = BiliBiliSite.parseSendDanmakuResponse({
        'code': 0,
        'msg': 'msg repeat',
      });
      final maxLimit = BiliBiliSite.parseSendDanmakuResponse({
        'code': 0,
        'message': 'max limit exceeded',
      });
      final other = BiliBiliSite.parseSendDanmakuResponse({
        'code': 0,
        'message': 'fire',
      });

      expect(blockedWord.status, LiveSendDanmakuStatus.rejected);
      expect(blockedWord.message, contains('屏蔽词'));

      expect(repeat.status, LiveSendDanmakuStatus.rejected);
      expect(repeat.message, contains('重复'));

      expect(maxLimit.status, LiveSendDanmakuStatus.rejected);
      expect(maxLimit.message, contains('上限'));

      expect(other.status, LiveSendDanmakuStatus.rejected);
      expect(other.message, contains('fire'));
    });
  });

  group('BiliBiliSite.sendDanmaku 前置校验与站点状态', () {
    test('声明支持发送弹幕且最大字数为 40', () {
      final site = BiliBiliSite();

      expect(site.supportsSendDanmaku, isTrue);
      expect(site.maxDanmakuLength, 40);
    });

    test('空房间号、空消息、含控制字符、超长消息直接返回 rejected', () async {
      final site = BiliBiliSite()
        ..cookie = 'SESSDATA=valid_sess; bili_jct=valid_csrf';

      final emptyRoom = await site.sendDanmaku(
        detail: _detailOf(roomId: '   '),
        message: '你好',
      );
      final emptyMsg = await site.sendDanmaku(
        detail: _detailOf(),
        message: '   ',
      );
      final controlCharMsg = await site.sendDanmaku(
        detail: _detailOf(),
        message: '第一行\n第二行',
      );
      final tooLongMsg = await site.sendDanmaku(
        detail: _detailOf(),
        message: '弹' * 41,
      );

      expect(emptyRoom.status, LiveSendDanmakuStatus.rejected);
      expect(emptyMsg.status, LiveSendDanmakuStatus.rejected);
      expect(controlCharMsg.status, LiveSendDanmakuStatus.rejected);
      expect(tooLongMsg.status, LiveSendDanmakuStatus.rejected);
      expect(tooLongMsg.message, contains('40'));
    });

    test('未登录或缺少 bili_jct 返回 needLogin', () async {
      final site = BiliBiliSite();

      // 未设置 cookie
      final notLogin = await site.sendDanmaku(
        detail: _detailOf(),
        message: '测试弹幕',
      );
      expect(notLogin.status, LiveSendDanmakuStatus.needLogin);
      expect(notLogin.message, '请先登录哔哩哔哩账号');

      // 有 SESSDATA 但缺 bili_jct
      site.cookie = 'SESSDATA=only_sessdata';
      final missingCsrf = await site.sendDanmaku(
        detail: _detailOf(),
        message: '测试弹幕',
      );
      expect(missingCsrf.status, LiveSendDanmakuStatus.needLogin);
      expect(missingCsrf.message, contains('bili_jct'));
    });

    test('setSiteAttrs 清空 cookie 时同步重置 userId', () {
      final site = BiliBiliSite()
        ..cookie = 'SESSDATA=abc; bili_jct=xyz'
        ..userId = 123456;

      // 更新非空 cookie 时保留现有 userId
      site.setSiteAttrs(jsonEncode({'cookie': 'SESSDATA=new; bili_jct=new'}));
      expect(site.cookie, 'SESSDATA=new; bili_jct=new');
      expect(site.userId, 123456);

      // 退出登录传入空 cookie 时重置 userId 为 0
      site.setSiteAttrs(jsonEncode({'cookie': ''}));
      expect(site.cookie, '');
      expect(site.userId, 0);
    });
  });
}
