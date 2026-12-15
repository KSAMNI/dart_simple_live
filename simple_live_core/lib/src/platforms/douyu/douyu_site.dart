import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_utils.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_message_sender.dart';

class DouyuSite implements LiveSite {
  @override
  String id = "douyu";

  @override
  String name = "斗鱼直播";

  String _cookie = '';

  String _dy_did = '';

  String _ltp0 = '';

  @override
  LiveDanmaku getDanmaku() => DouyuDanmaku();

  @override
  Future<List<LiveCategory>> getCategories() async {
    List<LiveCategory> categories = [];
    var result = await HttpClient.instance.getJson("https://m.douyu.com/api/cate/list");
    var subCateList = result["data"]["cate2Info"] as List;
    for (var item in result["data"]["cate1Info"]) {
      var cate1Id = item["cate1Id"];
      var cate1Name = item["cate1Name"];
      List<LiveSubCategory> subCategories = [];
      subCateList.where((x) => x["cate1Id"] == cate1Id).forEach((element) {
        subCategories.add(LiveSubCategory(
          pic: element["icon"],
          id: element["cate2Id"].toString(),
          parentId: cate1Id.toString(),
          name: element["cate2Name"].toString(),
        ));
      });
      categories.add(
        LiveCategory(
          id: cate1Id.toString(),
          name: cate1Name.toString(),
          children: subCategories,
        ),
      );
    }
    // 根据ID排序
    categories.sort((a, b) => int.parse(a.id).compareTo(int.parse(b.id)));

    return categories;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/gapi/rkc/directory/mixList/2_${category.id}/$page",
      queryParameters: {},
    );

