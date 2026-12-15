import 'dart:convert';
import 'dart:math';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/convert_helper.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/platforms/douyin/douyin_utils.dart';
import 'douyin_message_sender.dart';
import 'douyin_request_params.dart';
import 'douyin_ticket_signer.dart';

class DouyinSite implements LiveSite {
  @override
  String id = "douyin";

  @override
  String name = "抖音直播";

  @override
  LiveDanmaku getDanmaku() => DouyinDanmaku();

  bool hlsFirst = false;

  // 登录 Cookie 与 Web 登录提取的弹幕发送签名凭证
  String _cookie = '';
  DouyinSigningMaterial? _signingMaterial;
  String _userAgent = '';

  /// 是否已缓存有效的抖音发送签名凭证
  bool get hasSigningMaterial => _signingMaterial != null;

  /// 当前绑定的浏览器 User-Agent（未配置时为空串）
  String get userAgent => _userAgent;

  // 自动获取的 ttwid 缓存（防止每次查询重复 HEAD 请求）
  String _cachedTtwid = '';
  Future<String>? _ttwidFuture;

  // 19 位一次性 roomId -> 固定 webRid 内存缓存
  final Map<String, String> _webRidCache = {};

  static const String kDefaultReferer = "https://live.douyin.com";

  static const String kDefaultAuthority = "live.douyin.com";

  Map<String, dynamic> headers = {
    "Authority": kDefaultAuthority,
    "Referer": kDefaultReferer,
    "User-Agent": DouyinRequestParams.kDefaultUserAgent,
  };

  Map<String, dynamic> _baseHeaders() => {
        "Authority": kDefaultAuthority,
        "Referer": kDefaultReferer,
        "User-Agent": DouyinRequestParams.kDefaultUserAgent,
      };

  Future<String> _ensureTtwid({Duration? timeout}) async {
    if (_cachedTtwid.isNotEmpty) {
      return _cachedTtwid;
    }
    _ttwidFuture ??= _fetchTtwid(timeout: timeout).whenComplete(() {
      _ttwidFuture = null;
    });
    return await _ttwidFuture!;
  }

  Future<String> _fetchTtwid({Duration? timeout}) async {
    try {
      var head = await HttpClient.instance.head(
        "https://live.douyin.com",
        header: _baseHeaders(),
        timeout: timeout,
      );
      head.headers["set-cookie"]?.forEach((element) {
        var cookie = element.split(";")[0];
        if (cookie.contains("ttwid")) {
          _cachedTtwid = cookie;
        }
      });
    } catch (e) {
      CoreLog.error(e);
    }
    return _cachedTtwid;
  }

  Future<Map<String, dynamic>> getRequestHeaders({Duration? timeout}) async {
    final reqHeaders = _baseHeaders();
    try {
      if (_cookie.isNotEmpty && _cookie.contains('ttwid')) {
        reqHeaders['cookie'] = _cookie;
        headers['cookie'] = _cookie;
        return reqHeaders;
      }
      final ttwid = await _ensureTtwid(timeout: timeout);
      if (ttwid.isNotEmpty) {
        final newCookie = _cookie.isNotEmpty ? '$ttwid; $_cookie' : ttwid;
        reqHeaders['cookie'] = newCookie;
        headers['cookie'] = newCookie;
      } else if (_cookie.isNotEmpty) {
        reqHeaders['cookie'] = _cookie;
      }
      return reqHeaders;
    } catch (e) {
      CoreLog.error(e);
      return reqHeaders;
    }
  }

