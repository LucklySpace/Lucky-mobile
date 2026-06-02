import 'package:get/get.dart';

class EventBus extends GetxService {
  final Map<String, List<Function>> _eventMap = {};

  void on(String eventName, Function callback) {
    _eventMap.putIfAbsent(eventName, () => []);
    _eventMap[eventName]!.add(callback);
  }

  void once(String eventName, Function callback) {
    void wrapper(dynamic data) {
      callback(data);
      off(eventName, wrapper);
    }

    on(eventName, wrapper);
  }

  void off(String eventName, [Function? callback]) {
    if (_eventMap.containsKey(eventName)) {
      if (callback != null) {
        _eventMap[eventName]!.remove(callback);
      } else {
        _eventMap[eventName]!.clear();
      }
    }
  }

  void emit(String eventName, [dynamic data]) {
    if (_eventMap.containsKey(eventName)) {
      final List<Function> callbacks = List.from(_eventMap[eventName]!);
      for (var callback in callbacks) {
        callback(data);
      }
    }
  }

  Future<dynamic> ask(
    String eventName, [
    dynamic data,
    Duration timeout = const Duration(seconds: 5),
    bool singleResponse = false,
  ]) async {
    if (!_eventMap.containsKey(eventName) || _eventMap[eventName]!.isEmpty) {
      return null;
    }
    if (singleResponse) {
      var callback = _eventMap[eventName]!.first;
      var result = callback(data);
      if (result is Future) {
        return await result.timeout(timeout);
      } else {
        return result;
      }
    } else {
      List<Future<dynamic>> futures = [];
      for (var callback in _eventMap[eventName]!) {
        try {
          var result = callback(data);
          if (result is Future) {
            futures.add(result.timeout(timeout));
          } else {
            futures.add(Future.value(result));
          }
        } catch (e) {
          futures.add(Future.error(e));
        }
      }
      return await Future.wait(futures).timeout(timeout);
    }
  }

  bool has(String eventName) {
    return _eventMap.containsKey(eventName) && _eventMap[eventName]!.isNotEmpty;
  }

  void clear() {
    _eventMap.clear();
  }

  @override
  void onClose() {
    clear();
    super.onClose();
  }
}
// EventBus.getInstance().ask("query", "my question", Duration(seconds: 3), true)
//     .then((response) {
// print("Received first response: $response");
// });
