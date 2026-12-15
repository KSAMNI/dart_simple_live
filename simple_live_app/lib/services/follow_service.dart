import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:fractional_indexing_dart/fractional_indexing_dart.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pinyin/pinyin.dart';
import 'package:pool/pool.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/extensions/duration_2_str_utils.dart';
import 'package:simple_live_app/app/utils/dynamic_sort.dart';
import 'package:simple_live_app/app/utils/extensions/string_normalizer.dart';
import 'package:simple_live_app/models/db/follow_snapshot.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:synchronized/synchronized.dart';

class FollowService extends GetxService {
  StreamSubscription<dynamic>? subscription;

  static FollowService get instance => Get.find<FollowService>();

  final StreamController _updatedListController = StreamController.broadcast();

  Stream get updatedListStream => _updatedListController.stream;

  /// 关注用户列表
  RxList<FollowUser> followList = RxList<FollowUser>();

  /// 休眠用户列表
  RxList<FollowUser> dormantFollowList = RxList<FollowUser>();

  /// 直播中的用户列表
  RxList<FollowUser> liveList = RxList<FollowUser>();

  /// 未直播的用户列表
  RxList<FollowUser> notLiveList = RxList<FollowUser>();

  /// 用户自定义的tag
  RxList<FollowUserTag> followTagList = RxList<FollowUserTag>();

  /// 当前tag的用户列表
  RxList<FollowUser> curTagFollowList = RxList<FollowUser>();

  /// 线程安全
  final _lock = Lock();

  /// 已经更新状态的数量
  var updatedCount = 0;

  /// 是否正在更新
  var updating = false.obs;

  Timer? updateTimer;
  Timer? _warmStartTimer;
  Future<void>? _refreshingFuture;

  /// 当前正在执行的刷新是否为强制刷新（用于避免重复排队全量刷新）
  bool _runningRefreshForce = false;

  /// 刷新进行中收到的手动强制刷新请求（待当前刷新结束后补跑，避免被单飞吞掉）
  bool _hasPendingForceRefresh = false;
  List<FollowUser>? _pendingForceTargetUsers;

  /// 本次刷新中分类发生变化的关注项，刷新结束后统一批量写库
  final Set<FollowUser> _dirtyFollows = {};

  /// 冷启动恢复快照的时间；用于首次刷新时延迟后台静默刷新
  DateTime? _snapshotRecoveredAt;

  final Random _random = Random();

  /// 每个关注项最近一次成功获取状态的时间（用于非强制刷新冷却）
  final Map<String, DateTime> _lastSuccessCheckedAt = {};

  static const Duration _statusRequestTimeout = Duration(seconds: 8);
  static const Duration _checkCooldown = Duration(seconds: 30);

  /// 冷启动恢复快照后，延迟多久再发起后台静默刷新
  static const Duration _warmStartRefreshDelay = Duration(seconds: 3);

  /// 恢复快照后多久内的首次刷新视为冷启动首刷
  static const Duration _warmStartWindow = Duration(seconds: 2);

  int _totalToUpdate = 0;

  int _refreshCycle = 0;

  /// 正在执行自动归类（防止 setFollowTag -> addFollow -> applyAutoTag 递归）
  bool _autoTagging = false;
  @override
  Future<void> onInit() async {
    subscription = EventBus.instance.listen(Constant.kUpdateFollow, (data) {
      if (data is History) {
        updateFollowHistory(data);
      } else {
        loadData(updateStatus: false);
      }
    });
    await initFollowList();
    initTimer();
    cleanupTombstones();
    super.onInit();
  }

  Future<void> updateTagName(FollowUserTag followUserTag, String newTagName) async {
    final FollowUserTag newTag = followUserTag.copyWith(tag: newTagName);
    updateFollowUserTag(newTag);
    // update item's tag when update tagName
    for (var i in newTag.userId) {
      var follow = DBService.instance.followBox.get(i);
      if (follow != null) {
        follow.tag = newTagName;
        await addFollow(follow);
      }
    }
  }

  Future<void> updateFollowUserTag(FollowUserTag tag) async {
    if (tag.tag == '全部') {
      return;
    }
    await DBService.instance.updateFollowTag(tag);
    // 查找并修改
    var index = followTagList.indexWhere((oTag) => oTag.id == tag.id);
    followTagList[index] = tag;
  }

  Future<void> addFollowUserTag(String tag) async {
    // 判断待添加tag是否已存在，存在则return
    if (followTagList.any((item) => item.tag == tag)) {
      SmartDialog.showToast("标签名重复，修改失败");
      return;
    }
    FollowUserTag item = await DBService.instance.addFollowTag(tag);
    followTagList.add(item);
  }

  Future removeFollowUserTag(FollowUserTag tag) async {
    // 先移除标签，避免随后的自动归类把关注又归回该标签
    followTagList.remove(tag);
    await DBService.instance.deleteFollowTag(tag.id);
    // 将tag下的所有follow设置为全部
    for (var i in tag.userId) {
      var follow = DBService.instance.followBox.get(i);
      if (follow != null) {
        follow.tag = "全部";
        await FollowService.instance.addFollow(follow);
      }
    }
  }

  // 获取用户自定义标签列表
  void getAllTagList() {
    var list = DBService.instance.getFollowTagList();
    followTagList.assignAll(list);
  }

