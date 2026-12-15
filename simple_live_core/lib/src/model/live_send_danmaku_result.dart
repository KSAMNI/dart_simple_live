/// 弹幕发送结果状态
enum LiveSendDanmakuStatus {
  /// 平台已受理或确认发送成功
  success,

  /// 未登录或登录态失效
  needLogin,

  /// 触发发言频率限制或处于冷却中
  rateLimited,

  /// 平台业务拒绝（禁言、屏蔽词、字数超限、未绑手机等）
  rejected,

  /// 当前平台暂不支持发送弹幕
  unsupported,

  /// 网络错误、超时或协议解析失败
  failed,
}

/// 统一的弹幕发送结果模型
class LiveSendDanmakuResult {
  /// 发送状态
  final LiveSendDanmakuStatus status;

  /// 面向用户的提示信息
  final String message;

  /// 平台原始错误码（可选）
  final int? errorCode;

  /// 平台下发或建议的发言冷却时间（毫秒，可选）
  final int? cooldownMs;

  const LiveSendDanmakuResult({
    required this.status,
    required this.message,
    this.errorCode,
    this.cooldownMs,
  });

  /// 是否发送成功
  bool get isSuccess => status == LiveSendDanmakuStatus.success;

  /// 快捷构造：发送成功
  factory LiveSendDanmakuResult.success({
    String message = '发送成功',
    int? cooldownMs,
  }) {
    return LiveSendDanmakuResult(
      status: LiveSendDanmakuStatus.success,
      message: message,
      cooldownMs: cooldownMs,
    );
  }

  /// 快捷构造：需要登录
  factory LiveSendDanmakuResult.needLogin({
    String message = '请先登录对应平台账号',
    int? errorCode,
  }) {
    return LiveSendDanmakuResult(
      status: LiveSendDanmakuStatus.needLogin,
      message: message,
      errorCode: errorCode,
    );
  }

  /// 快捷构造：频率限制
  factory LiveSendDanmakuResult.rateLimited({
    String message = '发送过于频繁，请稍后再试',
    int? errorCode,
    int? cooldownMs,
  }) {
    return LiveSendDanmakuResult(
      status: LiveSendDanmakuStatus.rateLimited,
      message: message,
      errorCode: errorCode,
      cooldownMs: cooldownMs,
    );
  }

  /// 快捷构造：平台拒绝
  factory LiveSendDanmakuResult.rejected({
    required String message,
    int? errorCode,
    int? cooldownMs,
  }) {
    return LiveSendDanmakuResult(
      status: LiveSendDanmakuStatus.rejected,
      message: message,
      errorCode: errorCode,
      cooldownMs: cooldownMs,
    );
  }

  /// 快捷构造：暂不支持
  factory LiveSendDanmakuResult.unsupported({
    String message = '当前平台暂不支持发送弹幕',
  }) {
    return LiveSendDanmakuResult(
      status: LiveSendDanmakuStatus.unsupported,
      message: message,
    );
  }

  /// 快捷构造：发送失败
  factory LiveSendDanmakuResult.failed({
    String message = '弹幕发送失败，请稍后重试',
    int? errorCode,
  }) {
    return LiveSendDanmakuResult(
      status: LiveSendDanmakuStatus.failed,
      message: message,
      errorCode: errorCode,
    );
  }

  @override
  String toString() {
    return 'LiveSendDanmakuResult(status: $status, message: $message, errorCode: $errorCode, cooldownMs: $cooldownMs)';
  }
}
