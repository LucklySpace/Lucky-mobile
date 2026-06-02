class GroupInviteRequest {
  final String requestId;
  final String groupId;
  final String applyUserId;
  final String applyUserName;
  final String applyUserAvatar;
  final String message;
  final int approveStatus;
  final int createTime;
  final int handleTime;

  const GroupInviteRequest({
    required this.requestId,
    required this.groupId,
    required this.applyUserId,
    this.applyUserName = '',
    this.applyUserAvatar = '',
    this.message = '',
    this.approveStatus = 0,
    this.createTime = 0,
    this.handleTime = 0,
  });

  bool get isPending => approveStatus == 0;

  factory GroupInviteRequest.fromJson(Map<String, dynamic> json) {
    return GroupInviteRequest(
      requestId: json['requestId']?.toString() ?? '',
      groupId: json['groupId']?.toString() ?? '',
      applyUserId: json['applyUserId']?.toString() ?? '',
      applyUserName: json['applyUserName']?.toString() ??
          json['name']?.toString() ??
          '',
      applyUserAvatar: json['applyUserAvatar']?.toString() ??
          json['avatar']?.toString() ??
          '',
      message: json['message']?.toString() ?? '',
      approveStatus: json['approveStatus'] is int
          ? json['approveStatus'] as int
          : int.tryParse(json['approveStatus']?.toString() ?? '0') ?? 0,
      createTime: json['createTime'] is int
          ? json['createTime'] as int
          : int.tryParse(json['createTime']?.toString() ?? '0') ?? 0,
      handleTime: json['handleTime'] is int
          ? json['handleTime'] as int
          : int.tryParse(json['handleTime']?.toString() ?? '0') ?? 0,
    );
  }
}
