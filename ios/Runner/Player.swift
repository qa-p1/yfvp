import AVFoundation
import AVKit
import Flutter
import MediaPlayer
import Network
import UIKit

/// Apple's own player, so the small window over other apps, AirPlay, the lock screen, headphones and the car all work the way
/// they do in every other app. Dart tells it what to play and hears back what happens. There is one for the whole app.
final class Player: NSObject {
  static let shared = Player()

  private let player = AVPlayer()
  private let net = NWPathMonitor()
  private let surface = Surface()
  private var pip: AVPictureInPictureController?
  private var events: FlutterEventSink?
  private var ticker: Any?
  private var watching: [NSKeyValueObservation] = []
  private var itemWatching: [NSKeyValueObservation] = []
  private var rate: Float = 1
  private var wanted = false
  private var language = ""
  private var startAt = 0.0
  private var background = true
  private var autoPip = true
  private var listenOnly = false
  private var pipOn = false
  private var info: [String: Any] = [:]
  private var artwork = ""
  private var jump = 10.0
  private var limit = CGSize.zero
  private let volume = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 10, height: 10))
  private let routes = AVRoutePickerView(frame: .zero)

  func attach(_ registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "yfvp/player", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    FlutterEventChannel(name: "yfvp/player/events", binaryMessenger: registrar.messenger()).setStreamHandler(self)
    registrar.register(SurfaceFactory(surface), withId: "yfvp/video")

    net.start(queue: .global(qos: .utility))
    surface.layer.backgroundColor = UIColor.black.cgColor
    surface.playerLayer.player = player
    surface.playerLayer.videoGravity = .resizeAspect
    player.allowsExternalPlayback = true
    player.usesExternalPlaybackWhileExternalScreenIsActive = true
    player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    player.automaticallyWaitsToMinimizeStalling = true

    if AVPictureInPictureController.isPictureInPictureSupported() {
      pip = AVPictureInPictureController(playerLayer: surface.playerLayer)
      pip?.delegate = self
      pip?.canStartPictureInPictureAutomaticallyFromInline = autoPip
    }
    watching = [
      player.observe(\.timeControlStatus) { [weak self] _, _ in DispatchQueue.main.async { self?.state() } },
      player.observe(\.isExternalPlaybackActive) { [weak self] p, _ in
        DispatchQueue.main.async { self?.send(["tv": p.isExternalPlaybackActive]) }
      },
    ]
    ticker = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in self?.tick() }
    let n = NotificationCenter.default
    n.addObserver(self, selector: #selector(ended), name: .AVPlayerItemDidPlayToEndTime, object: nil)
    n.addObserver(self, selector: #selector(stalled), name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
    n.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
    n.addObserver(self, selector: #selector(routeChanged), name: AVAudioSession.routeChangeNotification, object: nil)
    n.addObserver(self, selector: #selector(wentAway), name: UIApplication.didEnterBackgroundNotification, object: nil)
    n.addObserver(self, selector: #selector(cameBack), name: UIApplication.willEnterForegroundNotification, object: nil)
    remote()
  }

  // MARK: What Dart asks for

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "open": open(a)
    case "play":
      wanted = true
      session()
      player.playImmediately(atRate: rate)
    case "pause":
      wanted = false
      player.pause()
    case "seek":
      seek(a["to"] as? Double ?? 0, exact: a["exact"] as? Bool ?? true)
    case "rate":
      rate = Float(a["to"] as? Double ?? 1)
      player.defaultRateIfPossible(rate)
      if player.timeControlStatus != .paused { player.rate = rate }
      nowPlaying()
    case "volume": player.volume = Float(a["to"] as? Double ?? 1)
    case "limit":
      limit = CGSize(width: a["width"] as? Double ?? 0, height: a["height"] as? Double ?? 0)
      player.currentItem?.preferredMaximumResolution = listenOnly ? CGSize(width: 256, height: 256) : limit
    case "fill": surface.playerLayer.videoGravity = (a["on"] as? Bool ?? false) ? .resizeAspectFill : .resizeAspect
    case "choices":
      background = a["background"] as? Bool ?? true
      autoPip = a["pip"] as? Bool ?? true
      jump = a["jump"] as? Double ?? 10
      pip?.canStartPictureInPictureAutomaticallyFromInline = autoPip && !listenOnly
      MPRemoteCommandCenter.shared().skipForwardCommand.preferredIntervals = [NSNumber(value: jump)]
      MPRemoteCommandCenter.shared().skipBackwardCommand.preferredIntervals = [NSNumber(value: jump)]
    case "listen":
      listenOnly = a["on"] as? Bool ?? false
      player.currentItem?.preferredMaximumResolution = listenOnly ? CGSize(width: 256, height: 256) : limit
      pip?.canStartPictureInPictureAutomaticallyFromInline = autoPip && !listenOnly
    case "info": describe(a)
    case "around":
      let c = MPRemoteCommandCenter.shared()
      c.nextTrackCommand.isEnabled = a["next"] as? Bool ?? false
      c.previousTrackCommand.isEnabled = a["previous"] as? Bool ?? false
    case "wifi": return result(!net.currentPath.isExpensive)
    case "canPip": return result(pip != nil)
    case "pip":
      guard let pip else { return result(false) }
      if a["on"] as? Bool ?? true { pip.startPictureInPicture() } else { pip.stopPictureInPicture() }
      return result(pip.isPictureInPicturePossible || pip.isPictureInPictureActive)
    case "tv":
      let button = routes.subviews.compactMap { $0 as? UIButton }.first
      button?.sendActions(for: .touchUpInside)
      return result(button != nil)
    case "brightness":
      if let to = a["to"] as? Double { UIScreen.main.brightness = to }
      return result(Double(UIScreen.main.brightness))
    case "loudness":
      if let to = a["to"] as? Double { slider()?.value = Float(to) }
      return result(Double(AVAudioSession.sharedInstance().outputVolume))
    case "hevc": return result(AVPlayer.isPlayable("video/mp4; codecs=\"\(a["codec"] as? String ?? "")\""))
    case "close": close()
    default: return result(FlutterMethodNotImplemented)
    }
    result(nil)
  }

  private func slider() -> UISlider? {
    if volume.superview == nil { surface.window?.addSubview(volume) }
    return volume.subviews.compactMap { $0 as? UISlider }.first
  }

  private func session() {
    let s = AVAudioSession.sharedInstance()
    do {
      try s.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo, options: [])
    } catch {
      // Without this one the sound would stop with the screen.
      try? s.setCategory(.playback, mode: .moviePlayback)
    }
    try? s.setActive(true)
  }

  private func open(_ a: [String: Any]) {
    guard let text = a["url"] as? String, let url = text.hasPrefix("/") ? URL(fileURLWithPath: text) : URL(string: text) else {
      return send(["error": "no address"])
    }
    session()
    language = a["language"] as? String ?? ""
    startAt = a["start"] as? Double ?? 0
    rate = Float(a["rate"] as? Double ?? 1)
    wanted = a["play"] as? Bool ?? true
    limit = CGSize(width: a["width"] as? Double ?? 0, height: a["height"] as? Double ?? 0)
    var options: [String: Any] = [:]
    if let h = a["headers"] as? [String: String], !h.isEmpty { options["AVURLAssetHTTPHeaderFieldsKey"] = h }
    let item = AVPlayerItem(asset: AVURLAsset(url: url, options: options))
    item.audioTimePitchAlgorithm = .timeDomain
    item.preferredForwardBufferDuration = 0
    item.preferredMaximumResolution = listenOnly ? CGSize(width: 256, height: 256) : limit
    itemWatching = [
      item.observe(\.status) { [weak self] i, _ in DispatchQueue.main.async { self?.ready(i) } },
      item.observe(\.presentationSize) { [weak self] i, _ in
        DispatchQueue.main.async { self?.send(["width": i.presentationSize.width, "height": i.presentationSize.height]) }
      },
      item.observe(\.isPlaybackBufferEmpty) { [weak self] _, _ in DispatchQueue.main.async { self?.state() } },
    ]
    player.defaultRateIfPossible(rate)
    player.replaceCurrentItem(with: item)
    if startAt > 0 { item.seek(to: CMTime(seconds: startAt, preferredTimescale: 600), completionHandler: nil) }
    if wanted { player.playImmediately(atRate: rate) }
  }

  private func ready(_ item: AVPlayerItem) {
    guard item === player.currentItem else { return }
    switch item.status {
    case .readyToPlay:
      let d = item.duration.seconds
      send(["ready": true, "length": d.isFinite ? d : 0])
      originalVoice(item)
      if wanted && player.timeControlStatus == .paused { player.playImmediately(atRate: rate) }
      nowPlaying()
    case .failed:
      let e = item.error as NSError?
      send(["error": "\(e?.domain ?? "") \(e?.code ?? 0) \(e?.localizedDescription ?? "")"])
    default: break
    }
  }

  /// YouTube puts dubbed voices beside the real one, and iPhones pick the one in their own language. Not here.
  private func originalVoice(_ item: AVPlayerItem) {
    guard !language.isEmpty else { return }
    let wantedLanguage = language
    Task { @MainActor in
      guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
      let options = group.options
      guard options.count > 1 else { return }
      let hit =
        options.first { $0.displayName.lowercased().contains("original") }
        ?? options.first { ($0.extendedLanguageTag ?? "").lowercased() == wantedLanguage.lowercased() }
        ?? options.first { ($0.extendedLanguageTag ?? "").lowercased().hasPrefix(wantedLanguage.lowercased().prefix(2)) }
      if let hit { item.select(hit, in: group) }
    }
  }

  private func seek(_ to: Double, exact: Bool) {
    let slack = exact ? CMTime.zero : CMTime(seconds: 2, preferredTimescale: 600)
    player.seek(to: CMTime(seconds: max(0, to), preferredTimescale: 600), toleranceBefore: slack, toleranceAfter: slack) {
      [weak self] _ in
      self?.tick()
      self?.nowPlaying()
    }
  }

  private func close() {
    wanted = false
    pip?.stopPictureInPicture()
    player.pause()
    itemWatching = []
    player.replaceCurrentItem(with: nil)
    info = [:]
    artwork = ""
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  // MARK: What Dart hears

  private func send(_ m: [String: Any]) { events?(m) }

  private func tick() {
    guard let item = player.currentItem else { return }
    let t = player.currentTime().seconds
    guard t.isFinite else { return }
    let end = item.loadedTimeRanges.map { $0.timeRangeValue }.first { $0.containsTime(player.currentTime()) }?.end.seconds
    var m: [String: Any] = ["at": t]
    if let end, end.isFinite { m["loaded"] = end }
    let d = item.duration.seconds
    if d.isFinite {
      m["length"] = d
    } else if let r = item.seekableTimeRanges.last?.timeRangeValue, r.end.seconds.isFinite {
      m["length"] = r.end.seconds
    }
    send(m)
  }

  private func state() {
    send(["playing": player.timeControlStatus != .paused, "waiting": player.timeControlStatus == .waitingToPlayAtSpecifiedRate])
    nowPlaying()
  }

  @objc private func ended(_ n: Notification) {
    guard n.object as? AVPlayerItem === player.currentItem else { return }
    send(["ended": true])
  }

  @objc private func stalled(_ n: Notification) {
    guard n.object as? AVPlayerItem === player.currentItem else { return }
    let e = n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
    send(["error": "\(e?.domain ?? "") \(e?.code ?? 0) \(e?.localizedDescription ?? "")"])
  }

  /// A call came in. After it the video goes on, but only if it was playing before.
  @objc private func interrupted(_ n: Notification) {
    guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let kind = AVAudioSession.InterruptionType(rawValue: raw)
    else { return }
    if kind == .ended, wanted, let o = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
      AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume)
    {
      session()
      player.playImmediately(atRate: rate)
    }
  }

  /// Headphones out: quiet, not the loudspeaker in the bus.
  @objc private func routeChanged(_ n: Notification) {
    guard let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
    else { return }
    DispatchQueue.main.async {
      self.wanted = false
      self.player.pause()
    }
  }

  @objc private func wentAway() {
    if player.isExternalPlaybackActive { return }
    // The small window may just be opening. Taking the picture away now would close it, so look a moment later.
    var rest = UIBackgroundTaskIdentifier.invalid
    rest = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(rest) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in
      defer { UIApplication.shared.endBackgroundTask(rest) }
      guard UIApplication.shared.applicationState == .background, !pipOn, pip?.isPictureInPictureActive != true else { return }
      if !background {
        wanted = false
        player.pause()
      } else if wanted, player.timeControlStatus == .paused {
        // The system stopped it because of the picture. Without the picture the sound goes on.
        surface.playerLayer.player = nil
        session()
        player.playImmediately(atRate: rate)
      }
    }
  }

  @objc private func cameBack() {
    if surface.playerLayer.player == nil { surface.playerLayer.player = player }
  }

  // MARK: Lock screen, headphones, car

  private func remote() {
    let c = MPRemoteCommandCenter.shared()
    func on(_ cmd: MPRemoteCommand, _ run: @escaping (MPRemoteCommandEvent) -> Void) {
      cmd.addTarget { e in
        run(e)
        return .success
      }
    }
    on(c.playCommand) { [weak self] _ in self?.send(["do": "play"]) }
    on(c.pauseCommand) { [weak self] _ in self?.send(["do": "pause"]) }
    on(c.togglePlayPauseCommand) { [weak self] _ in self?.send(["do": "toggle"]) }
    on(c.nextTrackCommand) { [weak self] _ in self?.send(["do": "next"]) }
    on(c.previousTrackCommand) { [weak self] _ in self?.send(["do": "previous"]) }
    c.skipForwardCommand.preferredIntervals = [10]
    c.skipBackwardCommand.preferredIntervals = [10]
    on(c.skipForwardCommand) { [weak self] _ in self?.send(["do": "forward"]) }
    on(c.skipBackwardCommand) { [weak self] _ in self?.send(["do": "back"]) }
    on(c.changePlaybackPositionCommand) { [weak self] e in
      if let e = e as? MPChangePlaybackPositionCommandEvent { self?.send(["do": "seek", "to": e.positionTime]) }
    }
    c.nextTrackCommand.isEnabled = false
    c.previousTrackCommand.isEnabled = false
  }

  private func describe(_ a: [String: Any]) {
    info[MPMediaItemPropertyTitle] = a["title"] as? String ?? ""
    info[MPMediaItemPropertyArtist] = a["channel"] as? String ?? ""
    info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.video.rawValue
    info[MPNowPlayingInfoPropertyIsLiveStream] = a["live"] as? Bool ?? false
    let art = a["picture"] as? String ?? ""
    if art != artwork {
      artwork = art
      info[MPMediaItemPropertyArtwork] = nil
      if let bytes = a["pictureBytes"] as? FlutterStandardTypedData, let image = UIImage(data: bytes.data) {
        info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
      }
    } else if let bytes = a["pictureBytes"] as? FlutterStandardTypedData, let image = UIImage(data: bytes.data) {
      info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
    nowPlaying()
  }

  private func nowPlaying() {
    guard let item = player.currentItem, !info.isEmpty else { return }
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0
    info[MPNowPlayingInfoPropertyPlaybackRate] = player.timeControlStatus == .playing ? Double(rate) : 0
    info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
    if item.duration.seconds.isFinite { info[MPMediaItemPropertyPlaybackDuration] = item.duration.seconds }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }
}

