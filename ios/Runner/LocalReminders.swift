import Flutter
import Foundation
import UserNotifications

final class LocalReminders: NSObject, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  private let prefix = "plan."
  private var route: String?
  private var generation = 0
  private var restGeneration = 0
  var changed: (() -> Void)?

  func userNotificationCenter(_ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void) {
    let request = response.notification.request
    DispatchQueue.main.async {
      if request.identifier.hasPrefix(self.prefix),
        let target = request.content.userInfo["route"] as? String {
        self.route = target
        self.changed?()
      }
      completionHandler()
    }
  }

  private func error(_ text: String) -> FlutterError {
    FlutterError(code: "notification", message: text, details: nil)
  }

  func handle(_ method: String, _ args: [String: Any], _ result: @escaping FlutterResult) {
    switch method {
    case "privacyLock":
      generation += 1
      restGeneration += 1
      route = nil
      center.removeAllPendingNotificationRequests()
      center.removeAllDeliveredNotifications()
      result(nil)
    case "takeRoute":
      let pending = route
      route = nil
      result(pending)
    case "permission":
      center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
        DispatchQueue.main.async { result(granted) }
      }
    case "cancel":
      restGeneration += 1
      center.removePendingNotificationRequests(withIdentifiers: ["rest"])
      center.removeDeliveredNotifications(withIdentifiers: ["rest"])
      result(nil)
    case "alarm", "test":
      let test = method == "test"
      let record = args["id"] as? Int == 2
      let id = test ? "test" : (record ? "personalBest" : "rest")
      let at = (args["at"] as? NSNumber)?.doubleValue ?? 0
      let delay = test ? 2 : at / 1000 - Date().timeIntervalSince1970
      guard delay > 0 else { result(nil); return }
      let content = UNMutableNotificationContent()
      content.title = args["title"] as? String ?? "تماريني"
      content.body = args["body"] as? String ?? "تنبيه تجريبي"
      if args["sound"] as? Bool != false { content.sound = .default }
      let trigger: UNNotificationTrigger? = record ? nil : UNTimeIntervalNotificationTrigger(timeInterval: max(1, delay), repeats: false)
      let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
      let ticket = restGeneration
      center.add(request) { failure in
        DispatchQueue.main.async {
          if !test && ticket != self.restGeneration { result(nil); return }
          if let failure = failure {
            result(self.error(failure.localizedDescription))
          } else { result(nil) }
        }
      }
    case "sync":
      guard let rows = args["events"] as? [[String: Any]], rows.count <= 62 else {
        result(error("عدد مواعيد الإشعارات خارج الحد.")); return
      }
      generation += 1
      let ticket = generation
      center.getNotificationSettings { settings in
        let allowed = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
        self.center.getPendingNotificationRequests { existing in
          DispatchQueue.main.async {
            guard ticket == self.generation else { result(nil); return }
            self.reconcile(allowed ? rows : [], existing, allowed, ticket, result)
          }
        }
      }
    default: result(FlutterMethodNotImplemented)
    }
  }

  static func trigger(_ row: [String: Any]) -> UNCalendarNotificationTrigger? {
    if let day = row["weekday"] as? Int {
      guard let zone = row["zone"] as? String, let tz = TimeZone(identifier: zone),
        let hour = row["hour"] as? Int, let minute = row["minute"] as? Int,
        (1...7).contains(day), (0...23).contains(hour), (0...59).contains(minute)
        else { return nil }
      var dc = DateComponents()
      dc.calendar = Calendar(identifier: .gregorian)
      dc.timeZone = tz
      dc.weekday = day % 7 + 1
      dc.hour = hour
      dc.minute = minute
      dc.second = 0
      return UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)
    }
    guard let at = row["at"] as? NSNumber else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let date = Date(timeIntervalSince1970: at.doubleValue / 1000)
    var dc = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    dc.calendar = cal
    dc.timeZone = cal.timeZone
    return UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)
  }

  // Reuse unchanged requests. Updating by identifier replaces the old request.
  private func reconcile(_ rows: [[String: Any]], _ existing: [UNNotificationRequest],
                         _ allowed: Bool, _ ticket: Int, _ result: @escaping FlutterResult) {
    let current = Dictionary(uniqueKeysWithValues: existing.map { ($0.identifier, $0) })
    var desired = Set<String>()
    var updates = [UNNotificationRequest]()
    for row in rows {
      guard let key = row["id"] as? String, let trigger = Self.trigger(row),
        let title = row["title"] as? String, let body = row["body"] as? String,
        let route = row["route"] as? String,
        let serialized = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) else {
        result(error("تعذرت قراءة أحد مواعيد التنبيهات.")); return
      }
      guard trigger.nextTriggerDate() != nil else { continue }
      let id = prefix + key
      guard desired.insert(id).inserted else { result(error("موعد مكرر.")); return }
      let fingerprint = serialized.base64EncodedString()
      if current[id]?.content.userInfo["version"] as? String == fingerprint { continue }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.userInfo = ["route": route, "version": fingerprint]
      if row["sound"] as? Bool == true { content.sound = .default }
      updates.append(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
    let unrelated = current.keys.filter { !$0.hasPrefix(prefix) && $0 != "rest" && $0 != "test" }
    guard desired.count + unrelated.count <= 62 else { result(error("امتلأت قائمة التنبيهات.")); return }
    let stale = current.keys.filter { $0.hasPrefix(prefix) && !desired.contains($0) }
    center.removePendingNotificationRequests(withIdentifiers: stale)
    let group = DispatchGroup()
    var firstError: Error?
    for request in updates {
      group.enter()
      center.add(request) { failure in
        DispatchQueue.main.async {
          if firstError == nil { firstError = failure }
          group.leave()
        }
      }
    }
    group.notify(queue: .main) {
      guard ticket == self.generation else { result(nil); return }
      if let failure = firstError { result(self.error(failure.localizedDescription)); return }
      self.center.getPendingNotificationRequests { actual in
        DispatchQueue.main.async {
          guard ticket == self.generation else { result(nil); return }
          let actualIDs = Set(actual.map { $0.identifier })
          if !desired.isSubset(of: actualIDs) {
            result(self.error("لم تُحجز جميع التنبيهات. افتح إعدادات التغذية للمراجعة.")); return
          }
          result(["notifications": allowed, "mealsChannel": allowed, "exact": false,
                  "scheduled": desired.count])
        }
      }
    }
  }
}
