import 'dart:typed_data';

import 'package:firefly/Model/models.dart';

class ChatModel {
  String? id;
  String? name;
  String? icon;
  bool? isGroup;
  String? time;
  String? currentMessage;

  Uint8List? avatar;
  int unread;
  bool muted;
  bool online;
  bool lastOutgoing;
  MsgKind? lastKind;
  MsgStatus? lastStatus;

  ChatModel({
    this.id,
    this.name,
    this.icon,
    this.isGroup,
    this.time,
    this.currentMessage,
    this.avatar,
    this.unread = 0,
    this.muted = false,
    this.online = false,
    this.lastOutgoing = false,
    this.lastKind,
    this.lastStatus,
  });
}
