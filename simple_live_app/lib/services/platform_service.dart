import 'dart:async';
import 'dart:convert';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/requests/common_request.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/safe_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class PlatformService extends GetxService {
  static PlatformService get instance => Get.find<PlatformService>();

  StreamSubscription<dynamic>? subscription;

  RxList<Account> accountList = RxList();

  /// 按平台 ID 查找本地账号记录
  Account? getAccountBySiteId(String siteId) {
    for (final ac in accountList) {
      if (ac.siteId == siteId) {
        return ac;
      }
    }
    return null;
  }

  /// 判断指定平台是否处于已登录状态
  bool isSiteLoggedIn(String siteId) {
    return getAccountBySiteId(siteId)?.isActive ?? false;
  }

  /// 判断凭证字符串中是否包含有效的非空登录字段
  bool _hasCredential(String credential) {
    if (credential.trim().isEmpty) {
      return false;
    }
    try {
      final decoded = jsonDecode(credential);
      if (decoded is! Map<String, dynamic>) {
        return false;
      }
      final cookie = (decoded['cookie']?.toString() ?? '').trim();
      final ltp0 = (decoded['LTP0']?.toString() ?? decoded['ltp0']?.toString() ?? '').trim();
      return cookie.isNotEmpty || ltp0.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _initAccount() async {
    accountList.value = await SafeService.instance.getDecodeAccounts();

    // 加密模式且未解锁密钥时，跳过启动自动校验
    if (AppSettingsController.instance.appSafeEnable.value && !AppSettingsController.instance.appStoreKey.value) {
      return;
    }

    // 仅对凭证非空的账号发起启动校验，避免空账号输出失效错误日志
    for (var account in accountList) {
      if (_hasCredential(account.credential)) {
        accountLogin(account, init: true);
      }
    }
  }

  /// 更新指定的站点账户数据并持久化
  Future<void> updateAccount(Account ac) async {
    accountList.assignAll(
      accountList.map((a) => a.id == ac.id ? ac : a).toList(),
    );
    accountList.refresh();
    await SafeService.instance.encodeAccount(ac);
  }

  /// 退出账号登录，并同步清空站点内存中的登录凭证
  Future<void> accountLogout(Account ac) async {
    final logout = ac.copyWith(
      id: ac.id,
      userName: '',
      avatar: '',
      uid: '',
      credential: '',
      isActive: false,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await updateAccount(logout);

    // 清空内存中对应站点实例持有的登录态
    final site = Sites.allSites[ac.siteId];
    if (site != null) {
      final emptyAttrs = ac.siteId == Constant.kDouyu
          ? {'cookie': '', 'dy_did': '', 'LTP0': ''}
          : {'cookie': ''};
      site.liveSite.setSiteAttrs(jsonEncode(emptyAttrs));
    }
  }

  /// 校验账号凭证有效性，按结果同步站点内存凭证与本地持久化状态
  Future<bool> accountLogin(Account ac, {bool init = false}) async {
    final site = Sites.allSites[ac.siteId]!;
    final AccountInfo info = await site.liveSite.getAccountInfo(credential: ac.credential);
    final resAc = ac.copyWith(
      userName: info.name,
      avatar: info.avatar,
      uid: info.uid,
      credential: info.credential,
      isActive: info.isValid,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    // 校验无效：若原账号处于激活态则同步置为失活，并按场景输出提示
    if (!info.isValid) {
      if (ac.isActive) {
        await updateAccount(
          ac.copyWith(
            isActive: false,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }

      if (init) {
        Log.e('${site.name}账号失效，请重新设置');
      } else {
        // smart_dialog 仅在初始化完成后使用
        SmartDialog.showToast('${site.name}账号失效，请检查网络或重新设置');
      }
      return false;
    }

    // 校验有效：注入站点凭证，非初始化场景或账号字段有变化时持久化到本地
    site.liveSite.setSiteAttrs(resAc.credential);
    final hasChanged = resAc.credential != ac.credential ||
        resAc.isActive != ac.isActive ||
        resAc.userName != ac.userName ||
        resAc.uid != ac.uid ||
        resAc.avatar != ac.avatar;
    if (!init || hasChanged) {
      await updateAccount(resAc);
      if (resAc.credential != ac.credential) {
        Log.i('${site.name} credential has refreshed');
      }
    }

    return true;
  }

  // ==================== 抖音 ====================

  final _douyinSite = (Sites.allSites[Constant.kDouyin]!.liveSite as DouyinSite);

  void _updateDouyinAttr() {
    var douyinHlsFirst = LocalStorageService.instance.getValue(LocalStorageService.kDouyinHlsFirst, false);
    Map<String, dynamic> params = {
      'hlsFirst': douyinHlsFirst,
    };
    _douyinSite.setSiteAttrs(jsonEncode(params));
  }

  // ==================== 虎牙 ====================

  static const String defaultHuyaSdkUa = "HYSDK(Windows,30000002)_APP(pc_exe&7090000&official)_SDK(trans&2.35.0.5996)";
  final _huyaSite = (Sites.allSites[Constant.kHuya]!.liveSite as HuyaSite);
  var huyaSdkUa = "".obs;

  void _initHuya() {
    huyaSdkUa.value = LocalStorageService.instance.getValue(LocalStorageService.kHuyaSdkUa, "");
    _updateHuyaAttr();
  }

  void _updateHuyaAttr() {
    var ua = huyaSdkUa.value.isNotEmpty ? huyaSdkUa.value : defaultHuyaSdkUa;
    _huyaSite.setSiteAttrs(jsonEncode(
      {
        'ua': ua,
      },
    ));
    Log.i("HuyaSite.HYSDK_UA 已设置: $ua");
  }

  Future<void> fetchHuyaSdkUa() async {
    try {
      SmartDialog.showLoading(msg: "正在拉取配置...");
      var request = CommonRequest();
      var config = await request.fetchHuyaConfig();
      var ua = config['hysdk_ua'] as String? ?? "";
      if (ua.isEmpty) {
        SmartDialog.dismiss();
        SmartDialog.showToast("配置中未找到 hysdk_ua");
        return;
      }
      huyaSdkUa.value = ua;
      await LocalStorageService.instance.setValue(LocalStorageService.kHuyaSdkUa, ua);
      _updateHuyaAttr();
      SmartDialog.dismiss();
      SmartDialog.showToast("虎牙配置已更新");
      Log.i("HuyaSite.HYSDK_UA 已更新: $ua");
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast("拉取配置失败: $e");
      Log.e("拉取虎牙配置失败: $e", StackTrace.current);
    }
  }

  // ==================== 生命周期 ====================
  // 规避二次 初始化
  Future<void> init()async{
    subscription = EventBus.instance.listen(Constant.kUpdateAccount, (account) {
      if (account is Account) {
        Log.i('update Account');
        accountLogin(account);
      } else if (account is int) {
        // all
        _initAccount();
      }
    });
    await _initAccount();
    _updateDouyinAttr();
    _initHuya();
  }

  @override
  Future<void> onInit() async {
    super.onInit();
  }

  @override
  void onClose() {
    subscription?.cancel();
  }
}
