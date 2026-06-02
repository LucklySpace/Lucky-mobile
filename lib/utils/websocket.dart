import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/app_config.dart';

enum SocketStatus {
  socketStatusConnected,
  socketStatusFailed,
  socketStatusClosed,
}

class WebSocketUtility {
  static final WebSocketUtility _socket = WebSocketUtility._internal();

  WebSocketUtility._internal();

  factory WebSocketUtility() {
    return _socket;
  }

  late WebSocketChannel _webSocket;
  SocketStatus? _socketStatus;
  Timer? _heartBeat;
  final int _heartTimes = 30000;
  final int _reconnectCount = 2;
  int _reconnectTimes = 0;
  Timer? _reconnectTimer;
  late Function onError;
  late Function onOpen;
  late Function onMessage;

  void initWebSocket(
      {required Function onOpen,
      required Function onMessage,
      required Function onError}) {
    this.onOpen = onOpen;
    this.onMessage = onMessage;
    this.onError = onError;
    openSocket();
  }

  void openSocket() {
    _webSocket = WebSocketChannel.connect(Uri.parse(AppConfig.wsServer));
    debugPrint('WebSocket连接成功: ${AppConfig.wsServer}');
    _socketStatus = SocketStatus.socketStatusConnected;
    _reconnectTimes = 0;
    if (_reconnectTimer != null) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
    }
    onOpen();
    _webSocket.stream.listen((data) => webSocketOnMessage(data),
        onError: webSocketOnError, onDone: webSocketOnDone);
  }

  webSocketOnMessage(data) {
    onMessage(data);
  }

  webSocketOnDone() {
    debugPrint('webSocketOnDone closed');
    _socketStatus = SocketStatus.socketStatusClosed;
    reconnect();
  }

  webSocketOnError(e) {
    WebSocketChannelException ex = e;
    _socketStatus = SocketStatus.socketStatusFailed;
    onError(ex.message);
    closeSocket();
  }

  void initHeartBeat() {
    destroyHeartBeat();
    _heartBeat = Timer.periodic(Duration(milliseconds: _heartTimes), (timer) {
      sentHeart();
    });
  }

  void sentHeart() {
    sendMessage('{"module": "HEART_CHECK", "message": "\u{8BF7}\u{6C42}\u{5FC3}\u{8DF3}"}');
  }

  void destroyHeartBeat() {
    if (_heartBeat != null) {
      _heartBeat?.cancel();
      _heartBeat = null;
    }
  }

  void closeSocket() {
    debugPrint('WebSocket连接关闭');
    _webSocket.sink.close();
    destroyHeartBeat();
    _socketStatus = SocketStatus.socketStatusClosed;
  }

  void sendMessage(message) {
    switch (_socketStatus) {
      case SocketStatus.socketStatusConnected:
        debugPrint('发送中：$message');
        _webSocket.sink.add(message);
        break;
      case SocketStatus.socketStatusClosed:
        debugPrint('连接已关闭');
        break;
      case SocketStatus.socketStatusFailed:
        debugPrint('发送失败');
        break;
      default:
        break;
    }
  }

  void reconnect() {
    if (_reconnectTimes < _reconnectCount) {
      _reconnectTimes++;
      _reconnectTimer =
          Timer.periodic(Duration(milliseconds: _heartTimes), (timer) {
        openSocket();
      });
    } else {
      if (_reconnectTimer != null) {
        debugPrint('重连次数超过最大次数');
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
      }
      return;
    }
  }

  get socketStatus => _socketStatus;

  get webSocketCloseCode => _webSocket.closeCode;
}
