import Foundation
import UserNotifications

/// The scripts' `$notification.post`, which no app hears while it is not running.
enum ScriptNotifications {
  static func watch() {
    let watched = concord_watch_notifications(
      { _, data, length in
        guard let data else { return true }
        ScriptNotifications.post(Data(bytes: data, count: length))
        return true
      }, nil, nil)
    if watched != 0 { TunnelLog.write("script notifications not watched: \(watched)") }
  }

  private static func post(_ data: Data) {
    guard let note = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
    let content = UNMutableNotificationContent()
    content.title = note["title"] as? String ?? ""
    let script = note["script"] as? String ?? "script"
    let subtitle = note["subtitle"] as? String ?? ""
    content.subtitle = subtitle.isEmpty ? script : "\(script) · \(subtitle)"
    content.threadIdentifier = script
    content.body = note["body"] as? String ?? ""
    if let url = note["url"] as? String, !url.isEmpty { content.userInfo = ["url": url] }
    let request = UNNotificationRequest(
      identifier: "\(script)-\(Date().timeIntervalSince1970)", content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request) { error in
      if let error { TunnelLog.write("script notification not posted: \(error)") }
    }
  }
}