extension Player: FlutterStreamHandler {
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.events = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    events = nil
    return nil
  }
}

extension Player: AVPictureInPictureControllerDelegate {
  func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) { pipOn = true }

  func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { send(["pip": true]) }

  func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
    pipOn = false
    send(["pip": false])
    // Closed with the cross while the phone shows something else: the person is done with it.
    if UIApplication.shared.applicationState == .background {
      wanted = false
      player.pause()
    }
  }

  func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
    pipOn = false
    send(["pip": false])
  }

  func pictureInPictureController(
    _ c: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void
  ) {
    send(["do": "show"])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { done(true) }
  }
}

extension AVPlayer {
  fileprivate func defaultRateIfPossible(_ r: Float) {
    if #available(iOS 16.0, *) { defaultRate = r }
  }

  fileprivate static func isPlayable(_ mime: String) -> Bool { AVURLAsset.isPlayableExtendedMIMEType(mime) }
}

/// The picture. There is only one, and it moves to whoever shows it, so nothing blinks when the video becomes small.
final class Surface: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private final class SurfaceFactory: NSObject, FlutterPlatformViewFactory {
  init(_ surface: Surface) { self.surface = surface }
  private let surface: Surface

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    Holder(frame, surface)
  }
}

private final class Holder: NSObject, FlutterPlatformView {
  init(_ frame: CGRect, _ surface: Surface) {
    box.frame = frame
    box.isUserInteractionEnabled = false
    super.init()
    surface.frame = box.bounds
    surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    box.addSubview(surface)
  }
  private let box = UIView()
  func view() -> UIView { box }
}