  /// 获取包含“全部”的标签选项列表
  List<FollowUserTag> getTagOptionsWithAll() {
    return [
      FollowUserTag(id: '0', tag: '全部', userId: []),
      ...followTagList,
    ];
  }

  /// 为关注项设置标签（统一逻辑）
  Future<void> setFollowTag(FollowUser item, FollowUserTag targetTag, {bool manual = true}) async {
    // 当前标签对象（可能为“全部”且不在 followTagList 中）
    FollowUserTag? currentTag;
    if (item.tag != '全部') {
      for (final t in followTagList) {
        if (t.tag == item.tag) {
          currentTag = t;
          break;
        }
      }
    }

    // 从旧标签移除
    if (currentTag != null) {
      currentTag.userId.remove(item.id);
      DBService.instance.updateFollowTag(currentTag);
    }

    // 添加到新标签（跳过“全部”）
    if (targetTag.tag != '全部') {
      // targetTag来源于UI选项，需定位真实对象
      FollowUserTag? tar;
      for (final t in followTagList) {
        if (t.tag == targetTag.tag) {
          tar = t;
          break;
        }
      }
      if (tar != null) {
        tar.userId.addIf(!tar.userId.contains(item.id), item.id);
        DBService.instance.updateFollowTag(tar);
      }
    }

    // 更新FollowUser本身
    item.tag = targetTag.tag;
    // 用户手动设置标签后，不再参与自动归类
    if (manual) {
      item.tagLocked = true;
    }
    await addFollow(item);
  }

  void filterDataByTag(FollowUserTag tag,{bool hideOffline = false}) {
    // 清空curTagFollowList
    curTagFollowList.clear();
    if (tag.tag == "全部") {
      curTagFollowList.assignAll(followList);
    } else if (tag.tag == "直播中") {
      curTagFollowList.assignAll(liveList);
    } else if (tag.tag == "未开播") {
      curTagFollowList.assignAll(notLiveList);
    } else { // tags from user
      final followById = {for (final x in followList) x.id: x};
      final seenIds = <String>{};
      final cleanedIds = <String>[];
      var tagDirty = false;
      for (final id in tag.userId) {
        final follow = followById[id];
        if (follow == null || !seenIds.add(id)) {
          tagDirty = true;
          continue;
        }
        cleanedIds.add(id);
        curTagFollowList.add(follow);
      }
      // 清理已取关或重复的 userId
      if (tagDirty) {
        tag.userId
          ..clear()
          ..addAll(cleanedIds);
        DBService.instance.updateFollowTag(tag);
      }
      listSortByMethod(curTagFollowList, AppSettingsController.instance.followSortMethod.value);
    }
    if (hideOffline && tag.tag != "未开播") {
      curTagFollowList.retainWhere((user) => user.liveStatus.value == 2);
    }
  }

  void updateFollowTagOrder(FollowUserTag oldTag, FollowUserTag newTag) {
    // 改变先落库再读库最后更新ui，这中间需要同步等待，数据流程糟糕，开发心智负担重
    // 内存优先：实现外表操作结束后异步落库，多写代码 但逻辑较为简单
    followTagList.removeWhere((x) => x.id == oldTag.id);
    followTagList.add(newTag);
    // hive 以 id排序，额外进行排序操作
    followTagList.sort((tagA, tagB) => tagA.id.compareTo(tagB.id));

    DBService.instance.deleteFollowTag(oldTag.id);
    DBService.instance.updateFollowTag(newTag);
  }

  // 添加关注
  Future<void> addFollow(FollowUser follow) async {
    // follow变动过程中romanName统一变化
    String romanName = "";
    if (follow.remark != null && follow.remark!.isNotEmpty) {
      romanName = PinyinHelper.getShortPinyin(follow.romanName!);
    } else {
      romanName = PinyinHelper.getShortPinyin(follow.userName);
    }
    follow.romanName = romanName.normalize();
    // 重新关注时清除墓碑标记
    follow.deleted = false;
    follow.updateTime = 0;
    // 自动归类（方案A：未手动设置过标签时，按平台分类自动归入绑定标签）
    if (!_autoTagging) {
      await applyAutoTag(follow);
    }

    // 更新标签归属
    if (follow.tag != '全部') {
      FollowUserTag? tagObj = followTagList.firstWhereOrNull((t) => t.tag == follow.tag);
      if (tagObj != null) {
        // 自刷新和迁移逻辑一致：彻底去重后追加
        tagObj.userId.removeWhere((id) => id == follow.id);
        tagObj.userId.add(follow.id);
        await updateFollowUserTag(tagObj);
      }
    }

    // live_room_controller.add 已同步history
    // db.add 其实是update会直接更新数据，所以外表也应该实现此功能：有则更，无则添加
    int index = followList.indexWhere((f) => f.id == follow.id);
    if (index != -1) {
      followList[index] = follow;
    } else {
      followList.add(follow);
    }
    liveListSort(); // 每次数据操作后外表进行业务刷新
    await DBService.instance.addFollow(follow);
  }

