import 'dart:convert';

import 'live_room_detail.dart';

/// 关注列表/状态刷新用的轻量直播间状态模型
class LiveRoomStatus {
  /// 请求时传入的房间ID（或真实房间ID）
  final String roomId;

  /// 平台返回的真实房间ID（如 B站短号对应的长号、抖音 19 位 ID 对应的 webRid）
  final String? realRoomId;

  /// 是否正在直播
  final bool status;

  /// 直播间标题
  final String title;

  /// 封面图（未开播可为空字符串）
  final String cover;

  /// 在线人数/人气
  final int online;

  /// 平台分类ID（用于标签自动绑定）
  final String? categoryId;

  /// 平台分类名
  final String? categoryName;

  const LiveRoomStatus({
    required this.roomId,
    this.realRoomId,
    required this.status,
    this.title = '',
    this.cover = '',
    this.online = 0,
    this.categoryId,
    this.categoryName,
  });

  factory LiveRoomStatus.fromDetail(
    LiveRoomDetail detail, {
    String? requestedRoomId,
  }) {
    return LiveRoomStatus(
      roomId: requestedRoomId ?? detail.roomId,
      realRoomId: detail.roomId,
      status: detail.status,
      title: detail.title,
      cover: detail.status ? detail.cover : '',
      online: detail.online,
      categoryId: detail.categoryId,
      categoryName: detail.categoryName,
    );
  }

  @override
  String toString() {
    return json.encode({
      'roomId': roomId,
      'realRoomId': realRoomId,
      'status': status,
      'title': title,
      'cover': cover,
      'online': online,
      'categoryId': categoryId,
      'categoryName': categoryName,
    });
  }
}