    var items = <LiveRoomItem>[];
    for (var item in result['data']['rl']) {
      if (item["type"] != 1) {
        continue;
      }
      var roomItem = LiveRoomItem(
        cover: item['rs16'].toString(),
        online: item['ol'],
        roomId: item['rid'].toString(),
        title: item['rn'].toString(),
        userName: item['nn'].toString(),
      );
      items.add(roomItem);
    }
    var hasMore = page < result['data']['pgcnt'];
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async {
    var data = await DouyuUtils.sign(detail.roomId, cookie: _cookie);
    List<LivePlayQuality> qualities = [];
    var result = await HttpClient.instance.postJson(
      "https://www.douyu.com/lapi/live/getH5PlayV1/${detail.roomId}",
      data: data,
      formUrlEncoded: true,
      header: DouyuUtils.requestHeader(roomId: detail.roomId, cookie: _cookie),
    );

    var cdns = <String>[];
    for (var item in result["data"]["cdnsWithName"]) {
      cdns.add(item["cdn"].toString());
    }

    // 如果cdn以scdn开头，将其放到最后
    cdns.sort((a, b) {
      if (a.startsWith("scdn") && !b.startsWith("scdn")) {
        return 1;
      } else if (!a.startsWith("scdn") && b.startsWith("scdn")) {
        return -1;
      }
      return 0;
    });

    for (var item in result["data"]["multirates"]) {
      qualities.add(LivePlayQuality(
        quality: item["name"].toString(),
        data: DouyuPlayData(item["rate"], cdns),
      ));
    }
    return qualities;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async {
    var data = quality.data as DouyuPlayData;

    List<String> urls = [];
    for (var item in data.cdns) {
      var url = await getPlayUrl(detail.roomId, data.rate, item);
      if (url.isNotEmpty) {
        // if expire=300 and cdn is ws then add &expire=0
        // user must be live in oversea
        // cookie is better, cookie needs refreshed every 7 days
        if (url.contains('expire=300') && url.contains('fcdn=ws')) {
          url = '$url&expire=0';
        }
        urls.add(url);
      }
    }
    return LivePlayUrl(urls: urls);
  }

  Future<String> getPlayUrl(String roomId, int rate, String cdn) async {
    var sign = await DouyuUtils.sign(roomId, rate: rate, cdn: cdn, cookie: _cookie);
    var result = await HttpClient.instance.postJson(
      "https://www.douyu.com/lapi/live/getH5PlayV1/$roomId",
      data: sign,
      formUrlEncoded: true,
      header: DouyuUtils.requestHeader(roomId: roomId, cookie: _cookie),
    );

    return "${result["data"]["rtmp_url"]}/${HtmlUnescape().convert(result["data"]["rtmp_live"].toString())}";
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/weblist/apinc/allpage/6/$page",
      queryParameters: {},
    );

    var items = <LiveRoomItem>[];
    for (var item in result['data']['rl']) {
      if (item["type"] != 1) {
        continue;
      }
      var roomItem = LiveRoomItem(
        cover: item['rs16'].toString(),
        online: item['ol'],
        roomId: item['rid'].toString(),
        title: item['rn'].toString(),
        userName: item['nn'].toString(),
      );
      items.add(roomItem);
    }
    var hasMore = page < result['data']['pgcnt'];
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    Map roomInfo = await _getRoomInfo(roomId);
    // 分类：cate2_id 与分类浏览接口（cate2Info.cate2Id）保持一致，名称需反查
    var cate2Id = roomInfo["cate2_id"]?.toString() ?? "";
    var cate1Id = roomInfo["cate1_id"]?.toString() ?? "";
    if (cate2Id.isNotEmpty) {
      await _loadCateNameCache();
    }

    return LiveRoomDetail(
      cover: roomInfo["room_pic"].toString(),
      online: int.tryParse(roomInfo["room_biz_all"]["hot"].toString()) ?? 0,
      roomId: roomInfo["room_id"].toString(),
      title: roomInfo["room_name"].toString(),
      userName: roomInfo["owner_name"].toString(),
      userAvatar: roomInfo["owner_avatar"].toString(),
      introduction: roomInfo["show_details"].toString(),
      notice: "",
      status: roomInfo["show_status"] == 1 && roomInfo["videoLoop"] != 1 && !roomInfo["room_name"].startsWith("【回放】"),
      danmakuData: roomInfo["room_id"].toString(),
      data: "",
      url: "https://www.douyu.com/$roomId",
      isRecord: roomInfo["videoLoop"] == 1,
      categoryId: cate2Id.isEmpty ? null : cate2Id,
      categoryName: _cate2NameCache[cate2Id],
      parentCategoryName: _cate1NameCache[cate1Id],
    );
  }

  // 斗鱼房间信息只带 cate1_id / cate2_id，分类名需要从分类接口反查（带缓存 + single-flight）
  static final Map<String, String> _cate1NameCache = {};
  static final Map<String, String> _cate2NameCache = {};
  static bool _cateNameCacheLoaded = false;
  static Future<void>? _cateNameCacheFuture;

  Future<void> _loadCateNameCache({Duration? timeout}) async {
    if (_cateNameCacheLoaded) {
      return;
    }
    _cateNameCacheFuture ??= _fetchCateNameCache(timeout: timeout).whenComplete(() {
      _cateNameCacheFuture = null;
    });
    await _cateNameCacheFuture;
  }

