import Cocoa
import FlutterMacOS
import UserNotifications

class MainFlutterWindow: NSWindow, UNUserNotificationCenterDelegate {
  private let prefix = "deadline."

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    UNUserNotificationCenter.current().delegate = self
    let channel = FlutterMethodChannel(
      name: "cz.pinwork/deadlines", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler(handleDeadlines)
    let backups = FlutterMethodChannel(
      name: "cz.pinwork/backups", binaryMessenger: flutterViewController.engine.binaryMessenger)
    backups.setMethodCallHandler { call, result in
      guard call.method == "save", let args = call.arguments as? [String: String],
            let source = args["source"], let destination = args["destination"] else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let data = try Data(contentsOf: URL(fileURLWithPath: source), options: .alwaysMapped)
          try data.write(to: URL(fileURLWithPath: destination), options: .atomic)
          DispatchQueue.main.async { result(nil) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "backup", message: error.localizedDescription, details: nil))
          }
        }
      }
    }

    super.awakeFromNib()
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter,
                              willPresent notification: UNNotification,
                              withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
    completion([.banner, .list, .sound])
  }

  private func handleDeadlines(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    func finish(_ value: Any?, _ error: Error? = nil) {
      DispatchQueue.main.async {
        if let error = error {
          result(FlutterError(code: "notifications", message: error.localizedDescription, details: nil))
        } else {
          result(value)
        }
      }
    }
    switch call.method {
    case "authorize":
      center.requestAuthorization(options: [.alert, .sound]) { allowed, error in
        finish(allowed, error)
      }
    case "pending":
      center.getPendingNotificationRequests { [prefix = self.prefix] requests in
        finish(requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
          .map { String($0.dropFirst(prefix.count)) })
      }
    case "cancel":
      guard let ids = call.arguments as? [String] else {
        result(FlutterError(code: "arguments", message: nil, details: nil))
        return
      }
      center.removePendingNotificationRequests(withIdentifiers: ids.map { prefix + $0 })
      result(nil)
    case "put":
      guard let args = call.arguments as? [String: Any],
            let id = args["id"] as? String, let ms = args["at"] as? NSNumber,
            let title = args["title"] as? String, let body = args["body"] as? String else {
        result(FlutterError(code: "arguments", message: nil, details: nil))
        return
      }
      let date = Date(timeIntervalSince1970: ms.doubleValue / 1000)
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.sound = .default
      var trigger: UNNotificationTrigger?
      if date > Date() {
        let parts = Calendar(identifier: .gregorian).dateComponents(
          [.year, .month, .day, .hour, .minute, .second], from: date)
        trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
      }
      center.add(UNNotificationRequest(identifier: prefix + id, content: content, trigger: trigger)) {
        finish(nil, $0)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
