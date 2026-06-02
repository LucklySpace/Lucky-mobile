/// 群组操作子类型（对齐 IMessageContentType 400-421）
abstract class GroupOperationType {
  static const createGroup = 400;
  static const inviteToGroup = 401;
  static const joinGroup = 402;
  static const leaveGroup = 403;
  static const kickFromGroup = 404;
  static const promoteToAdmin = 405;
  static const demoteFromAdmin = 406;
  static const transferOwner = 407;
  static const setGroupInfo = 408;
  static const setAnnouncement = 409;
  static const setJoinMode = 410;
  static const approveJoinRequest = 411;
  static const rejectJoinRequest = 412;
  static const joinApproveGroup = 413;
  static const joinApproveResultGroup = 414;
  static const muteMember = 415;
  static const unmuteMember = 416;
  static const muteAll = 417;
  static const unmuteAll = 418;
  static const setMemberRole = 419;
  static const removeGroup = 420;
  static const groupOperation = 421;
}
