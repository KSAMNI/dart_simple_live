import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/convert_helper.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/http_client.dart';

import 'model/bilibili_user_info.dart';

class BiliBiliSite implements LiveSite {
  @override
  String id = "bilibili";

  @override
  String name = "哔哩哔哩直播";

  String cookie = "";
  int userId = 0;

  @override
  LiveDanmaku getDanmaku() => BiliBiliDanmaku();

  static const String kDefaultUserAgent =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36 Edg/126.0.0.0";
  static const String kDefaultReferer = "https://live.bilibili.com/";

  String buvid3 = "";
  String buvid4 = "";
  String accessId = "";
  Future<Map>? _buvidFuture;

  Future<Map<String, String>> getHeader({Duration? timeout}) async {
    if (buvid3.isEmpty) {
      _buvidFuture ??= getBuvid(timeout: timeout).whenComplete(() {
        _buvidFuture = null;
      });
      var buvidInfo = await _buvidFuture!;
      if (buvid3.isEmpty) {
        buvid3 = buvidInfo["b_3"] ?? "";
        buvid4 = buvidInfo["b_4"] ?? "";
      }
    }
    return cookie.isEmpty
        ? {
            "user-agent": kDefaultUserAgent,
            "referer": kDefaultReferer,
            "cookie": 'buvid3=$buvid3;buvid4=$buvid4;',
          }
        : {
            "cookie": cookie.contains("buvid3") ? cookie : "$cookie;buvid3=$buvid3;buvid4=$buvid4;",
            "user-agent": kDefaultUserAgent,
            "referer": kDefaultReferer,
          };
  }

