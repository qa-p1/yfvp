import AVFoundation
import UIKit

/// Another app with a video that has sound. It takes the sound of the phone, and gives it back only when it is asked to be polite.
@main
final class Reel: UIResponder, UIApplicationDelegate {
  var window: UIWindow?
  private var player: AVAudioPlayer?

  func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    window = UIWindow(frame: UIScreen.main.bounds)
    window?.rootViewController = UIViewController()
    window?.rootViewController?.view.backgroundColor = .purple
    window?.makeKeyAndVisible()
    let s = AVAudioSession.sharedInstance()
    do {
      try s.setCategory(.playback)
      try s.setActive(true)
      player = try AVAudioPlayer(contentsOf: Bundle.main.url(forResource: "reel", withExtension: "wav")!)
      player?.numberOfLoops = -1
      print("reel plays: \(player?.play() ?? false)")
    } catch { print("reel: \(error)") }
    if let i = CommandLine.arguments.firstIndex(of: "--polite"), let n = Double(CommandLine.arguments[i + 1]) {
      DispatchQueue.main.asyncAfter(deadline: .now() + n) {
        self.player?.stop()
        try? s.setActive(false, options: .notifyOthersOnDeactivation)
        print("reel is over")
      }
    }
    fflush(stdout)
    return true
  }
}