  // 取消关注（墓碑机制）
  Future<void> removeFollowUser(String id) async {
    // 存储在线状态，数据修改应followList外表和followBox内表保持同步
    // 后续业务逻辑中，将规避直接业务在数据库上操作，落库操作只执行一次
    // 从而规避业务逻辑直读数据库导致的数据混乱
    FollowUser follow = followList.firstWhere((x) => x.id == id);
    followList.removeWhere((x) => x.id == id);
    // 取消关注同时删除用户自定义tag中的关注id
    if (follow.tag != "全部") {
      // 对象引用会直接修改数据无需额外操作
      var tag = followTagList.firstWhereOrNull((tag) => tag.tag == follow.tag);
      if (tag != null) {
        tag.userId.remove(follow.id);
        await FollowService.instance.updateFollowUserTag(tag);
      }
    }
    liveListSort();
    // 设置墓碑标记，而非直接删除记录
    follow.deleted = true;
    follow.updateTime = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await DBService.instance.addFollow(follow);
  }

  // 判断关注是否存在
  bool getFollowExist(String id) {
    return DBService.instance.getFollowExist(id);
  }

  // 更新关注的历史记录
  Future<void> updateFollowHistory(History history) async {
    var follow = followList.where((follow) => follow.id == history.id).firstOrNull;
    if (follow == null) {
      return;
    } else {
      // sync watch-part between history and follow
      follow.syncDuration = history.syncDuration;
      follow.watchDuration = history.watchDuration;
      follow.watchDurationSec = history.watchDuration!.toDuration().inSeconds;
      await addFollow(follow);
    }
    Log.i("已更新当前播放的观看时长：${follow.watchDurationSec}");
  }

  void initTimer() {
    if (AppSettingsController.instance.autoUpdateFollowEnable.value) {
      updateTimer?.cancel();
      _refreshCycle = 0;
      updateTimer = Timer.periodic(
        Duration(minutes: AppSettingsController.instance.autoUpdateFollowDuration.value),
        (timer) {
          CoreLog.i("Update Follow Timer - Cycle: $_refreshCycle");
          loadData(updateStatus: true, cycle: _refreshCycle, force: false);
          _refreshCycle = (_refreshCycle + 1) % 3; // 3-cycle rotation: Top 20% / Top 80% / All
        },
      );
    } else {
      updateTimer?.cancel();
    }
  }

  // 此操作只在初始化时调用一次
  Future<void> initFollowList() async {
    List<FollowUser> list = DBService.instance.getFollowList();

    if (list.isEmpty) {
      updating.value = false;
      followList.assignAll(list);
      liveList.clear();
      notLiveList.clear();
      _updatedListController.add(0);
      return;
    }
    var followSnapshot = AppSettingsController.instance.followSnapshot;
    bool followSnapshotEnable = AppSettingsController.instance.followSnapshotEnable.value;
    bool recoveredFromSnapshot = false;
    // SWR: 有效快照立即恢复用于秒开展示，不再跳过后续后台静默刷新
    if (followSnapshot != null &&
        followSnapshot.expireAt > DateTime.now().microsecondsSinceEpoch &&
        followSnapshotEnable) {
      final snapshotMap = {for (var item in followSnapshot.followSnapshotItems) item.id: item};
      for (var item in list) {
        final resItem = snapshotMap[item.id];
        if (resItem != null) {
          item.applySnapshot(resItem);
        }
      }
      recoveredFromSnapshot = true;
      _snapshotRecoveredAt = DateTime.now();
      Log.i("FollowService: follow-snapshot has recovered (SWR), expireAt: ${followSnapshot.expireAt}");
    }
    followList.assignAll(list);
    if (recoveredFromSnapshot) {
      liveListSort();
    }
    _buildDormantList();
    getAllTagList();
    if (recoveredFromSnapshot) {
      _updatedListController.add(0);
    }
  }

  /// 构建休眠用户列表
  void _buildDormantList() {
    final threshold = AppSettingsController.instance.dormancyThreshold.value;
    if (threshold <= 0) {
      dormantFollowList.clear();
      return;
    }
    final cutoff = DateTime.now().subtract(Duration(days: threshold)).millisecondsSinceEpoch ~/ 1000;
    dormantFollowList.assignAll(
      followList.where((u) => u.lastWatchTime! > 0 && u.lastWatchTime! < cutoff),
    );
  }

  /// 解冻：用户进入直播间时调用
  void resumeUser(String userId) {
    // 更新 lastWatchTime 如果已关注
    var follow = followList.firstWhereOrNull((u) => u.id == userId);
    if (follow != null) {
      follow.lastWatchTime = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      DBService.instance.addFollow(follow);
      // 从休眠列表移除
      dormantFollowList.removeWhere((u) => u.id == userId);
    }
  }

  /// 进房获取房间详情成功后，同步刷新对应关注项的内存状态与冷却时间
  void syncRoomDetailStatus(String siteId, String roomId, LiveRoomDetail detail) {
    final id = "${siteId}_$roomId";
    final follow = followList.firstWhereOrNull((u) => u.id == id) ??
        followList.firstWhereOrNull((u) => u.siteId == siteId && u.roomId == detail.roomId);
    if (follow == null) {
      return;
    }
    final status = LiveRoomStatus.fromDetail(detail, requestedRoomId: follow.roomId);
    final dirty = <FollowUser>{};
    _applyRoomStatus(follow, status, dirty: dirty);
    if (dirty.isNotEmpty) {
      DBService.instance.addFollow(follow);
      applyAutoTag(follow);
    }
    filterData();
  }

