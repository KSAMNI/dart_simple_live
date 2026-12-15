import 'dart:convert';
import 'dart:math';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/platforms/twitch/twitch_danmaku.dart';
import 'package:simple_live_core/src/platforms/twitch/twitch_models.dart';

class TwitchSite implements LiveSite {
  @override
  String id = 'twitch';

  @override
  String name = 'Twitch';

  final _playUrlList = <String>[];

  static const defaultUa =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36";
  static const gplApiUrl = "https://gql.twitch.tv/gql";

  static const baseUrl = "https://www.twitch.tv";

  Map<String, String> headers = {
    'user-agent': defaultUa,
    'accept-language': 'en-US,en;q=0.9',
    'accept': 'application/vnd.twitchtv.v5+json',
    'accept-encoding': 'gzip, deflate',
    'client-id': 'kimne78kx3ncx6brgo4mv6wki5h1ko',
  };

  final playSessionIds = ["bdd22331a986c7f1073628f2fc5b19da", "064bc3ff1722b6f53b0b5b8c01e46ca5"];

  /// 播放器（mpv/ffmpeg）拉取分片只需要这几个头。
  /// GQL 用的 client-id / accept 对 CDN 无用，accept-encoding 交给播放器自己协商。
  Map<String, String> get playHeaders => {
        'user-agent': defaultUa,
        'accept-language': 'en-US,en;q=0.9',
        'referer': '$baseUrl/',
      };

  Map<String, String> _buildRequestHeaders() {
    return {
      ...headers,
      'device-id': getDeviceId(),
    };
  }

  void getRequestHeaders() {
    headers['device-id'] = getDeviceId();
    // no token
    // no cookie
  }

  // 生成设备id
  String getDeviceId() {
    final random = Random();
    final deviceId = 1000000000000000 + random.nextInt(1 << 32);
    return deviceId.toString();
  }

  String buildPersistedRequest(String operationName, String sha265Hash, Map<String, dynamic> variables) {
    final variablesJson = jsonEncode(variables);
    final query = '''
     {
       "operationName": "$operationName",
       "extensions": {
         "persistedQuery": {
           "version": 1,
           "sha256Hash": "$sha265Hash"
         }
       },
       "variables": $variablesJson
     }
     ''';
    return query.trim();
  }

  @override
  Future<List<LiveCategory>> getCategories() {
    //尚不支持
    return Future.value([]);
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) {
    //尚不支持
    return Future.value(LiveCategoryResult(hasMore: false, items: []));
  }

