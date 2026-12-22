/// 「连接上次使用的主机」开关的持久化 key 与默认值。
///
/// 单独放一个文件是为了**不让 host 层反向依赖 settings 层**：
/// `ActiveHostNotifier.restore()`（`host/host_providers.dart`）要读这个开关，
/// 而开关的 Riverpod provider 属于 UI 侧（`settings/host/connect_last_host.dart`）。
/// 两边都只 import 这个纯常量文件，依赖方向仍是 settings → host。
library;

/// `SharedPreferences` 里的 key。
const String kConnectLastHostPrefsKey = 'dshr.connectLastHost';

/// 默认值：true（= 现有行为，冷启动恢复上次激活的主机）。
const bool kConnectLastHostDefault = true;