  /// 触发关注状态刷新。
  /// 默认立即返回、在后台渐进更新（卡片通过各自 Obx 逐个刷新），
  /// 需要等待整条刷新链路结束时可传 [awaitComplete] = true。
  /// 手动强制刷新若撞上正在进行的刷新，会排队到当前刷新结束后补跑一次，不再被单飞吞掉。
  Future<void> loadData({
    bool updateStatus = true,
    int? cycle,
    List<FollowUser>? targetUsers,
    bool force = true,
    bool awaitComplete = false,
  }) async {
    if (!updateStatus) {
      _updatedListController.add(0);
      return;
    }

    // 已有刷新在进行中：后台刷新复用当前这次，手动强制刷新排队补跑
    final running = _refreshingFuture;
    if (running != null) {
      // 正在进行的已是强制刷新时无需再排队一轮，复用当前这次即可
      if (force && !_runningRefreshForce) {
        _hasPendingForceRefresh = true;
        _pendingForceTargetUsers = targetUsers;
      }
      if (awaitComplete) {
        await running;
      }
      return;
    }

    final future = _runRefreshLoop(
      cycle: cycle,
      targetUsers: targetUsers,
      force: force,
    );
    _refreshingFuture = future;
    if (awaitComplete) {
      await future;
    }
  }

  /// 冷启动是否刚恢复了快照（只消费一次）
  bool consumeSnapshotWarmStart() {
    final recoveredAt = _snapshotRecoveredAt;
    if (recoveredAt == null) {
      return false;
    }
    _snapshotRecoveredAt = null;
    // 仅在恢复后很短时间内调用才视为冷启动首刷，避免误伤用户手动刷新
    return DateTime.now().difference(recoveredAt) <= _warmStartWindow;
  }

  /// 冷启动恢复快照后延迟发起后台静默刷新，避免启动即打满网络
  void scheduleWarmStartRefresh([Duration delay = _warmStartRefreshDelay]) {
    _warmStartTimer?.cancel();
    _warmStartTimer = Timer(delay, () {
      loadData(force: true);
    });
  }

  /// 刷新主循环：执行一轮刷新，并补跑排队中的手动强制刷新
  Future<void> _runRefreshLoop({
    int? cycle,
    List<FollowUser>? targetUsers,
    bool force = true,
  }) async {
    updating.value = true;
    _runningRefreshForce = force;
    try {
      await _startUpdateStatus(
        cycle: cycle,
        targetUsers: targetUsers,
        force: force,
      );
      // 刷新期间有手动强制刷新排队：当前这轮结束后立即补跑
      while (_hasPendingForceRefresh) {
        final pendingTargets = _pendingForceTargetUsers;
        _hasPendingForceRefresh = false;
        _pendingForceTargetUsers = null;
        _runningRefreshForce = true;
        await _startUpdateStatus(targetUsers: pendingTargets, force: true);
      }
    } catch (e) {
      Log.logPrint(e);
    } finally {
      _runningRefreshForce = false;
      updating.value = false;
      _refreshingFuture = null;
      // 尾部任务（写库、自动归类、快照）与刷新指示器解耦，不阻塞刷新完成
      unawaited(_runPostRefreshTasks());
    }
  }

  /// 刷新完成后的收尾任务：批量写库、自动归类、休眠解冻、保存快照
  Future<void> _runPostRefreshTasks() async {
    try {
      // 分类发生变化的关注项统一批量写库
      if (_dirtyFollows.isNotEmpty) {
        final dirty = _dirtyFollows.toList();
        _dirtyFollows.clear();
        await DBService.instance.followBox.putAll({
          for (final item in dirty) item.id: item,
        });
      }

      // 老数据补齐：顺手续上自动归类
      final tagChanged = await applyAutoTags();

      // 增量检查：自动解冻 lastWatchTime >= cutoff 的用户
      final threshold = AppSettingsController.instance.dormancyThreshold.value;
      if (threshold > 0 && dormantFollowList.isNotEmpty) {
        final cutoff = DateTime.now().subtract(Duration(days: threshold)).millisecondsSinceEpoch ~/ 1000;
        dormantFollowList.removeWhere((u) => u.lastWatchTime != null && u.lastWatchTime! >= cutoff);
      }

      // 保存状态快照
      final minutes = AppSettingsController.instance.autoUpdateFollowDuration.value;
      final expireAt = DateTime.now().add(Duration(minutes: minutes)).microsecondsSinceEpoch;
      await AppSettingsController.instance.setFollowSnapshot(
        FollowSnapshot(
          expireAt: expireAt,
          followSnapshotItems: followList.map((e) => e.toSnapshot()).toList(),
        ),
      );
      Log.i("FollowService: follow-snapshot has saved, time: ${DateTime.now()}");

      // 自动归类改动了标签归属时再刷新一次列表
      if (tagChanged) {
        filterData();
      }
    } catch (e) {
      Log.logPrint(e);
    }
  }

