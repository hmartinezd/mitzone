import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var presencePlayer: AVAudioPlayer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MitzonePresenceAudio")
    else { return }
    let channel = FlutterMethodChannel(
      name: "com.venkoi.mitzone/presence_audio",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      let clip: String
      switch call.method {
      case "activate": clip = "presence-on"
      case "stop": clip = "presence-off"
      default:
        result(FlutterMethodNotImplemented)
        return
      }

      if let self,
         UIApplication.shared.applicationState == .active,
         let path = Bundle.main.path(
           forResource: registrar.lookupKey(forAsset: "assets/audio/\(clip).wav"), ofType: nil
         ) {
        do {
          try AVAudioSession.sharedInstance().setCategory(.ambient)
          let player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
          self.presencePlayer?.stop()
          self.presencePlayer = player
          player.play()
        } catch {
          // Audio feedback must never affect Presence.
        }
      }
      result(nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(stopPresenceAudio(_:)), name: UIScene.willDeactivateNotification,
      object: nil
    )
  }

  @objc private func stopPresenceAudio(_ notification: Notification) {
    presencePlayer?.stop()
  }
}