  @override
  Future<List<LiveCategory>> getCategories() async {
    List<LiveCategory> categories = [];
    var result = await HttpClient.instance.getText(
      "https://live.douyin.com/",
      queryParameters: {},
      header: await getRequestHeaders(),
    );

    var renderData = RegExp(r'\{\\"pathname\\":\\"\/\\",\\"categoryData.*?\],').firstMatch(result)?.group(0) ?? "";
    var renderDataJson =
        json.decode(renderData.trim().replaceAll('\\"', '"').replaceAll(r"\\", r"\").replaceAll('],', ""));

    for (var item in renderDataJson["categoryData"]) {
      List<LiveSubCategory> subs = [];
      var id = '${item["partition"]["id_str"]},${item["partition"]["type"]}';
      for (var subItem in item["sub_partition"]) {
        var subCategory = LiveSubCategory(
          id: '${subItem["partition"]["id_str"]},${subItem["partition"]["type"]}',
          name: asT<String?>(subItem["partition"]["title"]) ?? "",
          parentId: id,
          pic: "",
        );
        subs.add(subCategory);
      }

      var category = LiveCategory(
        children: subs,
        id: id,
        name: asT<String?>(item["partition"]["title"]) ?? "",
      );
      subs.insert(
          0,
          LiveSubCategory(
            id: category.id,
            name: category.name,
            parentId: category.id,
            pic: "",
          ));
      categories.add(category);
    }
    return categories;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) async {
    var ids = category.id.split(',');
    var partitionId = ids[0];
    var partitionType = ids[1];
    var queryParameters = {
      "aid": '6383',
      "app_name": "douyin_web",
      "live_id": '1',
      "device_platform": "web",
      "language": "zh-CN",
      "enter_from": "link_share",
      "cookie_enabled": "true",
      "screen_width": "1980",
      "screen_height": "1080",
      "browser_language": "zh-CN",
      "browser_platform": "Win32",
      "browser_name": "Edge",
      "browser_version": "125.0.0.0",
      "browser_online": "true",
      "count": '15',
      "offset": ((page - 1) * 15).toString(),
      "partition": partitionId,
      "partition_type": partitionType,
      "req_from": '2'
    };
    var categoryRoomUrl = "https://live.douyin.com/webcast/web/partition/detail/room/v2/";
    var targetUrl = DouyinUtils.buildRequestUrl(categoryRoomUrl, queryParameters);
    var result = await HttpClient.instance.getJson(
      targetUrl,
      header: await getRequestHeaders(),
    );

    var hasMore = (result["data"]["data"] as List).length >= 15;
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["data"]) {
      var roomItem = LiveRoomItem(
        roomId: item["web_rid"],
        title: item["room"]["title"].toString(),
        cover: item["room"]["cover"]["url_list"][0].toString(),
        userName: item["room"]["owner"]["nickname"].toString(),
        online: int.tryParse(item["room"]["room_view_stats"]["display_value"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://live.douyin.com/webcast/feed/",
      queryParameters: {
        "aid": "6383",
        "app_name": "douyin_web",
        "need_map": "1",
        "is_draw": "1",
        "inner_from_drawer": "0",
        "enter_source": "web_homepage_hot_web_live_card",
        "source_key": "web_homepage_hot_web_live_card"
      },
      header: await getRequestHeaders(),
    );

    var hasMore = (result["data"] as List).length >= 15;
    var items = <LiveRoomItem>[];
    for (var i in result["data"]) {
      var item = i['data'];
      var roomItem = LiveRoomItem(
        roomId: item["owner"]["web_rid"],
        title: item["title"].toString(),
        cover: item["cover"]["url_list"][0].toString(),
        userName: item["owner"]["nickname"].toString(),
        online: int.tryParse(item["room_view_stats"]["display_value"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    // 有两种roomId，一种是webRid，一种是roomId
    // roomId是一次性的，用户每次重新开播都会生成一个新的roomId
    // roomId一般长度为19位，例如：7376429659866598196
    // webRid是固定的，用户每次开播都是同一个webRid
    // webRid一般长度为11-12位，例如：416144012050
    // 这里简单进行判断，如果roomId长度小于15，则认为是webRid
    var webRid = await _resolveWebRid(roomId);
    return await getRoomDetailByWebRid(webRid);
  }

  Future<String> _resolveWebRid(String roomId, {Duration? timeout}) async {
    if (roomId.length <= 16) {
      return roomId;
    }
    final cached = _webRidCache[roomId];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }
    final webRid = await _getWebRid(roomId, timeout: timeout);
    if (webRid.isNotEmpty && webRid != roomId) {
      _webRidCache[roomId] = webRid;
    }
    return webRid;
  }

  /// 非webRid转webRid
  Future<String> _getWebRid(String roomId, {Duration? timeout}) async {
    var baseUrl = "https://webcast.amemv.com/douyin/webcast/reflow/";
    var response = await HttpClient.instance.getText(
      "$baseUrl$roomId",
      timeout: timeout,
    );
    final reg = RegExp(r'mysteryMan\\":1,\\\"webRid\\\":\\\"([^\\"]+)\\\",\\\"desensitizedNickname');
    var webRid = reg.firstMatch(response)?.group(1) ?? "";
    return webRid.isEmpty ? roomId : webRid;
  }

  @override
  bool get supportsBatchRoomStatus => false;

  @override
  Future<LiveRoomStatus> getRoomStatus({
    required String roomId,
    Duration? timeout,
  }) async {
    final webRid = await _resolveWebRid(roomId, timeout: timeout);
    try {
      final data = await _getRoomDataByApi(webRid, timeout: timeout);
      final roomData = data["data"][0];
      final roomStatus = (asT<int?>(roomData["status"]) ?? 0) == 2;
      return LiveRoomStatus(
        roomId: roomId,
        realRoomId: webRid,
        status: roomStatus,
        title: roomData["title"]?.toString() ?? "",
        cover: roomStatus ? (roomData["cover"]?["url_list"]?[0]?.toString() ?? "") : "",
        online: roomStatus ? (asT<int?>(roomData["room_view_stats"]?["display_value"]) ?? 0) : 0,
        categoryId: roomData["partition_id"]?.toString(),
        categoryName: roomData["partition_type_name"]?.toString(),
      );
    } catch (e) {
      CoreLog.error(e);
    }
    final state = await _getRoomDataByHtml(webRid, timeout: timeout);
    final room = state["roomStore"]["roomInfo"]["room"];
    final roomStatus = (asT<int?>(room["status"]) ?? 0) == 2;
    return LiveRoomStatus(
      roomId: roomId,
      realRoomId: webRid,
      status: roomStatus,
      title: room["title"]?.toString() ?? "",
      cover: roomStatus ? (room["cover"]?["url_list"]?[0]?.toString() ?? "") : "",
      online: roomStatus ? (asT<int?>(room["room_view_stats"]?["display_value"]) ?? 0) : 0,
      categoryId: room["partition_id"]?.toString(),
      categoryName: room["partition_type_name"]?.toString(),
    );
  }

  @override
  Future<Map<String, LiveRoomStatus>> getRoomsStatus({
    required List<String> roomIds,
    Duration? timeout,
  }) async {
    return <String, LiveRoomStatus>{};
  }

  /// 通过roomId获取直播间信息
  /// - [roomId] 直播间ID
  /// - 返回直播间信息
  Future<LiveRoomDetail> getRoomDetailByRoomId(String roomId) async {
    // 读取房间信息
    var roomData = await _getRoomDataByRoomId(roomId);

    // 通过房间信息获取WebRid
    var webRid = roomData["data"]["room"]["owner"]["web_rid"].toString();

    // 读取用户唯一ID，用于弹幕连接
    // 似乎这个参数不是必须的，先随机生成一个
    //var userUniqueId = await _getUserUniqueId(webRid);
    var userUniqueId = generateRandomNumber(12).toString();

    var room = roomData["data"]["room"];
    var owner = room["owner"];

    var status = asT<int?>(room["status"]) ?? 0;

    // roomId是一次性的，用户每次重新开播都会生成一个新的roomId
    // 所以如果roomId对应的直播间状态不是直播中，就通过webRid获取直播间信息
    if (status == 4) {
      var result = await getRoomDetailByWebRid(webRid);
      return result;
    }

    var roomStatus = status == 2;
    // 主要是为了获取cookie,用于弹幕websocket连接
    var headers = await getRequestHeaders();

    return LiveRoomDetail(
      roomId: webRid,
      title: room["title"].toString(),
      cover: roomStatus ? room["cover"]["url_list"][0].toString() : "",
      userName: owner["nickname"].toString(),
      userAvatar: owner["avatar_thumb"]["url_list"][0].toString(),
      online: roomStatus ? asT<int?>(room["room_view_stats"]["display_value"]) ?? 0 : 0,
      status: roomStatus,
      url: "https://live.douyin.com/$webRid",
      introduction: owner["signature"].toString(),
      notice: "",
      danmakuData: DouyinDanmakuArgs(
        webRid: webRid,
        roomId: roomId,
        userId: userUniqueId,
        cookie: headers["cookie"],
      ),
      data: room["stream_url"],
      // 抖音分类字段尚未实测确认，取不到则为 null（此时该房间不参与自动打标签）
      categoryId: room["partition_id"]?.toString(),
      categoryName: room["partition_type_name"]?.toString(),
    );
  }

  /// 通过WebRid获取直播间信息
  /// - [webRid] 直播间RID
  /// - 返回直播间信息
  Future<LiveRoomDetail> getRoomDetailByWebRid(String webRid) async {
    try {
      var result = await _getRoomDetailByWebRidApi(webRid);
      return result;
    } catch (e) {
      CoreLog.error(e);
    }
    return await _getRoomDetailByWebRidHtml(webRid);
  }

  /// 通过WebRid访问直播间API，从API中获取直播间信息
  /// - [webRid] 直播间RID
  /// - 返回直播间信息
  Future<LiveRoomDetail> _getRoomDetailByWebRidApi(String webRid) async {
    // 读取房间信息
    var data = await _getRoomDataByApi(webRid);
    var roomData = data["data"][0];
    var userData = data["user"];
    var roomId = roomData["id_str"].toString();

    // 读取用户唯一ID，用于弹幕连接
    // 似乎这个参数不是必须的，先随机生成一个
    //var userUniqueId = await _getUserUniqueId(webRid) ;
    var userUniqueId = generateRandomNumber(12).toString();

    var owner = roomData["owner"];

    var roomStatus = (asT<int?>(roomData["status"]) ?? 0) == 2;

    // 主要是为了获取cookie,用于弹幕websocket连接
    var headers = await getRequestHeaders();
    return LiveRoomDetail(
      roomId: webRid,
      title: roomData["title"].toString(),
      cover: roomStatus ? roomData["cover"]["url_list"][0].toString() : "",
      userName: roomStatus ? owner["nickname"].toString() : userData["nickname"].toString(),
      userAvatar: roomStatus
          ? owner["avatar_thumb"]["url_list"][0].toString()
          : userData["avatar_thumb"]["url_list"][0].toString(),
      online: roomStatus ? asT<int?>(roomData["room_view_stats"]["display_value"]) ?? 0 : 0,
      status: roomStatus,
      url: "https://live.douyin.com/$webRid",
      introduction: owner?["signature"]?.toString() ?? "",
      notice: "",
      danmakuData: DouyinDanmakuArgs(
        webRid: webRid,
        roomId: roomId,
        userId: userUniqueId,
        cookie: headers["cookie"],
      ),
      data: roomStatus ? roomData["stream_url"] : {},
      categoryId: roomData["partition_id"]?.toString(),
      categoryName: roomData["partition_type_name"]?.toString(),
    );
  }

  /// 通过WebRid访问直播间网页，从网页HTML中获取直播间信息
  /// - [webRid] 直播间RID
  /// - 返回直播间信息
  Future<LiveRoomDetail> _getRoomDetailByWebRidHtml(String webRid) async {
    var roomData = await _getRoomDataByHtml(webRid);
    var roomId = roomData["roomStore"]["roomInfo"]["room"]["id_str"].toString();
    var userUniqueId = roomData["userStore"]["odin"]["user_unique_id"].toString();

    var room = roomData["roomStore"]["roomInfo"]["room"];
    var owner = room["owner"];
    var anchor = roomData["roomStore"]["roomInfo"]["anchor"];
    var roomStatus = (asT<int?>(room["status"]) ?? 0) == 2;

    // 主要是为了获取cookie,用于弹幕websocket连接
    var headers = await getRequestHeaders();

    return LiveRoomDetail(
      roomId: webRid,
      title: room["title"].toString(),
      cover: roomStatus ? room["cover"]["url_list"][0].toString() : "",
      userName: roomStatus ? owner["nickname"].toString() : anchor["nickname"].toString(),
      userAvatar: roomStatus
          ? owner["avatar_thumb"]["url_list"][0].toString()
          : anchor["avatar_thumb"]["url_list"][0].toString(),
      online: roomStatus ? asT<int?>(room["room_view_stats"]["display_value"]) ?? 0 : 0,
      status: roomStatus,
      url: "https://live.douyin.com/$webRid",
      introduction: owner?["signature"]?.toString() ?? "",
      notice: "",
      danmakuData: DouyinDanmakuArgs(
        webRid: webRid,
        roomId: roomId,
        userId: userUniqueId,
        cookie: headers["cookie"],
      ),
      data: roomStatus ? room["stream_url"] : {},
      categoryId: room["partition_id"]?.toString(),
      categoryName: room["partition_type_name"]?.toString(),
    );
  }

  /// 读取用户的唯一ID
  /// - [webRid] 直播间RID
  // ignore: unused_element
  Future<String> _getUserUniqueId(String webRid) async {
    try {
      var webInfo = await _getRoomDataByHtml(webRid);
      return webInfo["userStore"]["odin"]["user_unique_id"].toString();
    } catch (e) {
      return generateRandomNumber(12).toString();
    }
  }

  /// 进入直播间前需要先获取cookie
  /// - [webRid] 直播间RID
  Future<String> _getWebCookie(String webRid, {Duration? timeout}) async {
    var headResp = await HttpClient.instance.head(
      "https://live.douyin.com/$webRid",
      header: _baseHeaders(),
      timeout: timeout,
    );
    var dyCookie = "";
    headResp.headers["set-cookie"]?.forEach((element) {
      var cookie = element.split(";")[0];
      if (cookie.contains("ttwid")) {
        dyCookie += "$cookie;";
        _cachedTtwid = cookie;
      }
      if (cookie.contains("__ac_nonce")) {
        dyCookie += "$cookie;";
      }
      if (cookie.contains("msToken")) {
        dyCookie += "$cookie;";
      }
    });
    return dyCookie;
  }

  /// 通过webRid获取直播间Web信息
  /// - [webRid] 直播间RID
  Future<Map> _getRoomDataByHtml(String webRid, {Duration? timeout}) async {
    var dyCookie = await _getWebCookie(webRid, timeout: timeout);
    var result = await HttpClient.instance.getText(
      "https://live.douyin.com/$webRid",
      queryParameters: {},
      header: {
        "Authority": kDefaultAuthority,
        "Referer": kDefaultReferer,
        "Cookie": dyCookie,
        "User-Agent": DouyinRequestParams.kDefaultUserAgent,
      },
      timeout: timeout,
    );

    var renderData = RegExp(r'\{\\"state\\":\{\\"appStore.*?\]\\n').firstMatch(result)?.group(0) ?? "";
    var str = renderData.trim().replaceAll('\\"', '"').replaceAll(r"\\", r"\").replaceAll(']\\n', "");
    var renderDataJson = json.decode(str);
    return renderDataJson["state"];
  }

  /// 通过webRid获取直播间Web信息
  /// - [webRid] 直播间RID
  Future<Map> _getRoomDataByApi(String webRid, {Duration? timeout}) async {
    var requestHeader = await getRequestHeaders(timeout: timeout);
    var queryParams = {
      'app_name': 'douyin_web',
      'enter_from': 'web_live',
      'live_id': '1',
      'web_rid': webRid,
      'is_need_double_stream': "false"
    };
    var targetUrl = DouyinUtils.buildRequestUrl("https://live.douyin.com/webcast/room/web/enter/", queryParams);
    CoreLog.d("targetUrl: $targetUrl");
    var result = await HttpClient.instance.getJson(
      targetUrl,
      header: requestHeader,
      timeout: timeout,
    );
    return result["data"];
  }

  /// 通过roomId获取直播间信息
  /// - [roomId] 直播间ID
  Future<Map> _getRoomDataByRoomId(String roomId) async {
    var result = await HttpClient.instance.getJson(
      'https://webcast.amemv.com/webcast/room/reflow/info/',
      queryParameters: {
        "type_id": 0,
        "live_id": 1,
        "room_id": roomId,
        "sec_user_id": "",
        "version_code": "99.99.99",
        "app_id": 6383,
      },
      header: await getRequestHeaders(),
    );
    return result;
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async {
    List<LivePlayQuality> qualities = [];

    var qulityList = detail.data["live_core_sdk_data"]["pull_data"]["options"]["qualities"];
    var streamData = detail.data["live_core_sdk_data"]["pull_data"]["stream_data"].toString();

    if (!streamData.startsWith('{')) {
      var flvList = (detail.data["flv_pull_url"] as Map).values.cast<String>().toList();
      var hlsList = (detail.data["hls_pull_url_map"] as Map).values.cast<String>().toList();
      for (var quality in qulityList) {
        int level = quality["level"];
        List<String> urls = [];
        var flvIndex = flvList.length - level;
        if (flvIndex >= 0 && flvIndex < flvList.length) {
          urls.add(flvList[flvIndex]);
        }
        var hlsIndex = hlsList.length - level;
        if (hlsIndex >= 0 && hlsIndex < hlsList.length) {
          urls.add(hlsList[hlsIndex]);
        }
        var qualityItem = LivePlayQuality(
          quality: quality["name"],
          sort: level,
          data: urls,
        );
        if (urls.isNotEmpty) {
          qualities.add(qualityItem);
        }
      }
    } else {
      var qualityData = json.decode(streamData)["data"] as Map;
      for (var quality in qulityList) {
        List<String> urls = [];
        var flvUrl = qualityData[quality["sdk_key"]]?["main"]?["flv"]?.toString();

        if (flvUrl != null && flvUrl.isNotEmpty) {
          urls.add(flvUrl);
        }
        var hlsUrl = qualityData[quality["sdk_key"]]?["main"]?["hls"]?.toString();
        if (hlsUrl != null && hlsUrl.isNotEmpty) {
          if (hlsFirst) {
            urls.insert(0, hlsUrl);
          } else {
            urls.add(hlsUrl);
          }
        }
        var qualityItem = LivePlayQuality(
          quality: quality["name"],
          sort: quality["level"],
          data: urls,
        );
        if (urls.isNotEmpty) {
          qualities.add(qualityItem);
        }
      }

      //   // 真原画 media_kit 不支持 hvc1编码
      //   try{
      //     String realOriginStream =  (qualityData['ao']['main']['flv'] as String).replaceAll('&only_audio=1','');
      //     List<String> urls = [realOriginStream];
      //     var realQualityItem = LivePlayQuality(
      //       quality: "真原画",
      //       sort: 10,
      //       data: urls,
      //     );
      //     qualities.add(realQualityItem);
      //   }catch(e){
      //     CoreLog.error("未找到 ao 流 $e");
      //   }
    }
    qualities.sort((a, b) => b.sort.compareTo(a.sort));
    return qualities;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async {
    return LivePlayUrl(urls: quality.data);
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) async {
    String serverUrl = "https://www.douyin.com/aweme/v1/web/live/search/";
    var uri = Uri.parse(serverUrl).replace(scheme: "https", port: 443, queryParameters: {
      "device_platform": "webapp",
      "aid": "6383",
      "channel": "channel_pc_web",
      "search_channel": "aweme_live",
      "keyword": keyword,
      "search_source": "switch_tab",
      "query_correct_type": "1",
      "is_filter_search": "0",
      "from_group_id": "",
      "offset": ((page - 1) * 10).toString(),
      "count": "10",
      "pc_client_type": "1",
      "version_code": "170400",
      "version_name": "17.4.0",
      "cookie_enabled": "true",
      "screen_width": "1980",
      "screen_height": "1080",
      "browser_language": "zh-CN",
      "browser_platform": "Win32",
      "browser_name": "Edge",
      "browser_version": "125.0.0.0",
      "browser_online": "true",
      "engine_name": "Blink",
      "engine_version": "125.0.0.0",
      "os_name": "Windows",
      "os_version": "10",
      "cpu_core_num": "12",
      "device_memory": "8",
      "platform": "PC",
      "downlink": "10",
      "effective_type": "4g",
      "round_trip_time": "100",
      "webid": "7382872326016435738",
    });
    var requlestUrl = uri.toString();
    var headResp = await getRequestHeaders();
    var dyCookie = headResp['cookie'];
    var result = await HttpClient.instance.getJson(
      requlestUrl,
      queryParameters: {},
      header: {
        "Authority": 'www.douyin.com',
        'accept': 'application/json, text/plain, */*',
        'accept-language': 'zh-CN,zh;q=0.9,en;q=0.8',
        'cookie': dyCookie,
        'priority': 'u=1, i',
        'referer': 'https://www.douyin.com/search/${Uri.encodeComponent(keyword)}?type=live',
        'sec-ch-ua': '"Microsoft Edge";v="125", "Chromium";v="125", "Not.A/Brand";v="24"',
        'sec-ch-ua-mobile': '?0',
        'sec-ch-ua-platform': '"Windows"',
        'sec-fetch-dest': 'empty',
        'sec-fetch-mode': 'cors',
        'sec-fetch-site': 'same-origin',
        'user-agent': DouyinRequestParams.kDefaultUserAgent,
      },
    );
    if (result == "" || result == 'blocked') {
      throw Exception("抖音直播搜索被限制，请稍后再试");
    }
    var items = <LiveRoomItem>[];
    for (var item in result["data"] ?? []) {
      var itemData = json.decode(item["lives"]["rawdata"].toString());
      var roomItem = LiveRoomItem(
        roomId: itemData["owner"]["web_rid"].toString(),
        title: itemData["title"].toString(),
        cover: itemData["cover"]["url_list"][0].toString(),
        userName: itemData["owner"]["nickname"].toString(),
        online: int.tryParse(itemData["stats"]["total_user"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveSearchRoomResult(hasMore: items.length >= 10, items: items);
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) async {
    throw Exception("抖音暂不支持搜索主播，请直接搜索直播间");
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    var result = await getRoomDetail(roomId: roomId);
    return result.status;
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({required String roomId}) {
    return Future.value(<LiveSuperChatMessage>[]);
  }

  //生成指定长度的16进制随机字符串
  String generateRandomString(int length) {
    var random = Random.secure();
    var values = List<int>.generate(length, (i) => random.nextInt(16));
    StringBuffer stringBuffer = StringBuffer();
    for (var item in values) {
      stringBuffer.write(item.toRadixString(16));
    }
    return stringBuffer.toString();
  }

  // 生成随机的数字
  int generateRandomNumber(int length) {
    var random = Random.secure();
    var values = List<int>.generate(length, (i) => random.nextInt(10));
    StringBuffer stringBuffer = StringBuffer();
    for (var item in values) {
      stringBuffer.write(item);
    }
    return int.tryParse(stringBuffer.toString()) ?? Random().nextInt(1000000000);
  }

  /// 读取A-Bogus签名后的URL
  /// - [url] 原始URL
  /// - 返回签名后的URL
  ///
  /// 服务端代码：https://github.com/dengmin/a-bogus，请自行部署后使用
  Future<String> getAbogusUrl(String url) async {
    try {
      var signResult = await HttpClient.instance.postJson(
        "https://dy.nsapps.cn/abogus",
        queryParameters: {},
        header: {"Content-Type": "application/json"},
        data: {"url": url, "userAgent": DouyinRequestParams.kDefaultUserAgent},
      );
      return signResult["data"]["url"];
    } catch (e) {
      CoreLog.error(e);
      return url;
    }
  }

  // 更新 douyin._cookie 参数
  void _updateDouyinCookie(String cookie) {
    if (cookie.isEmpty) {
      _cookie = '';
      headers.remove('cookie');
    } else {
      _cookie = cookie;
      headers['cookie'] = cookie;
    }
  }

  @override
  void setSiteAttrs(String data) {
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(data) as Map<String, dynamic>;
    } catch (e) {
      return;
    }

    var cookieChanged = false;
    var cookieCleared = false;

    // 1. 更新 Cookie；清空登录态时同步清空签名凭证与 UA
    if (map.containsKey('cookie') && map['cookie'] is String) {
      final nextCookie = (map['cookie'] as String).trim();
      cookieChanged = nextCookie != _cookie;
      _updateDouyinCookie(nextCookie);
      if (nextCookie.isEmpty) {
        cookieCleared = true;
        _signingMaterial = null;
        _userAgent = '';
      }
    }

    // 2. 更新发送签名材料；若仅更换 Cookie 而未携带新签名，则清除旧凭证防止错配
    if (!cookieCleared) {
      final hasSigningFields = map.containsKey('ticket') ||
          map.containsKey('privateKeyPem') ||
          map.containsKey('private_key');
      if (hasSigningFields) {
        _signingMaterial = DouyinSigningMaterial.fromMap(map);
      } else if (cookieChanged) {
        _signingMaterial = null;
      }

      if (map.containsKey('userAgent') && map['userAgent'] is String) {
        _userAgent = (map['userAgent'] as String).trim();
      }
    }

    // 3. 更新播放线路偏好
    if (map.containsKey('hlsFirst') && map['hlsFirst'] is bool) {
      hlsFirst = map['hlsFirst'] as bool;
    }
  }

  @override
  Future<AccountInfo> getAccountInfo({required String credential}) async {
    AccountInfo info = AccountInfo();
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(credential) as Map<String, dynamic>;
    } catch (e) {
      return info;
    }

    final cookie = (map['cookie'] as String?)?.trim() ?? '';
    if (cookie.isEmpty) {
      return info;
    }

    try {
      final ua = DouyinMessageSender.normalizeUserAgent(map['userAgent'] as String?);
      final url = "https://live.douyin.com/webcast/user/me/";
      final result = await HttpClient.instance.getJson(
        url,
        queryParameters: {
          "aid": DouyinRequestParams.aidValue,
        },
        header: {
          "user-agent": ua,
          'accept': 'application/json, text/plain, */*',
          'accept-language': 'zh-CN,zh;q=0.9,en;q=0.8',
          "Cookie": cookie,
        },
      );
      if (result is Map<String, dynamic>) {
        // 严格校验业务状态码与登录身份，过滤 status_code=20003 及游客态
        if (result['status_code'] != 0) {
          return info;
        }
        final data = result['data'];
        if (data is Map<String, dynamic>) {
          if (data['is_login'] == false ||
              data['isLogin'] == false ||
              data['is_guest'] == true ||
              data['is_anonymous'] == true ||
              data['authenticated'] == false) {
            return info;
          }
          final idStr = data['id_str']?.toString().trim() ?? '';
          final parsedId = BigInt.tryParse(idStr);
          final isValidUid = RegExp(r'^[1-9]\d{0,19}$').hasMatch(idStr) &&
              parsedId != null &&
              parsedId > BigInt.zero;
          if (!isValidUid) {
            return info;
          }

          final avatarList = (data['avatar_thumb'] is Map)
              ? (data['avatar_thumb']['url_list'] as List?)
              : null;
          final avatar = (avatarList != null && avatarList.isNotEmpty)
              ? avatarList.first.toString()
              : '';
          final nickname = data['nickname']?.toString() ?? '';

          // 原样保留 credential，确保其中的签名凭证字段不丢失
          info = info.copyWith(
            name: nickname,
            uid: idStr,
            avatar: avatar,
            credential: credential,
            isValid: true,
          );
        }
      }
    } catch (e) {
      CoreLog.error(e);
    }
    return info;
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
  bool get supportsSendDanmaku => true;

  @override
  int get maxDanmakuLength => 50;

  @override
  Future<LiveSendDanmakuResult> sendDanmaku({
    required LiveRoomDetail detail,
    required String message,
  }) {
    // 从弹幕参数中提取 19 位一次性 roomId 与固定 webRid，缺失时按长度回退
    String roomId = '';
    String webRid = detail.roomId.trim();
    final danmakuData = detail.danmakuData;
    if (danmakuData is DouyinDanmakuArgs) {
      roomId = danmakuData.roomId.trim();
      if (danmakuData.webRid.trim().isNotEmpty) {
        webRid = danmakuData.webRid.trim();
      }
    } else if (webRid.length > 16) {
      roomId = webRid;
    }

    return DouyinMessageSender.send(
      roomId: roomId,
      webRid: webRid,
      message: message,
      cookie: _cookie,
      signingMaterial: _signingMaterial,
      userAgent: _userAgent.isNotEmpty ? _userAgent : _signingMaterial?.userAgent,
    );
  }
}
