import Flutter
import UIKit
import UserNotifications

/// The tunnel posts the scripts' notifications; in front, the app shows its own banner and they
/// go only to the list, where one the banner missed is still found.
/// A tapped one's link waits for the app, which opens it once the user confirms it.
final class ScriptNotificationOpener: NSObject, UNUserNotificationCenterDelegate {
  static let shared = ScriptNotificationOpener()
  var tapped: (() -> Void)?
  private var link: String?

  func take() -> String? {
    defer { link = nil }
    return link
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.list])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    defer { completionHandler() }
    guard let text = response.notification.request.content.userInfo["url"] as? String else { return }
    DispatchQueue.main.async {
      self.link = text
      self.tapped?()
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = ScriptNotificationOpener.shared
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "IosHostPlugin") {
      IosHostPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TunnelPlugin") {
      TunnelPlugin.register(with: registrar)
    }
  }
}
