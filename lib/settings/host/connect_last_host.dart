/// 「连接上次使用的主机」开关的持久化（远程主机页「启动」分组）。
///
/// ## 为什么不是 `HostProfile.isDefault`
///
/// 现有数据模型里有两个相关概念，都**不是**这个开关：
///
/// - `HostProfile.isDefault`：**单台主机**的属性（「启动时优先连这台」），
///   与表单页的「设为默认主机」开关对应；
/// - `ActiveHostNotifier.restore()`：冷启动无条件恢复
///   `dshr.lastActiveHostId`，找不到才退回 `isDefault` 那台。
///
/// 预览站的「连接上次使用的主机」是**全局**开关（整个 App 要么恢复、要么
/// 停在主机选择页），单台主机的 `isDefault` 表达不了。所以按任务书新建一个
/// 独立的 `SharedPreferences` 布尔：
///
/// ```text
/// key:   dshr.connectLastHost
/// type:  bool
/// 默认:  true（= 当前行为，冷启动会恢复上次主机）
/// ```
///
/// 关掉之后冷启动不再自动连接，用户每次自己选主机；`dshr.lastActiveHostId`
/// 仍然照常写入，重新打开开关就能立刻恢复上次那台。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../host/connect_last_host_prefs.dart';

/// 重新导出：`SharedPreferences` 的 key 与默认值（定义在 host 层，
/// 那里也要用，见 `lib/host/connect_last_host_prefs.dart`）。
export '../../host/connect_last_host_prefs.dart'
    show kConnectLastHostPrefsKey, kConnectLastHostDefault;

/// 「连接上次使用的主机」开关。
///
/// - `build()` 先同步返回默认值 true，再异步读盘覆盖（首帧不闪）；
/// - [set] 立刻更新 state 并落盘，失败只影响下次启动（不打断 UI）。
class ConnectLastHostNotifier extends Notifier<bool> {
  @override
  bool build() {
    Future.microtask(_restore);
    return kConnectLastHostDefault;
  }

  Future<void> _restore() async {
    final bool value = await readConnectLastHost();
    if (value != state) state = value;
  }

  Future<void> set(bool value) async {
    state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kConnectLastHostPrefsKey, value);
    } on Object {
      // 落盘失败只是下次启动读回旧值，不弹错、不回滚开关。
    }
  }
}

/// 读盘：没有记录时返回 [kConnectLastHostDefault]。
Future<bool> readConnectLastHost() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kConnectLastHostPrefsKey) ?? kConnectLastHostDefault;
  } on Object {
    return kConnectLastHostDefault;
  }
}

/// 远程主机页「启动」分组里的开关。
final connectLastHostProvider = NotifierProvider<ConnectLastHostNotifier, bool>(
  ConnectLastHostNotifier.new,
  name: 'connectLastHost',
);