  /// 生成优先级排序副本（不原地修改 followList，避免破坏用户展示顺序）
  List<FollowUser> _buildPriorityOrderedList(List<FollowUser> source) {
    final historyList = DBService.instance.getHistories();
    final Map<String, int> historyRankMap = {for (var i = 0; i < historyList.length; i++) historyList[i].id: i};
    final int maxRank = historyList.isNotEmpty ? historyList.length : 1;

    int maxDurationSec = 1;
    for (var user in source) {
      if (user.watchDurationSec > maxDurationSec) {
        maxDurationSec = user.watchDurationSec;
      }
    }
    final double maxDurationInSeconds = maxDurationSec.toDouble();

    // 休眠用户 ID 集合
    final dormantIds = dormantFollowList.map((u) => u.id).toSet();
    final ordered = List<FollowUser>.from(source);

    // 简单线性加权组合算法：观看时长与最近观看权重一致，在线降权、离线增权、休眠置零
    ordered.sort((a, b) {
      const double wDuration = 0.5;
      const double wRecency = 0.5;
      const double wOnline = 0.3;
      const double wOffline = 1 - wOnline;

      double normDurationA = a.watchDurationSec.toDouble() / maxDurationInSeconds;
      int rankA = historyRankMap[a.id] ?? maxRank;
      double normRecencyA = (maxRank - rankA).toDouble() / maxRank;
      double wDormantA = dormantIds.contains(a.id) ? 0.0 : 1.0;
      double scoreA = ((wDuration * normDurationA) + (wRecency * normRecencyA)) *
          (a.liveStatus.value == 2 ? wOnline : wOffline) *
          wDormantA;

      double normDurationB = b.watchDurationSec.toDouble() / maxDurationInSeconds;
      int rankB = historyRankMap[b.id] ?? maxRank;
      double normRecencyB = (maxRank - rankB).toDouble() / maxRank;
      double wDormantB = dormantIds.contains(b.id) ? 0.0 : 1.0;
      double scoreB = ((wDuration * normDurationB) + (wRecency * normRecencyB)) *
          (b.liveStatus.value == 2 ? wOnline : wOffline) *
          wDormantB;

      return scoreB.compareTo(scoreA);
    });
    return ordered;
  }

  _PlatformFetchPolicy _policyForSite(String siteId, int userMaxConcurrency) {
    final maxCap = userMaxConcurrency.clamp(1, 12);
    switch (siteId) {
      case Constant.kBiliBili:
        return _PlatformFetchPolicy(
          batchSize: 30,
          batchConcurrency: min(maxCap, 2),
          singleConcurrency: min(maxCap, 4),
        );
      case Constant.kTwitch:
        return _PlatformFetchPolicy(
          batchSize: 10,
          batchConcurrency: min(maxCap, 2),
          singleConcurrency: min(maxCap, 3),
        );
      case Constant.kDouyu:
        return _PlatformFetchPolicy(
          singleConcurrency: min(maxCap, 5),
        );
      case Constant.kHuya:
        return _PlatformFetchPolicy(
          singleConcurrency: min(maxCap, 4),
        );
      case Constant.kDouyin:
        return _PlatformFetchPolicy(
          singleConcurrency: min(maxCap, 4),
          backoffMinMs: 150,
          backoffMaxMs: 350,
        );
      default:
        return _PlatformFetchPolicy(
          singleConcurrency: min(maxCap, 4),
        );
    }
  }

  Future<void> _startUpdateStatus({
    int? cycle,
    List<FollowUser>? targetUsers,
    bool force = true,
  }) async {
    List<FollowUser> candidates;
    if (targetUsers != null) {
      candidates = List<FollowUser>.from(targetUsers);
    } else {
      final totalUsers = followList.length;
      final douyinCount = followList.where((x) => x.siteId == Constant.kDouyin).length;

      // 大规模关注列表在定时刷新时采用 3 轮梯度更新：Top 20% -> Top 80% -> 全量 100%
      if (cycle != null && (totalUsers > 100 || douyinCount > 50)) {
        final ordered = _buildPriorityOrderedList(followList);
        final topNCount = (totalUsers * 0.2).round().clamp(1, totalUsers);
        final bottomNCount = (totalUsers * 0.2).round();
        final middlePartEndIndex = (totalUsers - bottomNCount).clamp(topNCount, totalUsers);
        if (cycle == 0) {
          candidates = ordered.sublist(0, topNCount);
          CoreLog.i("Update Follow: Cycle 0, updating top ${candidates.length}/$totalUsers users.");
        } else if (cycle == 1) {
          candidates = ordered.sublist(0, middlePartEndIndex);
          CoreLog.i("Update Follow: Cycle 1, updating top+middle ${candidates.length}/$totalUsers users.");
        } else {
          candidates = ordered;
          CoreLog.i("Update Follow: Cycle 2, updating all ${candidates.length}/$totalUsers users.");
        }
      } else {
        candidates = List<FollowUser>.from(followList);
        if (cycle != null) {
          CoreLog.i("Update Follow: List <= 100, updating all ${candidates.length} users.");
        }
      }
    }

    // 非强制刷新跳过 30 秒内刚成功查过的关注项
    final now = DateTime.now();
    final usersToUpdate = force
        ? candidates
        : candidates.where((u) {
            if (u.liveStatus.value <= 0) {
              return true;
            }
            final last = _lastSuccessCheckedAt[u.id];
            return last == null || now.difference(last) >= _checkCooldown;
          }).toList();
    _totalToUpdate = usersToUpdate.length;
    updatedCount = 0;

    if (_totalToUpdate == 0) {
      filterData();
      return;
    }

    // 重试上次获取失败的项时，先重置为读取中状态
    for (final user in usersToUpdate) {
      if (user.liveStatus.value == -1) {
        user.liveStatus.value = 0;
      }
    }

    final userMaxConcurrency = AppSettingsController.instance.updateFollowThreadCount.value;

    // 按平台分组，各平台完全并行、独立限流（互不阻塞）
    final groupedBySite = <String, List<FollowUser>>{};
    for (final user in usersToUpdate) {
      if (!Sites.allSites.containsKey(user.siteId)) {
        await _incrementUpdatedCount();
        continue;
      }
      groupedBySite.putIfAbsent(user.siteId, () => <FollowUser>[]).add(user);
    }

    try {
      await Future.wait(
        groupedBySite.entries.map(
          (entry) => _updateSiteUsers(
            siteId: entry.key,
            siteUsers: entry.value,
            policy: _policyForSite(entry.key, userMaxConcurrency),
          ),
        ),
      );
    } finally {
      // 刷新过程中不重排、不整表重建：卡片按各自 Obx 就地更新，结束时统一排序一次
      filterData();
    }
  }