  @override
  Future<List<LiveCategory>> getCategories() async {
    List<LiveCategory> categories = [];
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/room/v1/Area/getList",
      queryParameters: {
        "need_entrance": 1,
        "parent_id": 0,
      },
      header: await getHeader(),
    );
    for (var item in result["data"]) {
      List<LiveSubCategory> subs = [];
      for (var subItem in item["list"]) {
        var subCategory = LiveSubCategory(
          id: subItem["id"].toString(),
          name: asT<String?>(subItem["name"]) ?? "",
          parentId: asT<String?>(subItem["parent_id"]) ?? "",
          pic: "${asT<String?>(subItem["pic"]) ?? ""}@100w.png",
        );
        subs.add(subCategory);
      }
      var category = LiveCategory(
        children: subs,
        id: item["id"].toString(),
        name: asT<String?>(item["name"]) ?? "",
      );
      categories.add(category);
    }
    return categories;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) async {
    const baseUrl = "https://api.live.bilibili.com/xlive/web-interface/v1/second/getList";

    var url =
        "$baseUrl?platform=web&parent_area_id=${category.parentId}&area_id=${category.id}&sort_type=&page=$page&w_webid=${await getAccessId()}";

    var queryParams = await getWbiSign(url);

    var result = await HttpClient.instance.getJson(
      baseUrl,
      queryParameters: queryParams,
      header: await getHeader(),
    );

    var hasMore = result["data"]["has_more"] == 1;
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["list"]) {
      var roomItem = LiveRoomItem(
        roomId: item["roomid"].toString(),
        title: item["title"].toString(),
        cover: "${item["cover"]}@400w.jpg",
        userName: item["uname"].toString(),
        online: int.tryParse(item["online"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async {
    List<LivePlayQuality> qualities = [];
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/xlive/web-room/v2/index/getRoomPlayInfo",
      queryParameters: {
        "room_id": detail.roomId,
        "protocol": "0,1",
        "format": "0,1,2",
        "codec": "0,1",
        "platform": "web",
      },
      header: await getHeader(),
    );
    var qualitiesMap = <int, String>{};
    for (var item in result["data"]["playurl_info"]["playurl"]["g_qn_desc"]) {
      qualitiesMap[int.tryParse(item["qn"].toString()) ?? 0] = item["desc"].toString();
    }

    for (var item in result["data"]["playurl_info"]["playurl"]["stream"][0]["format"][0]["codec"][0]["accept_qn"]) {
      var qualityItem = LivePlayQuality(
        quality: qualitiesMap[item] ?? "未知清晰度",
        data: item,
      );
      qualities.add(qualityItem);
    }
    return qualities;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async {
    List<String> urls = [];
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/xlive/web-room/v2/index/getRoomPlayInfo",
      queryParameters: {
        "room_id": detail.roomId,
        "protocol": "0,1",
        "format": "0,2",
        "codec": "0",
        "platform": "web",
        "qn": quality.data,
      },
      header: await getHeader(),
    );
    var streamList = result["data"]["playurl_info"]["playurl"]["stream"];
    for (var streamItem in streamList) {
      var formatList = streamItem["format"];
      for (var formatItem in formatList) {
        var codecList = formatItem["codec"];
        for (var codecItem in codecList) {
          var urlList = codecItem["url_info"];
          var baseUrl = codecItem["base_url"].toString();
          for (var urlItem in urlList) {
            urls.add(
              "${urlItem["host"]}$baseUrl${urlItem["extra"]}",
            );
          }
        }
      }
    }
    // 对链接进行排序，包含mcdn的在后
    urls.sort((a, b) {
      if (a.contains("mcdn")) {
        return 1;
      } else {
        return -1;
      }
    });
    return LivePlayUrl(
      urls: urls,
      headers: {
        "referer": "https://live.bilibili.com",
        "user-agent":
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/115.0.0.0 Safari/537.36 Edg/115.0.1901.188"
      },
    );
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    const baseUrl = "https://api.live.bilibili.com/xlive/web-interface/v1/second/getListByArea";
    var url = "$baseUrl?platform=web&sort=online&page_size=30&page=$page";

    var queryParams = await getWbiSign(url);

    var result = await HttpClient.instance.getJson(
      baseUrl,
      queryParameters: queryParams,
      header: await getHeader(),
    );

    var hasMore = (result["data"]["list"] as List).isNotEmpty;
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["list"]) {
      var roomItem = LiveRoomItem(
        roomId: item["roomid"].toString(),
        title: item["title"].toString(),
        cover: "${item["cover"]}@400w.jpg",
        userName: item["uname"].toString(),
        online: int.tryParse(item["online"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    var roomInfo = await getRoomInfo(roomId: roomId);
    var realRoomId = roomInfo["room_info"]["room_id"].toString();
    var url = "https://api.live.bilibili.com/xlive/web-room/v1/index/getDanmuInfo?id=$realRoomId";
    var queryParams = await getWbiSign(url);
    var roomDanmakuResult = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/xlive/web-room/v1/index/getDanmuInfo",
      queryParameters: queryParams,
      header: await getHeader(),
    );
    List<String> serverHosts =
        (roomDanmakuResult["data"]["host_list"] as List).map<String>((e) => e["host"].toString()).toList();

    //var buvid = await getBuvid();
    return LiveRoomDetail(
      roomId: realRoomId,
      title: roomInfo["room_info"]["title"].toString(),
      cover: roomInfo["room_info"]["cover"].toString(),
      userName: roomInfo["anchor_info"]["base_info"]["uname"].toString(),
      userAvatar: "${roomInfo["anchor_info"]["base_info"]["face"]}@100w.jpg",
      online: asT<int?>(roomInfo["room_info"]["online"]) ?? 0,
      status: (asT<int?>(roomInfo["room_info"]["live_status"]) ?? 0) == 1,
      url: "https://live.bilibili.com/$roomId",
      introduction: roomInfo["room_info"]["description"].toString(),
      notice: "",
      categoryId: asT<int?>(roomInfo["room_info"]["area_id"])?.toString(),
      categoryName: asT<String?>(roomInfo["room_info"]["area_name"]),
      parentCategoryName: asT<String?>(roomInfo["room_info"]["parent_area_name"]),
      danmakuData: BiliBiliDanmakuArgs(
        roomId: int.tryParse(realRoomId) ?? 0,
        uid: userId,
        token: roomDanmakuResult["data"]["token"].toString(),
        serverHost: serverHosts.isNotEmpty ? serverHosts.first : "broadcastlv.chat.bilibili.com",
        buvid: buvid3,
        cookie: cookie,
      ),
    );
  }

  Future<Map<String, dynamic>> getRoomInfo({
    required String roomId,
    Duration? timeout,
  }) async {
    var url = "https://api.live.bilibili.com/xlive/web-room/v1/index/getInfoByRoom?room_id=$roomId";
    var queryParams = await getWbiSign(url, timeout: timeout);
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/xlive/web-room/v1/index/getInfoByRoom",
      queryParameters: queryParams,
      header: await getHeader(timeout: timeout),
      timeout: timeout,
    );
    return result["data"];
  }

  @override
  bool get supportsBatchRoomStatus => true;

  @override
  Future<LiveRoomStatus> getRoomStatus({
    required String roomId,
    Duration? timeout,
  }) async {
    var data = await getRoomInfo(roomId: roomId, timeout: timeout);
    var roomInfo = data["room_info"] as Map<String, dynamic>;
    var isLive = (asT<int?>(roomInfo["live_status"]) ?? 0) == 1;
    var realRoomId = roomInfo["room_id"]?.toString() ?? roomId;
    return LiveRoomStatus(
      roomId: roomId,
      realRoomId: realRoomId,
      status: isLive,
      title: roomInfo["title"]?.toString() ?? "",
      cover: isLive ? (roomInfo["cover"]?.toString() ?? "") : "",
      online: asT<int?>(roomInfo["online"]) ?? 0,
      categoryId: asT<int?>(roomInfo["area_id"])?.toString(),
      categoryName: asT<String?>(roomInfo["area_name"]),
    );
  }

  @override
  Future<Map<String, LiveRoomStatus>> getRoomsStatus({
    required List<String> roomIds,
    Duration? timeout,
  }) async {
    if (roomIds.isEmpty) {
      return <String, LiveRoomStatus>{};
    }
    final roomIdsQuery = roomIds
        .map((id) => "room_ids=${Uri.encodeQueryComponent(id)}")
        .join("&");
    final url =
        "https://api.live.bilibili.com/xlive/web-room/v1/index/getRoomBaseInfo?req_biz=web_room_componet&$roomIdsQuery";
    final result = await HttpClient.instance.getJson(
      url,
      header: await getHeader(timeout: timeout),
      timeout: timeout,
    );
    return parseBatchRoomBaseInfo(result, roomIds);
  }

  /// 解析 B 站 getRoomBaseInfo 批量响应，同时兼容长号与短号匹配
  static Map<String, LiveRoomStatus> parseBatchRoomBaseInfo(
    dynamic result,
    List<String> requestedRoomIds,
  ) {
    final matched = <String, LiveRoomStatus>{};
    if (result is! Map || result["code"] != 0) {
      return matched;
    }
    final data = result["data"];
    if (data is! Map) {
      return matched;
    }
    final byRoomIds = data["by_room_ids"];
    if (byRoomIds is! Map) {
      return matched;
    }

    final lookup = <String, Map<String, dynamic>>{};
    for (final entry in byRoomIds.entries) {
      final raw = entry.value;
      if (raw is! Map) {
        continue;
      }
      final info = Map<String, dynamic>.from(raw);
      final keyId = entry.key.toString();
      lookup[keyId] = info;
      final realId = info["room_id"]?.toString() ?? "";
      if (realId.isNotEmpty) {
        lookup[realId] = info;
      }
      final shortId = asT<int?>(info["short_id"]) ?? 0;
      if (shortId > 0) {
        lookup[shortId.toString()] = info;
      }
    }

    for (final reqId in requestedRoomIds) {
      final info = lookup[reqId];
      if (info == null) {
        continue;
      }
      final isLive = (asT<int?>(info["live_status"]) ?? 0) == 1;
      final cover = info["cover"]?.toString() ?? "";
      final keyframe = info["keyframe"]?.toString() ?? "";
      final effectiveCover = cover.isNotEmpty ? cover : keyframe;
      matched[reqId] = LiveRoomStatus(
        roomId: reqId,
        realRoomId: info["room_id"]?.toString() ?? reqId,
        status: isLive,
        title: info["title"]?.toString() ?? "",
        cover: isLive ? effectiveCover : "",
        online: asT<int?>(info["online"]) ?? 0,
        categoryId: asT<int?>(info["area_id"])?.toString(),
        categoryName: asT<String?>(info["area_name"]),
      );
    }
    return matched;
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://api.bilibili.com/x/web-interface/search/type?context=&search_type=live&cover_type=user_cover",
      queryParameters: {
        "order": "",
        "keyword": keyword,
        "category_id": "",
        "__refresh__": "",
        "_extra": "",
        "highlight": 0,
        "single_column": 0,
        "page": page
      },
      header: await getHeader(),
    );

    var items = <LiveRoomItem>[];
    for (var item in result["data"]["result"]["live_room"] ?? []) {
      var title = item["title"].toString();
      //移除title中的<em></em>标签
      title = title.replaceAll(RegExp(r"<.*?em.*?>"), "");
      var roomItem = LiveRoomItem(
        roomId: item["roomid"].toString(),
        title: title,
        cover: "https:${item["cover"]}@400w.jpg",
        userName: item["uname"].toString(),
        online: int.tryParse(item["online"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveSearchRoomResult(hasMore: items.length >= 40, items: items);
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://api.bilibili.com/x/web-interface/search/type?context=&search_type=live_user&cover_type=user_cover",
      queryParameters: {
        "order": "",
        "keyword": keyword,
        "category_id": "",
        "__refresh__": "",
        "_extra": "",
        "highlight": 0,
        "single_column": 0,
        "page": page
      },
      header: await getHeader(),
    );

    var items = <LiveAnchorItem>[];
    for (var item in result["data"]["result"] ?? []) {
      var uname = item["uname"].toString();
      //移除title中的<em></em>标签
      uname = uname.replaceAll(RegExp(r"<.*?em.*?>"), "");
      var anchorItem = LiveAnchorItem(
        roomId: item["roomid"].toString(),
        avatar: "https:${item["uface"]}@400w.jpg",
        userName: uname,
        liveStatus: item["is_live"],
      );
      items.add(anchorItem);
    }
    return LiveSearchAnchorResult(hasMore: items.length >= 40, items: items);
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/room/v1/Room/get_info",
      queryParameters: {
        "room_id": roomId,
      },
      header: await getHeader(),
    );
    return (asT<int?>(result["data"]["live_status"]) ?? 0) == 1;
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({required String roomId}) async {
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/av/v1/SuperChat/getMessageList",
      queryParameters: {
        "room_id": roomId,
      },
      header: await getHeader(),
    );
    List<LiveSuperChatMessage> ls = [];
    for (var item in result["data"]?["list"] ?? []) {
      var message = LiveSuperChatMessage(
        backgroundBottomColor: item["background_bottom_color"].toString(),
        backgroundColor: item["background_color"].toString(),
        endTime: DateTime.fromMillisecondsSinceEpoch(
          item["end_time"] * 1000,
        ),
        face: "${item["user_info"]["face"]}@200w.jpg",
        message: item["message"].toString(),
        price: item["price"],
        startTime: DateTime.fromMillisecondsSinceEpoch(
          item["start_time"] * 1000,
        ),
        userName: item["user_info"]["uname"].toString(),
      );
      ls.add(message);
    }
    return ls;
  }

  /// 获取 buvid3 和 buvid4
  /// 返回buvid3和buvid4
  /// ``` json
  /// {
  ///   "b_3": "buvid3",
  ///   "b_4": "buvid4",
  /// }
  /// ```
  Future<Map> getBuvid({Duration? timeout}) async {
    try {
      if (cookie.contains("buvid3")) {
        return {
          "b_3": RegExp(r"buvid3=(.*?);").firstMatch(cookie)?.group(1) ?? "",
          "b_4": RegExp(r"buvid4=(.*?);").firstMatch(cookie)?.group(1) ?? "",
        };
      }

      var result = await HttpClient.instance.getJson(
        "https://api.bilibili.com/x/frontend/finger/spi",
        queryParameters: {},
        header: {
          "user-agent": kDefaultUserAgent,
          "referer": kDefaultReferer,
          "cookie": cookie,
        },
        timeout: timeout,
      );
      return result["data"];
    } catch (e) {
      return {
        "b_3": "",
        "b_4": "",
      };
    }
  }

  static String kImgKey = '';
  static String kSubKey = '';
  static Future<(String, String)>? _wbiKeysFuture;
  static const List<int> mixinKeyEncTab = [
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52
  ];

  Future<(String, String)> getWbiKeys({Duration? timeout}) async {
    if (kImgKey.isNotEmpty && kSubKey.isNotEmpty) {
      return (kImgKey, kSubKey);
    }
    _wbiKeysFuture ??= _fetchWbiKeys(timeout: timeout).whenComplete(() {
      _wbiKeysFuture = null;
    });
    return await _wbiKeysFuture!;
  }

  Future<(String, String)> _fetchWbiKeys({Duration? timeout}) async {
    // 获取最新的 img_key 和 sub_key
    var resp = await HttpClient.instance.getJson(
      'https://api.bilibili.com/x/web-interface/nav',
      header: await getHeader(timeout: timeout),
      timeout: timeout,
    );

    var imgUrl = resp["data"]["wbi_img"]["img_url"].toString();
    var subUrl = resp["data"]["wbi_img"]["sub_url"].toString();
    var imgKey = imgUrl.substring(imgUrl.lastIndexOf('/') + 1).split('.').first;
    var subKey = subUrl.substring(subUrl.lastIndexOf('/') + 1).split('.').first;

    kImgKey = imgKey;
    kSubKey = subKey;

    return (imgKey, subKey);
  }

  String getMixinKey(String origin) {
    // 对 imgKey 和 subKey 进行字符顺序打乱编码
    return mixinKeyEncTab.fold("", (s, i) => s + origin[i]).substring(0, 32);
  }

  Future<Map<String, String>> getWbiSign(String url, {Duration? timeout}) async {
    var (imgKey, subKey) = await getWbiKeys(timeout: timeout);
    var mixinKey = getMixinKey(imgKey + subKey);
    var currentTime = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    var queryParams = Map<String, String>.from(Uri.parse(url).queryParameters);

    queryParams["wts"] = currentTime.toString(); // 添加 wts 字段

    //按照 key 重排参数
    Map<String, String> map = {};
    var sortedKeys = queryParams.keys.toList()..sort();
    for (var key in sortedKeys) {
      var value = queryParams[key]!;
      // 过滤 value 中的 "!'()*" 字符
      map[key] = value.toString().split('').where((c) => "!'()*".contains(c) == false).join('');
    }

    var query = map.keys.map((key) => "$key=${Uri.encodeQueryComponent(map[key]!)}").join("&");
    var wbiSign = md5.convert(utf8.encode("$query$mixinKey")).toString();
    queryParams["w_rid"] = wbiSign;
    return queryParams;
  }

  Future<String> getAccessId() async {
    if (accessId.isNotEmpty) {
      return accessId;
    }

    // 获取 access_id
    var resp = await HttpClient.instance.getText(
      "https://live.bilibili.com/lol",
      queryParameters: {},
      header: await getHeader(),
    );
    var id = RegExp(r'"access_id":"(.*?)"').firstMatch(resp)?.group(1)?.replaceAll("\\", "");
    accessId = id ?? "";
    return accessId;
  }

  @override
  void setSiteAttrs(String data) {
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(data) as Map<String, dynamic>;
    } catch (e) {
      return;
    }
    if (map.containsKey('cookie')) {
      // 同步更新 Cookie，退出登录清空 Cookie 时重置残留的 userId
      cookie = map['cookie']?.toString() ?? '';
      if (cookie.trim().isEmpty) {
        userId = 0;
      }
    }
  }

  @override
  Future<QRCode> getQRCode() async {
    var result = await HttpClient.instance.getJson(
      "https://passport.bilibili.com/x/passport-login/web/qrcode/generate",
    );
    if (result["code"] != 0) {
      throw result["message"];
    }
    QRCode qrCode = QRCode(
      key: result["data"]["qrcode_key"],
      url: result["data"]["url"],
    );
    return qrCode;
  }

  @override
  Future<QRPollResult> getQRPollResult({required String qrcodeKey}) async {
    QRPollResult qrPollResult = QRPollResult(status: QRStatus.unscanned);
    var response = await HttpClient.instance.getResponse(
      "https://passport.bilibili.com/x/passport-login/web/qrcode/poll",
      queryParameters: {
        "qrcode_key": qrcodeKey,
      },
      responseType: ResponseType.json,
    );
    if (response.data["code"] != 0) {
      throw response.data["message"];
    }
    var data = response.data["data"];
    var code = data["code"];
    if (code == 0) {
      var cookies = <String>[];
      response.headers["set-cookie"]?.forEach((element) {
        var cookie = element.split(";")[0];
        cookies.add(cookie);
      });
      if (cookies.isNotEmpty) {
        var cookieStr = cookies.join(";");
        CoreLog.i(cookieStr);
        // 统一封装
        String credential = jsonEncode({'cookie': cookieStr});
        qrPollResult.credential = credential;
        qrPollResult.status = QRStatus.scanned;
      }
    } else if (code == 86038) {
      qrPollResult.status = QRStatus.expired;
    } else if (code == 86090) {
      qrPollResult.status = QRStatus.scanned;
    }
    return qrPollResult;
  }

  @override
  Future<AccountInfo> getAccountInfo({required String credential}) async {
    AccountInfo res = AccountInfo();
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(credential) as Map<String, dynamic>;
    } catch (e) {
      return res;
    }
    try {
      var result = await HttpClient.instance.getJson(
        "https://api.bilibili.com/x/member/web/account",
        header: jsonDecode(credential),
      );
      if (result["code"] == 0) {
        BiliBiliUserInfoModel info = BiliBiliUserInfoModel.fromJson(result["data"]);
        userId = info.mid!; // danmaku_arg needs
        res = res.copyWith(
          name: info.uname,
          avatar: info.face,
          uid: info.userid,
          credential: credential,
          isValid: true,
        );
      }
    } catch (e, s) {
      CoreLog.e(e.toString(), s);
    }
    return res;
  }

  @override
  bool get supportsSendDanmaku => true;

  @override
  int get maxDanmakuLength => 40;

  /// 控制字符匹配规则（ASCII 0x00-0x1F 及 0x7F）
  static final RegExp _controlCharRegExp = RegExp(r'[\x00-\x1f\x7f]');

  /// 从 Cookie 字符串中提取指定键的值
  static String extractCookieValue(String rawCookie, String key) {
    if (rawCookie.isEmpty || key.isEmpty) {
      return '';
    }

    for (final segment in rawCookie.split(';')) {
      final eqIndex = segment.indexOf('=');
      if (eqIndex <= 0) {
        continue;
      }
      final name = segment.substring(0, eqIndex).trim();
      if (name != key) {
        continue;
      }
      final value = segment.substring(eqIndex + 1).trim();
      if (value.isNotEmpty) {
        return value;
      }
    }

    return '';
  }

  /// 解析 B 站发送弹幕接口的响应结果
  static LiveSendDanmakuResult parseSendDanmakuResponse(dynamic response) {
    // 校验响应结构与错误码类型
    if (response is! Map) {
      return LiveSendDanmakuResult.failed(message: '哔哩哔哩返回数据格式异常');
    }
    final code = asT<int?>(response['code']);
    if (code == null) {
      return LiveSendDanmakuResult.failed(message: '哔哩哔哩返回数据格式异常');
    }

    final messageText = response['message']?.toString().trim() ?? '';
    final msgText = response['msg']?.toString().trim() ?? '';
    final notice = messageText.isNotEmpty ? messageText : msgText;

    // 映射常见错误码
    if (code == -101) {
      return LiveSendDanmakuResult.needLogin(
        message: '哔哩哔哩登录已失效，请重新登录',
        errorCode: -101,
      );
    }
    if (code == -111) {
      return LiveSendDanmakuResult.needLogin(
        message: '哔哩哔哩安全校验（CSRF）未通过，请重新登录',
        errorCode: -111,
      );
    }
    if (code == 10031) {
      return LiveSendDanmakuResult.rateLimited(
        message: '发送频率过快，请稍后再试',
        errorCode: 10031,
        cooldownMs: 3000,
      );
    }
    if (code == 1003212) {
      return LiveSendDanmakuResult.rejected(
        message: '弹幕超出当前直播间字数限制',
        errorCode: 1003212,
      );
    }
    if (code != 0) {
      return LiveSendDanmakuResult.rejected(
        message: notice.isNotEmpty ? notice : '弹幕发送被平台拒绝（错误码：$code）',
        errorCode: code,
      );
    }

    // code == 0 时仍需检查静默拦截提示（message / msg）
    final silentNotice = notice;
    if (silentNotice.isEmpty) {
      return LiveSendDanmakuResult.success(cooldownMs: 1500);
    }
    if (silentNotice == 'msg in 1s' || silentNotice == 'f') {
      return LiveSendDanmakuResult.rateLimited(
        message: '发送间隔过短，请稍后再试',
        errorCode: 0,
        cooldownMs: 2000,
      );
    }
    if (silentNotice == 'msg repeat') {
      return LiveSendDanmakuResult.rejected(
        message: '弹幕内容与近期发言重复，已被平台拦截',
        errorCode: 0,
      );
    }
    if (silentNotice == 'max limit exceeded') {
      return LiveSendDanmakuResult.rejected(
        message: '弹幕触发平台发言上限限制，未上屏',
        errorCode: 0,
      );
    }
    if (silentNotice == 'k') {
      return LiveSendDanmakuResult.rejected(
        message: '弹幕包含屏蔽词，未上屏',
        errorCode: 0,
      );
    }
    return LiveSendDanmakuResult.rejected(
      message: '弹幕已被平台过滤（$silentNotice）',
      errorCode: 0,
    );
  }

  @override
  Future<LiveSendDanmakuResult> sendDanmaku({
    required LiveRoomDetail detail,
    required String message,
  }) async {
    // 1. 校验房间号与弹幕内容合法性
    final roomId = detail.roomId.trim();
    if (roomId.isEmpty) {
      return LiveSendDanmakuResult.rejected(message: '直播间信息异常，无法发送弹幕');
    }

    final text = message.trim();
    if (text.isEmpty) {
      return LiveSendDanmakuResult.rejected(message: '弹幕内容不能为空');
    }
    if (_controlCharRegExp.hasMatch(text)) {
      return LiveSendDanmakuResult.rejected(message: '弹幕内容包含非法控制字符');
    }
    if (text.runes.length > maxDanmakuLength) {
      return LiveSendDanmakuResult.rejected(
        message: '弹幕内容超出 $maxDanmakuLength 字限制',
      );
    }

    // 2. 校验登录凭证（SESSDATA 与 bili_jct）
    final sessData = extractCookieValue(cookie, 'SESSDATA');
    if (sessData.isEmpty) {
      return LiveSendDanmakuResult.needLogin(message: '请先登录哔哩哔哩账号');
    }
    final biliJct = extractCookieValue(cookie, 'bili_jct');
    if (biliJct.isEmpty) {
      return LiveSendDanmakuResult.needLogin(
        message: '哔哩哔哩登录凭证缺少 bili_jct，请重新登录',
      );
    }

    // 3. 组装表单与请求头并调用发送接口
    final formData = <String, String>{
      'roomid': roomId,
      'msg': text,
      'rnd': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
      'fontsize': '25',
      'color': '16777215',
      'mode': '1',
      'bubble': '0',
      'room_type': '0',
      'jumpfrom': '0',
      'statistics': '{"appId":100,"platform":5}',
      'csrf': biliJct,
      'csrf_token': biliJct,
    };

    try {
      final headers = <String, String>{
        ...await getHeader(),
        'origin': 'https://live.bilibili.com',
        'referer': 'https://live.bilibili.com/$roomId',
      };
      final response = await HttpClient.instance.postJson(
        'https://api.live.bilibili.com/msg/send',
        data: formData,
        header: headers,
        formUrlEncoded: true,
      );

      // 4. 解析服务端业务响应
      return parseSendDanmakuResponse(response);
    } on CoreError catch (e) {
      // 5. 处理网络层 HTTP 状态错误（避免记录敏感凭证）
      CoreLog.error(e);
      if (e.statusCode == 429) {
        return LiveSendDanmakuResult.rateLimited(
          message: '请求过于频繁，请稍后再试',
          errorCode: 429,
          cooldownMs: 3000,
        );
      }
      if (e.statusCode == 403) {
        return LiveSendDanmakuResult.rejected(
          message: '请求被平台拒绝，请检查账号或直播间限制',
          errorCode: 403,
        );
      }
      return LiveSendDanmakuResult.failed(
        message: e.toString().isNotEmpty ? e.toString() : '弹幕发送失败，请稍后重试',
        errorCode: e.statusCode != 0 ? e.statusCode : null,
      );
    } catch (e) {
      CoreLog.error(e);
      return LiveSendDanmakuResult.failed(message: '弹幕发送失败，请稍后重试');
    }
  }
}
