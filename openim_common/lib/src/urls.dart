import 'config.dart';

class Urls {
  static String get onlineStatus => "${Config.imApiUrl}/manager/get_users_online_status";
  static String get userOnlineStatus => "${Config.imApiUrl}/user/get_users_online_status";
  static String get queryAllUsers => "${Config.imApiUrl}/manager/get_all_users_uid";
  static String get updateUserInfo => "${Config.appAuthUrl}/user/update";
  static String get searchFriendInfo => "${Config.appAuthUrl}/friend/search";
  static String get getUsersFullInfo => "${Config.appAuthUrl}/user/find/full";
  static String get searchUserFullInfo => "${Config.appAuthUrl}/user/search/full";

  static String get getVerificationCode => "${Config.appAuthUrl}/account/code/send";
  static String get checkVerificationCode => "${Config.appAuthUrl}/account/code/verify";
  static String get register => "${Config.appAuthUrl}/account/register";

  static String get resetPwd => "${Config.appAuthUrl}/account/password/reset";
  static String get changePwd => "${Config.appAuthUrl}/account/password/change";
  static String get login => "${Config.appAuthUrl}/account/login";

  static String get upgrade => "${Config.appAuthUrl}/app/check";

  /// office
  static String get tag => "${Config.appAuthUrl}/office/tag";
  static String get getUserTags => "$tag/find/user";
  static String get createTag => "$tag/add";
  static String get deleteTag => "$tag/del";
  static String get updateTag => "$tag/set";
  static String get sendTagNotification => "$tag/send";
  static String get getTagNotificationLog => "$tag/send/log";
  static String get delTagNotificationLog => "$tag/send/log/del";

  /// 全局配置
  static String get getClientConfig => '${Config.appAuthUrl}/client_config/get';

  /// 小程序
  static String get uniMPUrl => '${Config.appAuthUrl}/applet/list';

  /// 红包 (Port 10008)
  static String get sendRedPacket => "${Config.appAuthUrl}/RedPacketService/SendRedPacket";
  static String get grabRedPacket => "${Config.appAuthUrl}/RedPacketService/GrabRedPacket";
  static String get getRedPacketDetail => "${Config.appAuthUrl}/RedPacketService/GetRedPacketDetail";
  static String get getWalletBalance => "${Config.appAuthUrl}/RedPacketService/GetWalletBalance";
  static String get transfer => "${Config.appAuthUrl}/RedPacketService/Transfer";
  static String get applyWithdraw => "${Config.appAuthUrl}/RedPacketService/ApplyWithdraw";
  static String get setPayPassword => "${Config.appAuthUrl}/RedPacketService/SetPayPassword";
  static String get verifyPayPassword => "${Config.appAuthUrl}/RedPacketService/VerifyPayPassword";
  static String get resetPayPassword => "${Config.appAuthUrl}/RedPacketService/ResetPayPassword";
  static String get getSendRedPacketList => "${Config.appAuthUrl}/RedPacketService/GetSendRedPacketList";
  static String get getRecvRedPacketList => "${Config.appAuthUrl}/RedPacketService/GetRecvRedPacketList";
  static String get getWalletRecords => "${Config.appAuthUrl}/RedPacketService/GetWalletRecords";
  static String get getSignInStatus => "${Config.appAuthUrl}/RedPacketService/GetSignInStatus";
  static String get signIn => "${Config.appAuthUrl}/RedPacketService/SignIn";
  static String get getSignInCalendar => "${Config.appAuthUrl}/RedPacketService/GetSignInCalendar";
  static String get getGroupPinnedMessage => "${Config.appAuthUrl}/RedPacketService/GetGroupPinnedMessage";
  static String get setGroupPinnedMessage => "${Config.appAuthUrl}/RedPacketService/SetGroupPinnedMessage";
  static String get clearGroupPinnedMessage => "${Config.appAuthUrl}/RedPacketService/ClearGroupPinnedMessage";
  static String get doubleDeleteMessage => "${Config.appAuthUrl}/RedPacketService/DoubleDeleteMessage";

  /// 群管理 & 扫雷专用接口
  static String get getGroupMineConfigs => "${Config.appAuthUrl}/RedPacketService/GetGroupMineConfigs";
  static String get setGroupMineConfigs => "${Config.appAuthUrl}/RedPacketService/SetGroupMineConfigs";
  static String get getGroupBills => "${Config.appAuthUrl}/RedPacketService/GetGroupBills";
  static String get toggleRobot => "${Config.appAuthUrl}/RedPacketService/ToggleRobot";
  static String get getRobotStatus => "${Config.appAuthUrl}/RedPacketService/GetRobotStatus";

  // New Settings endpoints
  static String get getGroupMineSetting => "${Config.appAuthUrl}/RedPacketService/GetGroupMineSetting";
  static String get setGroupMineSetting => "${Config.appAuthUrl}/RedPacketService/SetGroupMineSetting";
  static String get getGroupRobotConfig => "${Config.appAuthUrl}/RedPacketService/GetGroupRobotConfig";
  static String get setGroupRobotConfig => "${Config.appAuthUrl}/RedPacketService/SetGroupRobotConfig";
  static String get getSpecialRewardConfigs => "${Config.appAuthUrl}/RedPacketService/GetSpecialRewardConfigs";
  static String get setSpecialRewardConfigs => "${Config.appAuthUrl}/RedPacketService/SetSpecialRewardConfigs";
  static String get getMineRewardConfigs => "${Config.appAuthUrl}/RedPacketService/GetMineRewardConfigs";
  static String get setMineRewardConfigs => "${Config.appAuthUrl}/RedPacketService/SetMineRewardConfigs";
}