  Future<void> _updateSiteUsers({
    required String siteId,
    required List<FollowUser> siteUsers,
    required _PlatformFetchPolicy policy,
  }) async {
    final site = Sites.allSites[siteId];
    if (site == null || siteUsers.isEmpty) {
      return;
    }
    final fallbackUsers = <FollowUser>[];

    // 阶段1：支持批量查询的平台优先按分片并发批量查询
    if (site.liveSite.supportsBatchRoomStatus && policy.batchSize > 0) {
      final chunks = <List<FollowUser>>[];
      for (var i = 0; i < siteUsers.length; i += policy.batchSize) {
        final end = min(i + policy.batchSize, siteUsers.length);
        chunks.add(siteUsers.sublist(i, end));
      }
      final batchPool = Pool(policy.batchConcurrency);
      try {
        await Future.wait(
          chunks.map(
            (chunk) => batchPool.withResource(() async {
              try {
                final roomIds = chunk.map((u) => u.roomId).toSet().toList();
                final resultMap = await site.liveSite.getRoomsStatus(
                  roomIds: roomIds,
                  timeout: _statusRequestTimeout,
                );
                var hitCount = 0;
                for (final user in chunk) {
                  final status = resultMap[user.roomId];
                  if (status != null) {
                    _applyRoomStatus(user, status);
                    hitCount++;
                  } else {
                    fallbackUsers.add(user);
                  }
                }
                if (hitCount > 0) {
                  await _incrementUpdatedCount(delta: hitCount);
                }
              } catch (e) {
                Log.logPrint(e);
                fallbackUsers.addAll(chunk);
              }
            }),
          ),
        );
      } finally {
        await batchPool.close();
      }
    } else {
      fallbackUsers.addAll(siteUsers);
    }

    if (fallbackUsers.isEmpty) {
      return;
    }

    // 阶段2：单房间轻量查询（独立平台并发池；正常请求不额外等待，仅失败时退避）
    final singlePool = Pool(policy.singleConcurrency);
    try {
      await Future.wait(
        fallbackUsers.map(
          (user) => singlePool.withResource(() async {
            try {
              final status = await site.liveSite.getRoomStatus(
                roomId: user.roomId,
                timeout: _statusRequestTimeout,
              );
              _applyRoomStatus(user, status);
            } catch (e) {
              Log.logPrint(e);
              _markStatusFetchFailed(user);
              await _backoffOnFailure(policy);
            } finally {
              await _incrementUpdatedCount();
            }
          }),
        ),
      );
    } finally {
      await singlePool.close();
    }
  }

  /// 失败/疑似风控时的退避，避免对正常请求无差别 sleep
  Future<void> _backoffOnFailure(_PlatformFetchPolicy policy) async {
    if (policy.backoffMaxMs <= 0) {
      return;
    }
    final span = max(0, policy.backoffMaxMs - policy.backoffMinMs);
    final delayMs = policy.backoffMinMs + (span > 0 ? _random.nextInt(span + 1) : 0);
    if (delayMs > 0) {
      await Future.delayed(Duration(milliseconds: delayMs));
    }
  }

  Future<void> _incrementUpdatedCount({int delta = 1}) async {
    await _lock.synchronized(() {
      updatedCount += delta;
    });
  }

  void _applyRoomStatus(
    FollowUser item,
    LiveRoomStatus status, {
    Set<FollowUser>? dirty,
  }) {
    item.liveStatus.value = status.status ? 2 : 1;
    item.cover.value = status.status ? status.cover : "";
    item.title.value = status.title;
    item.online.value = status.online;
    _lastSuccessCheckedAt[item.id] = DateTime.now();

    final categoryId = status.categoryId ?? "";
    final categoryName = status.categoryName ?? "";
    if (categoryId.isNotEmpty &&
        (item.categoryId != categoryId || item.categoryName != categoryName)) {
      item.categoryId = categoryId;
      item.categoryName = categoryName;
      (dirty ?? _dirtyFollows).add(item);
    }
  }

  void _markStatusFetchFailed(FollowUser item) {
    // 仅在尚未拿到任何有效状态时标记为 -1（获取失败），已有旧状态则保留以避免界面闪烁
    if (item.liveStatus.value <= 0) {
      item.liveStatus.value = -1;
    }
  }

  /// 按平台分类查找已绑定该分类的标签
  FollowUserTag? findTagByCategory(String siteId, String categoryId) {
    for (final tag in followTagList) {
      if (tag.bindings.any((binding) => binding.matches(siteId, categoryId))) {
        return tag;
      }
    }
    return null;
  }

