import 'package:get/get.dart';

import '../../constants/group_operation_type.dart';
import '../controller/chat/chat_group_controller.dart';
import '../models/group_member.dart';
import '../models/message_receive.dart' show GroupOperationMessageBody;

/// 处理 WS 1005 群组操作推送
class GroupOperationHandler {
  GroupOperationHandler._();

  static void apply(dynamic data) {
    if (data is! Map) return;

    GroupOperationMessageBody? body;
    final rawBody = data['messageBody'];
    if (rawBody is Map) {
      body = GroupOperationMessageBody.fromJson(
        Map<String, dynamic>.from(rawBody),
      );
    } else if (data.containsKey('operationType')) {
      body = GroupOperationMessageBody.fromJson(
        Map<String, dynamic>.from(data),
      );
    }

    if (body == null || body.groupId.isEmpty) return;

    final group = Get.find<ChatGroupController>();
    final op = body.operationType;
    final groupId = body.groupId;
    final targetId = body.targetUserId ?? '';

    switch (op) {
      case GroupOperationType.kickFromGroup:
      case GroupOperationType.leaveGroup:
        if (targetId.isNotEmpty) {
          group.removeGroupMember(groupId, targetId);
        }
        break;
      case GroupOperationType.joinGroup:
      case GroupOperationType.inviteToGroup:
        group.fetchGroupMembers(groupId);
        break;
      case GroupOperationType.promoteToAdmin:
        _patchMember(group, groupId, targetId, role: GroupMemberRole.admin.code);
        break;
      case GroupOperationType.demoteFromAdmin:
        _patchMember(group, groupId, targetId, role: GroupMemberRole.member.code);
        break;
      case GroupOperationType.transferOwner:
        if (body.operatorId.isNotEmpty) {
          _patchMember(
            group,
            groupId,
            body.operatorId,
            role: GroupMemberRole.member.code,
          );
        }
        if (targetId.isNotEmpty) {
          _patchMember(
            group,
            groupId,
            targetId,
            role: GroupMemberRole.owner.code,
          );
        }
        break;
      case GroupOperationType.muteMember:
        _patchMember(group, groupId, targetId, mute: 0);
        break;
      case GroupOperationType.unmuteMember:
        _patchMember(group, groupId, targetId, mute: 1);
        break;
      case GroupOperationType.removeGroup:
        group.clearGroupMembersCache(groupId);
        break;
      default:
        Get.log('ℹ️ 群操作 $op 已接收（groupId=$groupId）');
    }
  }

  static void _patchMember(
    ChatGroupController group,
    String groupId,
    String userId, {
    int? role,
    int? mute,
  }) {
    if (userId.isEmpty) return;
    final existing = group.getGroupMember(groupId, userId);
    if (existing == null) return;
    group.updateGroupMember(
      groupId,
      existing.copyWith(role: role, mute: mute),
    );
  }
}
