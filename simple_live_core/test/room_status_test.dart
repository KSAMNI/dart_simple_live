import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

void main() {
  group('LiveRoomStatus', () {
    test('fromDetail maps fields and clears cover when offline', () {
      final onlineDetail = LiveRoomDetail(
        roomId: '10086',
        title: '直播标题',
        cover: 'https://example.com/cover.jpg',
        userName: '主播A',
        userAvatar: 'https://example.com/avatar.jpg',
        online: 12345,
        status: true,
        url: 'https://example.com/10086',
        categoryId: '99',
        categoryName: '无畏契约',
      );

      final onlineStatus = LiveRoomStatus.fromDetail(
        onlineDetail,
        requestedRoomId: '666',
      );
      expect(onlineStatus.roomId, '666');
      expect(onlineStatus.realRoomId, '10086');
      expect(onlineStatus.status, isTrue);
      expect(onlineStatus.cover, 'https://example.com/cover.jpg');
      expect(onlineStatus.online, 12345);
      expect(onlineStatus.categoryId, '99');
      expect(onlineStatus.categoryName, '无畏契约');

      final offlineStatus = LiveRoomStatus.fromDetail(
        onlineDetail.copyWith(status: false),
      );
      expect(offlineStatus.status, isFalse);
      expect(offlineStatus.cover, isEmpty);
    });
  });

  group('BiliBiliSite.parseBatchRoomBaseInfo', () {
    test('matches both real room_id and short_id and falls back to keyframe', () {
      final response = {
        'code': 0,
        'data': {
          'by_room_ids': {
            '21452505': {
              'room_id': 21452505,
              'short_id': 6,
              'title': '短号开播间',
              'live_status': 1,
              'cover': '',
              'keyframe': 'https://i0.hdslb.com/keyframe.jpg',
              'online': 5200,
              'area_id': 86,
              'area_name': '英雄联盟',
            },
            '998877': {
              'room_id': 998877,
              'short_id': 0,
              'title': '离线房间',
              'live_status': 0,
              'cover': 'https://i0.hdslb.com/offline.jpg',
              'online': 0,
              'area_id': 100,
              'area_name': '单机',
            },
          },
        },
      };

      final parsed = BiliBiliSite.parseBatchRoomBaseInfo(
        response,
        ['6', '998877', '404040'],
      );

      expect(parsed.keys, containsAll(['6', '998877']));
      expect(parsed.containsKey('404040'), isFalse);

      final shortRoom = parsed['6']!;
      expect(shortRoom.roomId, '6');
      expect(shortRoom.realRoomId, '21452505');
      expect(shortRoom.status, isTrue);
      expect(shortRoom.title, '短号开播间');
      expect(shortRoom.cover, 'https://i0.hdslb.com/keyframe.jpg');
      expect(shortRoom.online, 5200);
      expect(shortRoom.categoryId, '86');
      expect(shortRoom.categoryName, '英雄联盟');

      final offlineRoom = parsed['998877']!;
      expect(offlineRoom.status, isFalse);
      expect(offlineRoom.cover, isEmpty);
    });

    test('returns empty map when api code is non-zero', () {
      final parsed = BiliBiliSite.parseBatchRoomBaseInfo(
        {'code': -412, 'data': null},
        ['6'],
      );
      expect(parsed, isEmpty);
    });
  });

  group('TwitchSite.parseBatchStreamMetadata', () {
    test('parses live and offline entries and skips missing users', () {
      final response = [
        {
          'data': {
            'user': {
              'id': '1',
              'primaryColorHex': '',
              'isPartner': true,
              'profileImageURL': 'https://static-cdn.jtvnw.net/live.png',
              'channel': {'id': '1', '__typename': 'Channel'},
              'lastBroadcast': {
                'id': 'b1',
                'title': 'Ranked Grind',
                '__typename': 'Broadcast',
              },
              'stream': {
                'id': 's1',
                'viewersCount': 8888,
                'type': 'live',
                'game': {
                  'id': '516575',
                  'name': 'VALORANT',
                  '__typename': 'Game',
                },
                '__typename': 'Stream',
              },
              '__typename': 'User',
            },
          },
        },
        {
          'data': {
            'user': {
              'id': '2',
              'primaryColorHex': '',
              'isPartner': false,
              'profileImageURL': 'https://static-cdn.jtvnw.net/offline.png',
              'channel': {'id': '2', '__typename': 'Channel'},
              'lastBroadcast': {
                'id': 'b2',
                'title': 'Last Stream',
                '__typename': 'Broadcast',
              },
              'stream': null,
              '__typename': 'User',
            },
          },
        },
        {
          'data': {
            'user': null,
          },
        },
      ];

      final parsed = TwitchSite.parseBatchStreamMetadata(
        response,
        ['shroud', 'offline_user', 'deleted_user'],
      );

      expect(parsed.keys, containsAll(['shroud', 'offline_user']));
      expect(parsed.containsKey('deleted_user'), isFalse);

      expect(parsed['shroud']!.status, isTrue);
      expect(parsed['shroud']!.online, 8888);
      expect(parsed['shroud']!.title, 'Ranked Grind');
      expect(parsed['shroud']!.categoryId, '516575');
      expect(parsed['shroud']!.categoryName, 'VALORANT');

      expect(parsed['offline_user']!.status, isFalse);
      expect(parsed['offline_user']!.online, 0);
      expect(parsed['offline_user']!.cover, isEmpty);
    });
  });

  group('HuyaSite.parseRoomStatusFromHtml', () {
    test('parses live status and metadata without requiring stream urls', () {
      const html = '''
        <script>
          var TT_ROOM_DATA = {"state":"ON","isReplay":false};
          var hyPlayerConfig = {
            stream: {"data":[{"gameLiveInfo":{"introduction":"虎牙直播间","screenshot":"https://huya.com/pic.jpg","totalCount":4321,"gid":1,"gameFullName":"英雄联盟"}}]}
          };
        </script>
      ''';

      final status = HuyaSite.parseRoomStatusFromHtml('660000', html);
      expect(status.roomId, '660000');
      expect(status.status, isTrue);
      expect(status.title, '虎牙直播间');
      expect(status.cover, 'https://huya.com/pic.jpg');
      expect(status.online, 4321);
      expect(status.categoryId, '1');
      expect(status.categoryName, '英雄联盟');
    });

    test('treats replay room as offline', () {
      const html = 'var TT_ROOM_DATA = {"state":"ON","isReplay":true};';
      final status = HuyaSite.parseRoomStatusFromHtml('660000', html);
      expect(status.status, isFalse);
      expect(status.cover, isEmpty);
    });
  });

  group('Site batch capability flags', () {
    test('reports expected supportsBatchRoomStatus values', () {
      expect(BiliBiliSite().supportsBatchRoomStatus, isTrue);
      expect(TwitchSite().supportsBatchRoomStatus, isTrue);
      expect(DouyuSite().supportsBatchRoomStatus, isFalse);
      expect(HuyaSite().supportsBatchRoomStatus, isFalse);
      expect(DouyinSite().supportsBatchRoomStatus, isFalse);
    });
  });
}