  /// 自动归类（方案A）
  ///
  /// 生效条件：未手动设置过标签(tagLocked=false)、当前标签为“全部”、
  /// 已取得平台分类、且存在绑定了该分类的标签。
  /// 归类后不再跟随主播换分类，避免标签来回跳动。
  Future<bool> applyAutoTag(FollowUser follow) async {
    if (_autoTagging) {
      return false;
    }
    if (follow.tagLocked || follow.tag != "全部") {
      return false;
    }
    final categoryId = follow.categoryId ?? "";
    if (categoryId.isEmpty) {
      return false;
    }
    final targetTag = findTagByCategory(follow.siteId, categoryId);
    if (targetTag == null) {
      return false;
    }
    _autoTagging = true;
    try {
      await setFollowTag(follow, targetTag, manual: false);
    } finally {
      _autoTagging = false;
    }
    Log.i("Follow-Service: auto tag ${follow.userName} -> ${targetTag.tag}");
    return true;
  }

  /// 全量自动归类（老数据补齐、数据校准后调用），返回是否有标签归属发生变化
  Future<bool> applyAutoTags() async {
    if (followTagList.isEmpty) {
      return false;
    }
    var changed = false;
    for (final follow in followList.toList()) {
      if (await applyAutoTag(follow)) {
        changed = true;
      }
    }
    return changed;
  }

  void filterData() {
    liveListSort();
    _updatedListController.add(0);
  }

  void liveListSort() {
    listSortByMethod(followList, AppSettingsController.instance.followSortMethod.value);
    liveList.assignAll(followList.where((x) => x.liveStatus.value == 2));
    notLiveList.assignAll(followList.where((x) => x.liveStatus.value == 1));
  }

