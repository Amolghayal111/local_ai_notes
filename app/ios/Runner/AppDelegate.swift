import AudioToolbox
import Flutter
import UIKit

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
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }
}
