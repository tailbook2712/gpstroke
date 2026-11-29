import CoreMotion
import Flutter

/// 実行時の許可を Flutter から確かめるチャネル（Android の MainActivity.kt と同じ名前・同じ形）
///
/// - activityRecognition: 歩数を数えるための「モーションとフィットネス」。
///   まだ尋ねていなければ、歩数を一度問い合わせて許可のダイアログを出し、その結果を返す
/// - notification: iOS ではこのチャネルでは扱わないため、許可済みとして返す
class PermissionsChannel {
  static let channelName = "gpstroke/permissions"

  private let channel: FlutterMethodChannel
  // 許可のダイアログの結果が返るまで保持しておく
  private let pedometer = CMPedometer()

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: PermissionsChannel.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "request":
      let args = call.arguments as? [String: Any]
      let names = args?["permissions"] as? [String] ?? []
      request(names, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func request(_ names: [String], result: @escaping FlutterResult) {
    var status: [String: Bool] = [:]
    for name in names where name != "activityRecognition" {
      status[name] = true
    }
    guard names.contains("activityRecognition") else {
      result(status)
      return
    }
    requestMotionAuthorization { granted in
      status["activityRecognition"] = granted
      result(status)
    }
  }

  /// 「モーションとフィットネス」が許可されているか（まだ尋ねていなければ許可を求める）。
  /// 歩数計を使えない端末（シミュレータなど）では false
  private func requestMotionAuthorization(_ completion: @escaping (Bool) -> Void) {
    guard CMPedometer.isStepCountingAvailable() else {
      completion(false)
      return
    }
    switch CMPedometer.authorizationStatus() {
    case .authorized:
      completion(true)
    case .denied, .restricted:
      completion(false)
    case .notDetermined:
      // 歩数を一度問い合わせると許可のダイアログが出て、選ばれた後に結果が返る
      let now = Date()
      pedometer.queryPedometerData(from: now.addingTimeInterval(-60), to: now) { _, _ in
        DispatchQueue.main.async {
          completion(CMPedometer.authorizationStatus() == .authorized)
        }
      }
    @unknown default:
      completion(false)
    }
  }
}
