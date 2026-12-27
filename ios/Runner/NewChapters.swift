import BackgroundTasks
import Flutter
import Network
import UIKit
import UserNotifications
import app_links

final class NewChapters: NSObject, UNUserNotificationCenterDelegate {
  static let shared = NewChapters()

  private static let taskId = "app.tabiyomi.refresh"
  private static let enabledKey = "newChapterNotifications"
  private static let channelName = "com.kodjodevf.mangayomi.notifications"

  private var appChannel: FlutterMethodChannel?
  private var engine: FlutterEngine?
  private var engineChannel: FlutterMethodChannel?
  private var acting = false
  private var task: BGTask?
  private var actions: [(request: [String: Any], done: () -> Void)] = []
  private var waiting: [FlutterResult] = []

  private var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

  func register() {
    UNUserNotificationCenter.current().delegate = self
    BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskId, using: .main) { task in
      self.run(task)
    }
    _ = NotificationCenter.default.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { _ in
      self.appChannel = nil
    }
  }

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in self.handle(call, result) }
    appChannel = channel
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "idle":
      guard let engineChannel else { return result(nil) }
      waiting.append(result)
      engineChannel.invokeMethod("stop", arguments: nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.release() }
    case "authorize":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge]) { granted, _ in
        DispatchQueue.main.async { result(granted) }
      }
    case "blocked":
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        DispatchQueue.main.async {
          if settings.authorizationStatus == .denied {
            result("notifications")
          } else if UIApplication.shared.backgroundRefreshStatus != .available {
            result("refresh")
          } else {
            result(nil)
          }
        }
      }
    case "post":
      post(call.arguments as? [String: Any] ?? [:], result)
    case "badge":
      let count = call.arguments as? Int ?? 0
      UNUserNotificationCenter.current().setBadgeCount(count, withCompletionHandler: nil)
      result(nil)
    case "withdraw":
      UNUserNotificationCenter.current().removeAllDeliveredNotifications()
      result(nil)
    case "schedule":
      UserDefaults.standard.set(call.arguments as? Bool ?? false, forKey: Self.enabledKey)
      schedule()
      result(nil)
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func post(_ arguments: [String: Any], _ result: @escaping FlutterResult) {
    let content = UNMutableNotificationContent()
    content.title = arguments["title"] as? String ?? ""
    content.body = arguments["body"] as? String ?? ""
    content.userInfo = [
      "link": arguments["link"] as? String ?? "",
      "read": arguments["read"] as? String ?? "",
      "chapters": arguments["chapters"] as? [Int] ?? [],
    ]
    content.threadIdentifier = "new-chapters"
    content.badge = (arguments["badge"] as? Int).map { NSNumber(value: $0) }
    content.interruptionLevel = .passive
    if let image = arguments["image"] as? String,
       let cover = try? UNNotificationAttachment(identifier: "cover", url: URL(fileURLWithPath: image), options: nil) {
      content.attachments = [cover]
    }
    let name = arguments["category"] as? String ?? ""
    content.categoryIdentifier = name
    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    let add: () -> Void = {
      UNUserNotificationCenter.current().add(request) { _ in
        DispatchQueue.main.async { result(nil) }
      }
    }
    let buttons: [UNNotificationAction] = (arguments["actions"] as? [[String: String]] ?? []).map {
      UNNotificationAction(
        identifier: $0["id"] ?? "",
        title: $0["title"] ?? "",
        options: $0["id"] == "read" ? [.foreground] : []
      )
    }
    guard !buttons.isEmpty else { return add() }
    UNUserNotificationCenter.current().getNotificationCategories { known in
      var categories = known.filter { $0.identifier != name }
      categories.insert(UNNotificationCategory(identifier: name, actions: buttons, intentIdentifiers: []))
      UNUserNotificationCenter.current().setNotificationCategories(categories)
      add()
    }
  }

  private func schedule() {
    let scheduler = BGTaskScheduler.shared
    guard enabled else {
      scheduler.cancel(taskRequestWithIdentifier: Self.taskId)
      return
    }
    scheduler.getPendingTaskRequests { pending in
      if pending.contains(where: { $0.identifier == Self.taskId }) { return }
      let request = BGAppRefreshTaskRequest(identifier: Self.taskId)
      request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
      try? scheduler.submit(request)
    }
  }

  private func run(_ task: BGTask) {
    schedule()
    guard enabled, !ProcessInfo.processInfo.isLowPowerModeEnabled, self.task == nil, engine == nil else {
      task.setTaskCompleted(success: true)
      return
    }
    self.task = task
    task.expirationHandler = {
      DispatchQueue.main.async {
        (self.engineChannel ?? self.appChannel)?.invokeMethod("stop", arguments: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.finish(task, success: false) }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 28) { self.finish(task, success: false) }
    network { online, unmetered in
      guard self.task === task else { return }
      guard online else {
        self.finish(task, success: true)
        return
      }
      let request: [String: Any] = ["seconds": 20, "unmetered": unmetered]
      if let channel = self.appChannel {
        channel.invokeMethod("round", arguments: request) { _ in self.finish(task, success: true) }
      } else {
        self.startEngine(request) { self.finish(task, success: $0) }
      }
    }
  }

  private func finish(_ done: BGTask, success: Bool) {
    guard task === done else { return }
    task = nil
    done.setTaskCompleted(success: success)
  }

  private func act(_ action: String, _ chapters: [Int], _ completion: @escaping () -> Void) {
    var ended = false
    var time = UIBackgroundTaskIdentifier.invalid
    let end: () -> Void = {
      if ended { return }
      ended = true
      completion()
      if time != .invalid { UIApplication.shared.endBackgroundTask(time) }
    }
    let stop: () -> Void = {
      (self.engineChannel ?? self.appChannel)?.invokeMethod("stop", arguments: nil)
    }
    time = UIApplication.shared.beginBackgroundTask(withName: "newChapterAction") {
      stop()
      end()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 28) { end() }
    let request: [String: Any] = ["action": action, "chapters": chapters, "seconds": 20]
    if let channel = appChannel {
      channel.invokeMethod("act", arguments: request) { _ in end() }
    } else {
      actions.append((request, end))
      if engine == nil { nextAction() } else if !acting { stop() }
    }
  }

  private func nextAction() {
    guard engine == nil else { return }
    if actions.isEmpty { return release() }
    let next = actions.removeFirst()
    if let channel = appChannel {
      channel.invokeMethod("act", arguments: next.request) { _ in next.done() }
      nextAction()
    } else {
      startEngine(next.request) { _ in next.done() }
    }
  }

  private func startEngine(_ request: [String: Any], _ done: @escaping (Bool) -> Void) {
    let engine = FlutterEngine(name: "newChapters", project: nil, allowHeadlessExecution: true)
    guard engine.run(withEntrypoint: "backgroundCheck", libraryURI: "package:mangayomi/background_check.dart") else {
      done(false)
      return nextAction()
    }
    GeneratedPluginRegistrant.register(with: engine)
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "request":
        result(request)
      case "done":
        result(nil)
        done(call.arguments as? Bool ?? false)
        DispatchQueue.main.async {
          self.engineChannel = nil
          self.engine?.destroyContext()
          self.engine = nil
          self.nextAction()
        }
      default:
        self.handle(call, result)
      }
    }
    self.engine = engine
    engineChannel = channel
    acting = request["action"] != nil
  }

  private func release() {
    let calls = waiting
    waiting = []
    calls.forEach { $0(nil) }
  }

  private func network(_ done: @escaping (_ online: Bool, _ unmetered: Bool) -> Void) {
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { path in
      monitor.pathUpdateHandler = nil
      monitor.cancel()
      done(path.status == .satisfied, !path.isExpensive && !path.isConstrained)
    }
    monitor.start(queue: .main)
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.list, .badge])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    var opens: String?
    switch response.actionIdentifier {
    case UNNotificationDefaultActionIdentifier:
      opens = info["link"] as? String
    case "read":
      opens = info["read"] as? String
    case "mark", "download":
      return act(response.actionIdentifier, info["chapters"] as? [Int] ?? [], completionHandler)
    default:
      break
    }
    if let link = opens, let url = URL(string: link) {
      AppLinks.shared.handleLink(url: url)
    }
    completionHandler()
  }
}
