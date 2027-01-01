import AVFoundation
import AudioToolbox
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let viewController = engineBridge.pluginRegistry as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "local_ai_notes/device",
        binaryMessenger: viewController.engine.binaryMessenger
      )
      channel.setMethodCallHandler { call, result in
        if call.method == "getTotalMemoryBytes" {
          result(NSNumber(value: ProcessInfo.processInfo.physicalMemory))
        } else if call.method == "vibrateShort" {
          UIImpactFeedbackGenerator(style: .light).impactOccurred()
          result(nil)
        } else if call.method == "playCompletionFeedback" {
          // iOS exposes no public ringer-mode API, so completion always
          // vibrates + plays a short system sound here (documented
          // limitation; Android honors silent/vibrate/normal).
          UIImpactFeedbackGenerator(style: .medium).impactOccurred()
          AudioServicesPlaySystemSound(1007)
          result(nil)
        } else if call.method == "beginModelWork" {
          // No foreground-service concept on iOS; authorization is
          // requested when the first completion notification posts.
          result(nil)
        } else if call.method == "endModelWork" {
          result(nil)
        } else if call.method == "showCompletionNotification" {
          // Best-effort local notification (iOS-unverified on this host).
          let args = call.arguments as? [String: Any]
          let title = args?["title"] as? String ?? "Local AI Notes"
          let body = args?["body"] as? String ?? ""
          let center = UNUserNotificationCenter.current()
          center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
              identifier: "model-completion-\(title.hashValue)",
              content: content,
              trigger: nil
            )
            center.add(request, withCompletionHandler: nil)
          }
          result(nil)
        } else if call.method == "getPermissionStatuses" {
          let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
          UNUserNotificationCenter.current().getNotificationSettings { settings in
            let notifications =
              settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            result([
              "microphone": microphone,
              "notifications": notifications,
              "installApps": false,
              "vibrate": true,
              "internet": true,
            ])
          }
        } else if call.method == "requestPermission" {
          let args = call.arguments as? [String: Any]
          let name = args?["name"] as? String ?? ""
          if name == "microphone" {
            AVCaptureDevice.requestAccess(for: .audio) { granted in result(granted) }
          } else if name == "notifications" {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
              result(granted)
            }
          } else {
            result(false)
          }
        } else if call.method == "openAppSettings" {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
          }
          result(nil)
        } else if call.method == "getAbi" {
          result("arm64")
        } else if call.method == "installApk" {
          result(FlutterError(code: "unsupported", message: "In-app installs are Android-only", details: nil))
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }
}