  Future<void> _fetchCateNameCache({Duration? timeout}) async {
    try {
      var result = await HttpClient.instance.getJson(
        "https://m.douyu.com/api/cate/list",
        timeout: timeout,
      );
      for (var item in result["data"]["cate1Info"]) {
        _cate1NameCache[item["cate1Id"].toString()] = item["cate1Name"].toString();
      }
      for (var item in result["data"]["cate2Info"]) {
        _cate2NameCache[item["cate2Id"].toString()] = item["cate2Name"].toString();
      }
      _cateNameCacheLoaded = true;
    } catch (e) {
      CoreLog.error(e);
    }
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) async {
    var did = DouyuUtils.generateRandomString(32);
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/search/api/searchShow",
      queryParameters: {
        "kw": keyword,
        "page": page,
        "pageSize": 20,
      },
      header: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.51',
        'referer': 'https://www.douyu.com/search/',
        'Cookie': 'dy_did=$did;acf_did=$did'
      },
    );
    if (result['error'] != 0) {
      throw Exception(result['msg']);
    }
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["relateShow"]) {
      var roomItem = LiveRoomItem(
        roomId: item["rid"].toString(),
        title: item["roomName"].toString(),
        cover: item["roomSrc"].toString(),
        userName: item["nickName"].toString(),
        online: parseHotNum(item["hot"].toString()),
      );
      items.add(roomItem);
    }
    var hasMore = result["data"]["relateShow"].isNotEmpty;
    return LiveSearchRoomResult(hasMore: hasMore, items: items);
  }

  Future<Map> _getRoomInfo(String roomId, {Duration? timeout}) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/betard/$roomId",
      queryParameters: {},
      header: {
        'referer': 'https://www.douyu.com/$roomId',
        'user-agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.43',
      },
      timeout: timeout,
    );
    Map roomInfo;
    if (result is String) {
      roomInfo = json.decode(result)["room"];
    } else {
      roomInfo = result["room"];
    }
    return roomInfo;
  }



  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) async {
    var did = DouyuUtils.generateRandomString(32);
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/search/api/searchUser",
      queryParameters: {
        "kw": keyword,
        "page": page,
        "pageSize": 20,
        "filterType": 1,
      },
      header: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.51',
        'referer': 'https://www.douyu.com/search/',
        'Cookie': 'dy_did=$did;acf_did=$did'
      },
    );

    var items = <LiveAnchorItem>[];
    for (var item in result["data"]["relateUser"]) {
      var liveStatus = (int.tryParse(item["anchorInfo"]["isLive"].toString()) ?? 0) == 1;
      var roomType = (int.tryParse(item["anchorInfo"]["roomType"].toString()) ?? 0);
      var roomItem = LiveAnchorItem(
        roomId: item["anchorInfo"]["rid"].toString(),
        avatar: item["anchorInfo"]["avatar"].toString(),
        userName: item["anchorInfo"]["nickName"].toString(),
        liveStatus: liveStatus && roomType == 0,
      );
      items.add(roomItem);
    }
    var hasMore = result["data"]["relateUser"].isNotEmpty;
    return LiveSearchAnchorResult(hasMore: hasMore, items: items);
  }

  @override
  bool get supportsBatchRoomStatus => false;

  @override
  Future<LiveRoomStatus> getRoomStatus({
    required String roomId,
    Duration? timeout,
  }) async {
    final roomInfo = await _getRoomInfo(roomId, timeout: timeout);
    final cate2Id = roomInfo["cate2_id"]?.toString() ?? "";
    if (cate2Id.isNotEmpty) {
      await _loadCateNameCache(timeout: timeout);
    }
    final roomName = roomInfo["room_name"]?.toString() ?? "";
    final isLive = roomInfo["show_status"] == 1 &&
        roomInfo["videoLoop"] != 1 &&
        !roomName.startsWith("【回放】");
    return LiveRoomStatus(
      roomId: roomId,
      realRoomId: roomInfo["room_id"]?.toString() ?? roomId,
      status: isLive,
      title: roomName,
      cover: isLive ? (roomInfo["room_pic"]?.toString() ?? "") : "",
      online: int.tryParse(roomInfo["room_biz_all"]?["hot"]?.toString() ?? "") ?? 0,
      categoryId: cate2Id.isEmpty ? null : cate2Id,
      categoryName: _cate2NameCache[cate2Id],
    );
  }

  @override
  Future<Map<String, LiveRoomStatus>> getRoomsStatus({
    required List<String> roomIds,
    Duration? timeout,
  }) async {
    return <String, LiveRoomStatus>{};
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    var roomInfo = await _getRoomInfo(roomId);
    return roomInfo["show_status"] == 1 && roomInfo["videoLoop"] != 1 && !roomInfo["room_name"].startsWith("【回放】");
  }

  int parseHotNum(String hn) {
    try {
      var num = double.parse(hn.replaceAll("万", ""));
      if (hn.contains("万")) {
        num *= 10000;
      }
      return num.round();
    } catch (_) {
      return -999;
    }
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({required String roomId}) {
    //尚不支持
    return Future.value([]);
  }


  @override
  Future<void> setSiteAttrs(String data) async {
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(data) as Map<String, dynamic>;
    } catch (e) {
      return;
    }

    if (map.containsKey('cookie')) {
      final rawCookie = map['cookie']?.toString() ?? '';
      _cookie = rawCookie.trim().isEmpty ? '' : rawCookie;
    }
    if (map.containsKey('dy_did')) {
      final rawDid = map['dy_did']?.toString() ?? '';
      _dy_did = rawDid.trim().isEmpty ? '' : rawDid;
      if (_dy_did.isNotEmpty) {
        DouyuUtils.setDyDid(_dy_did);
      }
    }
    if (map.containsKey('LTP0')) {
      final rawLtp0 = map['LTP0']?.toString() ?? '';
      _ltp0 = rawLtp0.trim().isEmpty ? '' : rawLtp0;
    }
  }

  @override
  Future<AccountInfo> getAccountInfo({required String credential}) async {
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(credential) as Map<String, dynamic>;
    } catch (_) {
      return AccountInfo();
    }

    // 步骤 1：按需刷新 Cookie，同时保留已有效的 WebView 登录态
    final dyDid = map['dy_did']?.toString() ?? '';
    final ltp0 = map['LTP0']?.toString() ?? '';
    final cookie = map['cookie']?.toString() ?? '';
    final newCredential = await DouyuUtils.refreshCookie(
      did: dyDid,
      ltp0: ltp0,
      cookie: cookie,
    );

    final newCookie = newCredential['cookie']?.toString() ?? '';
    if (newCookie.isEmpty) {
      return AccountInfo();
    }

    // 步骤 2：调用官方成员接口权威核对登录态并提取昵称与头像
    final member = await DouyuUtils.fetchMemberInfo(newCookie);
    if (member == null) {
      return AccountInfo(isValid: false);
    }

    // 步骤 3：组装用户信息（接口字段优先，缺失时回退 Cookie 字段并防止拼接非法头像路径）
    final memberUid = member['uid']?.trim() ?? '';
    final uid = memberUid.isNotEmpty
        ? memberUid
        : DouyuUtils.pickCookie(newCookie, 'acf_uid');

    final memberName = member['nickname']?.trim() ?? '';
    final cookieName = _safeDecodeComponent(
      DouyuUtils.pickCookie(newCookie, 'acf_nickname'),
    );
    final name = memberName.isNotEmpty
        ? memberName
        : (cookieName.isNotEmpty ? cookieName : '斗鱼用户');

    final memberAvatar = member['avatar']?.trim() ?? '';
    final rawAvatar = _safeDecodeComponent(
      DouyuUtils.pickCookie(newCookie, 'acf_avatar'),
    );
    final avatar = memberAvatar.isNotEmpty
        ? memberAvatar
        : (rawAvatar.isNotEmpty ? '${rawAvatar}middle.jpg' : '');

    // 步骤 4：回写最新凭证到站点内部状态并返回有效账号信息
    final encodedCredential = jsonEncode(newCredential);
    await setSiteAttrs(encodedCredential);
    return AccountInfo(
      uid: uid,
      name: name,
      avatar: avatar,
      credential: encodedCredential,
      isValid: true,
    );
  }

  /// 安全解码 URL 编码文本，异常时返回原始去空白文本
  String _safeDecodeComponent(String value) {
    if (value.isEmpty) return '';
    try {
      return Uri.decodeComponent(value).trim();
    } catch (_) {
      return value.trim();
    }
  }

  @override
  Future<QRCode> getQRCode() async {
    var didRes = await HttpClient.instance.getText(
      'https://passport.douyu.com/lapi/did/api/get',
      queryParameters: {'client_id': '1', 'callback': 'cb'},
      header: DouyuUtils.requestHeader(isLogin: true),
    );
    var text = (didRes).trim();
    if (text.isNotEmpty && !text.startsWith('{')) {
      final start = text.indexOf('(');
      final end = text.lastIndexOf(')');
      if (start != -1 && end > start) {
        text = text.substring(start + 1, end).trim();
      }
    }
    _dy_did = (jsonDecode(text) as Map<String, dynamic>)['data']['did'] ?? '10000000000000000000000000001501';
    DouyuUtils.setDyDid(_dy_did);
    var result = await HttpClient.instance.postJson(
      'https://passport.douyu.com/scan/generateCode',
      data: {'client_id': '1', 'isMultiAccount': '0'},
      formUrlEncoded: true,
      header: DouyuUtils.requestHeader(isLogin: true),
    );
    if (result["error"] != 0) {
      throw result["data"];
    }
    QRCode qrCode = QRCode(
      expireAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
      key: result["data"]["code"],
      url: result["data"]["url"],
    );
    return qrCode;
  }

  @override
  Future<QRPollResult> getQRPollResult({required String qrcodeKey}) async {
    var pollHeader = DouyuUtils.requestHeader(isLogin: true);
    pollHeader['X-Requested-With'] = 'XMLHttpRequest';
    var resp = await HttpClient.instance.getResponse(
      'https://passport.douyu.com/japi/scan/auth',
      responseType: ResponseType.json,
      queryParameters: {
        'code': qrcodeKey,
        'time': DateTime.now().millisecondsSinceEpoch.toString(),
      },
      header: pollHeader,
    );
    QRPollResult qrPollResult = QRPollResult(status: QRStatus.failed);
    var resData = resp.data;
    switch (resData['error']) {
      case -2:
        qrPollResult.status = QRStatus.unscanned;
        qrPollResult.message = resData['msg'];
      case 1:
        qrPollResult.status = QRStatus.scanned;
        qrPollResult.message = resData['msg'];
      case -1:
        qrPollResult.status = QRStatus.expired;
        qrPollResult.message = resData['msg'];
      case 0:
        final url = resData['data']?['url'] as String?;
        if (url == null || url.isEmpty) {
          throw StateError('斗鱼未返回登录确认地址');
        }
        // 这里就会下发 set-cookie lip0 通过 refreshCookie获取最新cookie
        // cookie-jar maybe better
        var pollCookie = resp.headers['set-cookie']!;
        final ltp0 = DouyuUtils.pickSetCookie(pollCookie, 'LTP0');
        var newCookie = await DouyuUtils.getNewCookies(did: _dy_did, ltp0: ltp0, cookie: _cookie);
        // 拼装一下
        final Map<String, dynamic> credentialJson = {'dy_did': _dy_did, 'LTP0': ltp0, 'cookie': newCookie};
        qrPollResult.credential = jsonEncode(credentialJson);
        qrPollResult.status = QRStatus.scanned;
      default:
        throw StateError('斗鱼暂时无法确认登录，请刷新重试');
    }
    return qrPollResult;
  }

  @override
  bool get supportsSendDanmaku => true;

  @override
  int get maxDanmakuLength => 50;

  @override
  Future<LiveSendDanmakuResult> sendDanmaku({
    required LiveRoomDetail detail,
    required String message,
  }) async {
    return DouyuMessageSender.send(
      roomId: detail.roomId,
      message: message,
      cookie: _cookie,
      fallbackDid: _dy_did,
    );
  }
}

class DouyuPlayData {
  final int rate;
  final List<String> cdns;

  DouyuPlayData(this.rate, this.cdns);
}