  @override
  LiveDanmaku getDanmaku() => TwitchDanmaku();

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    var status = await getRoomStatus(roomId: roomId);
    return status.status;
  }

  @override
  bool get supportsBatchRoomStatus => true;

  @override
  Future<LiveRoomStatus> getRoomStatus({
    required String roomId,
    Duration? timeout,
  }) async {
    final result = await getRoomsStatus(roomIds: [roomId], timeout: timeout);
    final status = result[roomId];
    if (status == null) {
      throw Exception('Could not find Twitch user: $roomId');
    }
    return status;
  }

  @override
  Future<Map<String, LiveRoomStatus>> getRoomsStatus({
    required List<String> roomIds,
    Duration? timeout,
  }) async {
    if (roomIds.isEmpty) {
      return <String, LiveRoomStatus>{};
    }
    final queries = roomIds
        .map(
          (roomId) => buildPersistedRequest(
            "StreamMetadata",
            "b57f9b910f8cd1a4659d894fe7550ccc81ec9052c01e438b290fd66a040b9b93",
            {
              "channelLogin": roomId,
              "includeIsDJ": true,
            },
          ),
        )
        .toList();
    final requestQuery = "[${queries.join(',')}]";
    final response = await HttpClient.instance.postJson(
      gplApiUrl,
      header: _buildRequestHeaders(),
      data: requestQuery,
      timeout: timeout,
    );
    return parseBatchStreamMetadata(response, roomIds);
  }

  /// 解析 Twitch StreamMetadata 批量 GraphQL 响应
  static Map<String, LiveRoomStatus> parseBatchStreamMetadata(
    dynamic response,
    List<String> roomIds,
  ) {
    final matched = <String, LiveRoomStatus>{};
    if (response is! List) {
      return matched;
    }
    final count = min(response.length, roomIds.length);
    for (var i = 0; i < count; i++) {
      final item = response[i];
      if (item is! Map) {
        continue;
      }
      try {
        final parsed = TwitchResponse.fromJson(Map<String, dynamic>.from(item));
        final user = parsed.data.user;
        if (user == null) {
          continue;
        }
        final bool online = switch (user.stream) {
          Stream stream when stream.streamType == 'live' => true,
          _ => false,
        };
        final roomId = roomIds[i];
        matched[roomId] = LiveRoomStatus(
          roomId: roomId,
          realRoomId: roomId,
          status: online,
          title: user.lastBroadcast?.title ?? "",
          cover: online ? user.profileImageUrl : "",
          online: online ? (user.stream?.viewersCount ?? 0) : 0,
          categoryId: user.stream?.game?.id,
          categoryName: user.stream?.game?.name,
        );
      } catch (e) {
        CoreLog.error('Parse Twitch batch status failed for ${roomIds[i]}: $e');
      }
    }
    return matched;
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async {
    List<LivePlayQuality> qualities = <LivePlayQuality>[];
    var liveGpl = buildPersistedRequest(
      "PlaybackAccessToken",
      "ed230aa1e33e07eebb8928504583da78a5173989fadfb1ac94be06a04f3cdbe9",
      {
        "isLive": true,
        "login": detail.roomId,
        "isVod": false,
        "vodID": "",
        "playerType": "site",
        "isClip": false,
        "clipID": "",
        "platform": "site"
      },
    );
    var response = await HttpClient.instance.postJson(
      gplApiUrl,
      header: headers,
      data: liveGpl,
    );
    var token = response['data']['streamPlaybackAccessToken']['value'];
    var sign = response['data']['streamPlaybackAccessToken']['signature'];
    var liveStatus = detail.status;
    if (liveStatus) {
      // 随机选择一个sessionId
      var random = Random();
      var playSessionId = playSessionIds[random.nextInt(playSessionIds.length)];
      // p 需要 epoch 秒；之前取的是「分钟内的秒数」(0-59)
      var epochSecondsStr = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
      var params = {
        "acmb": "e30=",
        "allow_source": "true",
        "cdm": "wv",
        "fast_bread": "true",
        "p": epochSecondsStr,
        "platform": "web",
        "play_session_id": playSessionId,
        "player_backend": "mediaplayer",
        "player_version": "1.28.0-rc.1",
        "playlist_include_framerate": "true",
        "reassignments_supported": "true",
        "sig": sign,
        "token": token,
        "transcode_mode": "cbr_v1"
      };
      var m3u8Url = "https://usher.ttvnw.net/api/channel/hls/${detail.roomId}.m3u8";
      var content = await HttpClient.instance.getText(
        m3u8Url,
        queryParameters: params,
        header: headers,
      );
      // 这里需要一个 m3u8解析器
      _playUrlList.clear(); // 重置
      final lines = content.split("\n");

      for (var i in lines) {
        if (i.startsWith("https://")) {
          _playUrlList.add(i.trim());
        }
      }

      if (_playUrlList.isEmpty) {
        for (final i in lines) {
          if (i.trim().endsWith('m3u8')) {
            _playUrlList.add(i.trim());
          }
        }
      }
      // 匹配带宽信息
      final bandwidthPattern = RegExp(r'BANDWIDTH=(\d+)');
      final bandwidthList = bandwidthPattern.allMatches(content).map((match) => match.group(1)!).toList();
      // 映射
      final urlToBandwidth = <String, int>{};
      for (int i = 0; i < _playUrlList.length; i++) {
        final bandwidth = i < bandwidthList.length ? int.parse(bandwidthList[i]) : 0;
        urlToBandwidth[_playUrlList[i]] = bandwidth;
      }
      _playUrlList.sort((a, b) => urlToBandwidth[b]!.compareTo(urlToBandwidth[a]!));

      qualities = _playUrlList.map((url) {
        final bandwidth = urlToBandwidth[url] ?? 0;
        return LivePlayQuality(
          quality: _getQualityName(bandwidth),
          data: url, // 这里data直接存储播放URL
          sort: bandwidth,
        );
      }).toList();
    }
    return qualities;
  }

  // twitch的清晰度转换
  String _getQualityName(int bandwidth) {
    if (bandwidth > 5000000) return '1080P';
    if (bandwidth > 2500000) return '720P';
    if (bandwidth > 1000000) return '480P';
    if (bandwidth > 500000) return '360P';
    return '自动';
  }

  @override
  Future<LivePlayUrl> getPlayUrls({
    required LiveRoomDetail detail,
    required LivePlayQuality quality,
  }) async {
    return LivePlayUrl(
      urls: [quality.data],
      headers: playHeaders,
    );
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) {
    throw UnimplementedError();
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    var roomInfo = await _getRoomInfo(roomId);
    var channelShell = roomInfo.first;
    var streamMetaData = roomInfo[1];

    final userOrError = channelShell.data.userOrError;
    if (userOrError == null) {
      final error = channelShell.data.userOrError;
      if (error?.typename == 'UserNotFoundError') {
        CoreLog.e('User not found: ${error?.displayName}', StackTrace.empty);
        throw Exception('Could not find user_or_error');
      }
    }
    var user = streamMetaData.data.user;
    if (user == null) {
      CoreLog.e('User not found: ${userOrError?.displayName}', StackTrace.empty);
      throw Exception('Could not find user');
    }
    bool online = switch (user.stream) {
      Stream stream when stream.streamType == 'live' => true,
      _ => false,
    };
    var title = user.lastBroadcast?.title ?? "null";
    return LiveRoomDetail(
        roomId: roomId,
        title: title,
        cover: user.profileImageUrl,
        userName: userOrError!.displayName,
        userAvatar: user.profileImageUrl,
        online: online ? user.stream!.viewersCount : 0,
        status: online,
        url: "$baseUrl/$roomId",
        introduction: "",
        notice: "",
        danmakuData: roomId,
        data: null,
        categoryId: user.stream?.game?.id,
        categoryName: user.stream?.game?.name);
  }

  Future<List<TwitchResponse>> _getRoomInfo(String roomId) async {
    var queries = [
      buildPersistedRequest(
        "ChannelShell",
        "fea4573a7bf2644f5b3f2cbbdcbee0d17312e48d2e55f080589d053aad353f11",
        {
          "login": roomId,
        },
      ),
      buildPersistedRequest(
        "StreamMetadata",
        "b57f9b910f8cd1a4659d894fe7550ccc81ec9052c01e438b290fd66a040b9b93",
        {
          "channelLogin": roomId,
          "includeIsDJ": true,
        },
      )
    ];
    String requestQuery = "[${queries.map((q) => q.toString()).join(',')}]";
    CoreLog.i("twitch-queries:$requestQuery");
    var response = await HttpClient.instance.postJson(
      gplApiUrl,
      header: _buildRequestHeaders(),
      data: requestQuery,
    );
    CoreLog.d("twitch-response:$response");

    final List<dynamic> decoded = response;
    final responses = decoded.map((item) => TwitchResponse.fromJson(item as Map<String, dynamic>)).toList();
    if (responses.length < 2) {
      CoreLog.error('Invalid response from Twitch API');
    }
    return responses;
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({required String roomId}) {
    //尚不支持
    return Future.value([]);
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) {
    throw Exception("twitch暂不支持搜索主播");
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) {
    throw Exception("twitch暂不支持搜索房间");
  }

  @override
  Future<void> setSiteAttrs(String data) {
    // TODO: implement setSiteAttrs
    throw UnimplementedError();
  }

  @override
  Future<AccountInfo> getAccountInfo({required String credential}) {
    // TODO: implement getAccountInfo
    throw UnimplementedError();
  }

  @override
  Future<QRCode> getQRCode() {
    // TODO: implement getQRCode
    throw UnimplementedError();
  }

  @override
  Future<QRPollResult> getQRPollResult({required String qrcodeKey}) {
    // TODO: implement getQRPollResult
    throw UnimplementedError();
  }

  @override
  bool get supportsSendDanmaku => false;

  @override
  int get maxDanmakuLength => 50;

  @override
  Future<LiveSendDanmakuResult> sendDanmaku({
    required LiveRoomDetail detail,
    required String message,
  }) {
    return Future.value(
      LiveSendDanmakuResult.unsupported(message: 'Twitch 暂不支持发送弹幕'),
    );
  }
}