  void listSortByMethod(List<FollowUser> list, SortMethod sortMethod) {
    var liveCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.liveStatus.value, // Rx<int>
      ascending: false,
    );
    var watchDurationCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.watchDurationSec,
      ascending: false,
    );
    var siteIdCondition = SortCondition<FollowUser>(
      valueGetter: (item) {
        final order = AppSettingsController.instance.siteSort;
        // 返回索引作为 Comparable
        return order.indexOf(item.siteId);
      },
    );
    var recentlyCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.addTime,
      ascending: false,
    );
    var userNameASCCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.romanName ?? "",
      ascending: true,
    );
    var userNameDESCCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.romanName ?? "",
      ascending: false,
    );
    var tagCondition = SortCondition<FollowUser>(
      valueGetter: (item) {
        return followTagList.indexWhere((followTag) {
          return followTag.tag == item.tag;
        });
      },
    );
    switch (sortMethod) {
      case SortMethod.watchDuration:
        list.dynamicSort([liveCondition, watchDurationCondition]);
      case SortMethod.siteId:
        list.dynamicSort([liveCondition, siteIdCondition, watchDurationCondition]);
      case SortMethod.recently:
        list.dynamicSort([liveCondition, recentlyCondition]);
      case SortMethod.userNameASC:
        list.dynamicSort([liveCondition, userNameASCCondition]);
      case SortMethod.userNameDESC:
        list.dynamicSort([liveCondition, userNameDESCCondition]);
      case SortMethod.tag:
        list.dynamicSort([liveCondition, tagCondition, watchDurationCondition]);
    }
  }

  void exportFile() async {
    if (followList.isEmpty) {
      SmartDialog.showToast("列表为空");
      return;
    }

    try {
      var status = await Utils.checkStorgePermission();
      if (!status) {
        SmartDialog.showToast("无权限");
        return;
      }

      var dir = "";
      if (Platform.isIOS) {
        dir = (await getApplicationDocumentsDirectory()).path;
      } else {
        dir = await FilePicker.getDirectoryPath() ?? "";
      }

      if (dir.isEmpty) {
        return;
      }
      var jsonFile = File('$dir/SimpleLive_${DateTime.now().millisecondsSinceEpoch ~/ 1000}.json');
      var jsonText = generateJson();
      await jsonFile.writeAsString(jsonText);
      SmartDialog.showToast("已导出关注列表");
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("导出失败：$e");
    }
  }

  void inputFile() async {
    try {
      var status = await Utils.checkStorgePermission();
      if (!status) {
        SmartDialog.showToast("无权限");
        return;
      }
      var file = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file.isEmpty) {
        return;
      }
      var jsonFile = File(file.single.path!);
      await inputJson(await jsonFile.readAsString());
      SmartDialog.showToast("导入成功");
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("导入失败:$e");
    } finally {
      loadData();
    }
  }

  void exportText() {
    if (followList.isEmpty) {
      SmartDialog.showToast("列表为空");
      return;
    }
    var content = generateJson();
    Get.dialog(
      AlertDialog(
        title: const Text("导出为文本"),
        content: TextField(
          controller: TextEditingController(text: content),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
          ),
          minLines: 5,
          maxLines: 8,
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
            },
            child: const Text("关闭"),
          ),
          TextButton(
            onPressed: () {
              Utils.copyToClipboard(content);
              Get.back();
            },
            child: const Text("复制"),
          ),
        ],
      ),
    );
  }

  void inputText() async {
    final TextEditingController textController = TextEditingController();
    await Get.dialog(
      AlertDialog(
        title: const Text("从文本导入"),
        content: TextField(
          controller: textController,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: "请输入内容",
          ),
          minLines: 5,
          maxLines: 8,
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
            },
            child: const Text("关闭"),
          ),
          TextButton(
            onPressed: () async {
              var content = await Utils.getClipboard();
              if (content != null) {
                textController.text = content;
              }
            },
            child: const Text("粘贴"),
          ),
          TextButton(
            onPressed: () async {
              if (textController.text.isEmpty) {
                SmartDialog.showToast("内容为空");
                return;
              }
              try {
                await inputJson(textController.text);
                SmartDialog.showToast("导入成功");
                Get.back();
                loadData();
              } catch (e) {
                SmartDialog.showToast("导入失败，请检查内容是否正确");
              }
            },
            child: const Text("导入"),
          ),
        ],
      ),
    );
  }

  String generateJson() {
    var data = followList
        .map(
          (item) => {
            "siteId": item.siteId,
            "id": item.id,
            "roomId": item.roomId,
            "userName": item.userName,
            "face": item.face,
            "watchDuration": item.watchDuration,
            "watchDurationSec": item.watchDurationSec,
            "addTime": item.addTime.toString(),
            "remark": item.remark,
            "romanName": item.romanName,
            "tag": item.tag
          },
        )
        .toList();
    return jsonEncode(data);
  }

  Future inputJson(String content) async {
    var data = jsonDecode(content);

    for (var item in data) {
      var follow = FollowUser.fromJson(item);
      await DBService.instance.addFollow(follow);
    }

    await followUserAllDataCheck();
  }

  // 数据校对
  // 核心关注数据有几种错乱情况，需要进行校对，需要一定时间复核代码
  // 1：未关注，但标签包含关注
  // 2: 已关注，且设置标签，但标签不包含
  // 3: 已关注，且设置标签，但标签不存在
  // 4: 标签重复
  // 5: webdav同步导致的数据错乱
  // 校对思路，followList是基础数据源，tagList为索引数据，重建数据即可
  // 根据此思路，可以重写文件导入导出以及webdav恢复逻辑
  Future<void> followUserAllDataCheck() async {
    var followUserListTemp = DBService.instance.getFollowList();
    var historyListTemp = DBService.instance.getHistories();
    var oldTagList = DBService.instance.getFollowTagList();
    // 重建标签索引时保留已绑定的平台分类，避免自动归类配置丢失
    final Map<String, List<TagBinding>> bindingMap = {
      for (var tag in oldTagList) tag.tag: tag.bindings,
    };
    final Map<String, List<String>> tagMap = {
      for (var tag in oldTagList) tag.tag: <String>[],
    };

    for (FollowUser follow in followUserListTemp) {
      // 手动添加罗马音
      if (follow.remark != null && follow.remark!.isNotEmpty) {
        var roman = PinyinHelper.getShortPinyin(follow.remark!).normalize();
        follow.romanName = roman;
      } else {
        follow.romanName = PinyinHelper.getShortPinyin(follow.userName).normalize();
      }
      // 手动同步 watchDurationSec
      var historyItem = historyListTemp.where((history) => follow.id == history.id).firstOrNull;
      // 用户可能存在删除历史记录可能
      if (historyItem != null) {
        follow.watchDurationSec = historyItem.watchDuration!.toDuration().inSeconds;
      }
      await DBService.instance.addFollow(follow);
    }
    Log.i("transfer follow.name to roman is down!");
    for (var follow in followUserListTemp) {
      if (follow.tag != "全部") {
        tagMap.putIfAbsent(follow.tag, () => <String>[]).add(follow.id);
      }
    }
    // 落库
    final Map<String, FollowUserTag> res = {};
    String? lastKey;
    for (var entry in tagMap.entries) {
      lastKey = FractionalIndexing.generateKeyBetween(lastKey, null);
      final followUserTag = FollowUserTag(
        id: lastKey,
        tag: entry.key,
        userId: entry.value,
        bindings: bindingMap[entry.key] ?? [],
      );
      res[followUserTag.id] = followUserTag;
    }
    await DBService.instance.tagBox.clear();
    await DBService.instance.tagBox.putAll(res);
    Log.i("Follow-Service: data check down，follows:${followUserListTemp.length}，tags:${tagMap.length}");
  }

  /// 清理墓碑记录：删除 updateTime 超过15天的墓碑
  Future<void> cleanupTombstones() async {
    // 墓碑保留15天 = 15 * 24 * 60 * 60 秒
    const int tombstoneTTL = 15 * 24 * 60 * 60;
    final beforeTimestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000) - tombstoneTTL;
    final count = await DBService.instance.cleanupTombstones(beforeTimestamp);
    if (count > 0) {
      Log.i("Follow-Service: cleaned $count tombstone records");
    }
  }

  @override
  void onClose() {
    updateTimer?.cancel();
    _warmStartTimer?.cancel();
    subscription?.cancel();
    super.onClose();
  }
}

class _PlatformFetchPolicy {
  final int batchSize;
  final int batchConcurrency;
  final int singleConcurrency;
  final int backoffMinMs;
  final int backoffMaxMs;

  const _PlatformFetchPolicy({
    this.batchSize = 0,
    this.batchConcurrency = 1,
    required this.singleConcurrency,
    this.backoffMinMs = 0,
    this.backoffMaxMs = 0,
  });
}
