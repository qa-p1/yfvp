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

  private var player = AVPlayer()
  private let net = NWPathMonitor()
  private let surface = Surface()
  lazy var turner = Turner(surface)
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

  /// A call, or another app with sound, took it away in the middle of a video.
  private var cut = false
  private var over = false
  private var quiet = 0
  private var awake = UIBackgroundTaskIdentifier.invalid
  private var work = UIBackgroundTaskIdentifier.invalid
  private var info: [String: Any] = [:]
  private var artwork = ""
  private var jump = 10.0

  /// Jumps that have not arrived. Until then the player still tells the old place, and the timeline would go back there.
  private var jumping = 0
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
    surface.playerLayer.videoGravity = .resizeAspect
    take(player)

    if AVPictureInPictureController.isPictureInPictureSupported() {
      pip = AVPictureInPictureController(playerLayer: surface.playerLayer)
      pip?.delegate = self
      pip?.canStartPictureInPictureAutomaticallyFromInline = autoPip
    }
    let n = NotificationCenter.default
    n.addObserver(self, selector: #selector(ended), name: .AVPlayerItemDidPlayToEndTime, object: nil)
    n.addObserver(self, selector: #selector(stalled), name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
    n.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
    n.addObserver(self, selector: #selector(routeChanged), name: AVAudioSession.routeChangeNotification, object: nil)
    n.addObserver(self, selector: #selector(wentAway), name: UIApplication.didEnterBackgroundNotification, object: nil)
    n.addObserver(self, selector: #selector(cameBack), name: UIApplication.willEnterForegroundNotification, object: nil)
    n.addObserver(self, selector: #selector(active), name: UIApplication.didBecomeActiveNotification, object: nil)
    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.watch() }
    n.addObserver(self, selector: #selector(held), name: UIDevice.orientationDidChangeNotification, object: nil)
    UIDevice.current.beginGeneratingDeviceOrientationNotifications()
    remote()
  }

  /// This one is seen and heard from now on.
  private func take(_ p: AVPlayer) {
    if let ticker { player.removeTimeObserver(ticker) }
    player = p
    p.allowsExternalPlayback = true
    p.usesExternalPlaybackWhileExternalScreenIsActive = true
    p.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    p.automaticallyWaitsToMinimizeStalling = true
    watching = [
      p.observe(\.timeControlStatus) { [weak self] _, _ in DispatchQueue.main.async { self?.state() } },
      p.observe(\.isExternalPlaybackActive) { [weak self] p, _ in
        DispatchQueue.main.async { self?.send(["tv": p.isExternalPlaybackActive]) }
      },
    ]
    ticker = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in self?.tick() }
    surface.playerLayer.player = p
  }

  @objc private func held() {
    let o = UIDevice.current.orientation
    if o.isLandscape { send(["sideways": true]) } else if o.isPortrait { send(["sideways": false]) }
  }

  // MARK: What Dart asks for

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "open": open(a)
    case "play":
      wanted = true
      over = false
      back()
      session()
      player.playImmediately(atRate: rate)
    case "pause":
      wanted = false
      back()
      player.pause()
    case "seek":
      seek(a["to"] as? Double ?? 0, exact: a["exact"] as? Bool ?? true)
    case "rate":
      rate = Float(a["to"] as? Double ?? 1)
      player.defaultRateIfPossible(rate)
      if player.timeControlStatus != .paused { player.rate = rate }
      nowPlaying()
    case "files": return files(a, result)
    #if DEBUG
      // What a call does, for tool/phone/hold.py: the simulator has none. The end is not told, as with many other apps.
      case "cut":
        player.pause()
        interrupted(
          Notification(
            name: AVAudioSession.interruptionNotification,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]))
    #endif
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
    case "busy":
      // A download gets a little time after the app was left. iPhones give about half a minute.
      UIApplication.shared.endBackgroundTask(work)
      work = .invalid
      if a["on"] as? Bool ?? false {
        work = UIApplication.shared.beginBackgroundTask { [weak self] in
          guard let self else { return }
          UIApplication.shared.endBackgroundTask(self.work)
          self.work = .invalid
        }
      }
    case "turnRest":
      turner.rest = (a["width"] as? Double).map { CGRect(x: a["x"] as? Double ?? 0, y: a["y"] as? Double ?? 0, width: $0, height: a["height"] as? Double ?? 0) }
    case "turnBegin": return turner.begin(full: a["full"] as? Bool ?? true, result)
    case "turnEnd": turner.end()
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
    over = false
    back()
    spare = nil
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
    look(item)
    player.defaultRateIfPossible(rate)
    jumping = 0
    player.replaceCurrentItem(with: item)
    if startAt > 0 { item.seek(to: CMTime(seconds: startAt, preferredTimescale: 600), completionHandler: nil) }
    if wanted { player.playImmediately(atRate: rate) }
  }

  private func look(_ item: AVPlayerItem) {
    itemWatching = [
      item.observe(\.status) { [weak self] i, _ in DispatchQueue.main.async { self?.ready(i) } },
      item.observe(\.presentationSize) { [weak self] i, _ in
        DispatchQueue.main.async { self?.send(["width": i.presentationSize.width, "height": i.presentationSize.height]) }
      },
      item.observe(\.isPlaybackBufferEmpty) { [weak self] _, _ in DispatchQueue.main.async { self?.state() } },
    ]
  }

  // MARK: Faster than twice

  /// Above twice the speed Apple's player goes through a list by its key pictures alone, and YouTube's lists have none: then it loads for
  /// ever. A picture and a sound in plain files play at any speed. So a second player opens those where the video will be in a moment,
  /// and takes over only when it has enough. Until then nobody sees or hears it. Answers whether it did.
  private var spare: AVPlayer?

  private func files(_ a: [String: Any], _ result: @escaping FlutterResult) {
    func at(_ k: String) -> URL? { (a[k] as? String).flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : URL(string: $0) } }
    guard let picture = at("picture"), let voice = at("sound"), let old = player.currentItem else { return result(false) }
    let next = AVPlayer()
    spare = next
    Task { @MainActor in
      let item = try? await Self.both(picture, voice)
      func no() {
        if self.spare === next { self.spare = nil }
        next.replaceCurrentItem(with: nil)
        result(false)
      }
      guard let item, self.spare === next, self.player.currentItem === old else { return no() }
      item.audioTimePitchAlgorithm = .timeDomain
      next.isMuted = true
      next.replaceCurrentItem(with: item)
      var goal = 0.0
      /// Where the video will be when this one is ready.
      func aim() async {
        goal = self.player.currentTime().seconds + 1.5 * Double(max(1, self.player.rate))
        _ = await next.seek(to: CMTime(seconds: goal, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
      }
      let began = Date()
      while item.status == .unknown, Date().timeIntervalSince(began) < 12 { try? await Task.sleep(nanoseconds: 50_000_000) }
      guard item.status == .readyToPlay, self.spare === next else { return no() }
      await aim()
      while Date().timeIntervalSince(began) < 20 {
        guard self.spare === next, self.player.currentItem === old, item.status == .readyToPlay else { return no() }
        let now = self.player.currentTime().seconds
        if now < goal - 8 {
          await aim()  // Somebody went back meanwhile.
        } else if item.isPlaybackLikelyToKeepUp || item.isPlaybackBufferFull {
          if now >= goal - 0.03 || self.player.timeControlStatus != .playing {
            self.swap(to: next, item, old)
            return result(true)
          }
        } else if now > goal + 0.5 {
          await aim()
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
      }
      no()
    }
  }

  private func swap(to next: AVPlayer, _ item: AVPlayerItem, _ old: AVPlayerItem) {
    let was = player
    spare = nil
    jumping = 0
    next.volume = was.volume
    next.isMuted = false
    if was.timeControlStatus != .playing { next.seek(to: was.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero) }
    look(item)
    take(next)
    next.defaultRateIfPossible(rate)
    if wanted, !cut { next.playImmediately(atRate: rate) }
    was.pause()
    was.replaceCurrentItem(with: nil)
    nowPlaying()
  }

  private static func both(_ picture: URL, _ voice: URL) async throws -> AVPlayerItem {
    let p = AVURLAsset(url: picture), v = AVURLAsset(url: voice), all = AVMutableComposition()
    guard let pt = try await p.loadTracks(withMediaType: .video).first, let vt = try await v.loadTracks(withMediaType: .audio).first,
      let cp = all.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
      let cv = all.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
    else { throw CocoaError(.fileReadCorruptFile) }
    let long = try await p.load(.duration), heard = try await v.load(.duration)
    try cp.insertTimeRange(CMTimeRange(start: .zero, duration: long), of: pt, at: .zero)
    try cv.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(long, heard)), of: vt, at: .zero)
    cp.preferredTransform = try await pt.load(.preferredTransform)
    return AVPlayerItem(asset: all)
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
    over = false
    // Before it is ready Apple's player takes a wish, but no question about it: that would end the whole app.
    guard let item = player.currentItem, item.status == .readyToPlay else {
      player.currentItem?.seek(to: CMTime(seconds: max(0, to), preferredTimescale: 600), completionHandler: nil)
      return
    }
    jumping += 1
    let slack = exact ? CMTime.zero : CMTime(seconds: 2, preferredTimescale: 600)
    player.seek(to: CMTime(seconds: max(0, to), preferredTimescale: 600), toleranceBefore: slack, toleranceAfter: slack) {
      [weak self] _ in
      DispatchQueue.main.async {
        guard let self else { return }
        self.jumping = max(0, self.jumping - 1)
        self.tick()
        self.nowPlaying()
      }
    }
  }

  private func close() {
    spare = nil
    wanted = false
    back()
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
    guard jumping == 0, let item = player.currentItem, item.status == .readyToPlay else { return }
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

  private var smallAndStopped: Bool {
    pipOn && !cut && !over && player.timeControlStatus == .paused && player.currentItem?.status == .readyToPlay
  }

  private func state() {
    // The button in the small window stops the player itself. That is a pause like any other. But a call stops it too, and says so only a
    // moment later.
    if smallAndStopped {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in if smallAndStopped { wanted = false } }
    }
    send(["playing": player.timeControlStatus != .paused, "waiting": player.timeControlStatus == .waitingToPlayAtSpecifiedRate])
    nowPlaying()
  }

  @objc private func ended(_ n: Notification) {
    guard n.object as? AVPlayerItem === player.currentItem else { return }
    over = true
    send(["ended": true])
  }

  @objc private func stalled(_ n: Notification) {
    guard n.object as? AVPlayerItem === player.currentItem else { return }
    let e = n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
    send(["error": "\(e?.domain ?? "") \(e?.code ?? 0) \(e?.localizedDescription ?? "")"])
  }

  /// A call came in, or a video in another app. After it this one goes on, but only if it was playing before. The system does not
  /// always say when it is over, and not always that yfvp may go on, so [watch] looks too.
  @objc private func interrupted(_ n: Notification) {
    guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let kind = AVAudioSession.InterruptionType(rawValue: raw)
    else { return }
    DispatchQueue.main.async { [self] in
      if kind == .ended { return goOn() }
      guard wanted, !cut else { return }
      cut = true
      quiet = 0
      // An app without a sound is put to sleep. For a short one it stays awake, to notice the end.
      awake = UIApplication.shared.beginBackgroundTask { [self] in rest() }
    }
  }

  private func rest() {
    UIApplication.shared.endBackgroundTask(awake)
    awake = .invalid
  }

  /// The interruption is over, or a person decided something meanwhile.
  private func back() {
    cut = false
    rest()
  }

  private func goOn() {
    guard cut else { return }
    guard wanted else { return back() }
    do { try AVAudioSession.sharedInstance().setActive(true) } catch { return }  // Still taken. Later then.
    back()
    player.playImmediately(atRate: rate)
  }

  @objc private func active() {
    if cut, !AVAudioSession.sharedInstance().isOtherAudioPlaying { goOn() }
  }

  /// Every two seconds: is what should play really playing?
  private func watch() {
    if cut {
      // Twice, because between two short videos it is quiet for a moment too.
      quiet = AVAudioSession.sharedInstance().isOtherAudioPlaying ? 0 : quiet + 1
      if quiet >= 2 { goOn() }
    } else if wanted, !over, !pipOn, player.timeControlStatus == .paused, player.currentItem?.status == .readyToPlay {
      // Something stopped it and told nobody.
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

  /// The place Flutter gave it.
  weak var home: UIView?

  /// True while it flies between the page and the whole screen.
  var away = false

  func goHome() {
    guard !away, let home else { return }
    transform = .identity
    backgroundColor = .black
    if superview !== home { home.addSubview(self) }
    frame = home.bounds
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
  }
}

/// Carries the picture from the page to the whole screen and back.
///
/// Flutter jumps to its new shape in the middle of a turn. So for that time the picture lies on a black cover above everything,
/// moves by itself, and the screen turns below the cover, where nobody sees it.
final class Turner {
  init(_ surface: Surface) { self.surface = surface }
  private let surface: Surface
  private var cover: UIView?
  private let back = UIView()
  private var ours = false
  private var full = false
  private var side: CGFloat = 1
  private var watchdog: DispatchWorkItem?

  /// Where the picture stands on the page. None when no page with a picture is open.
  var rest: CGRect?

  /// The shape of the video itself, without the black around it.
  private func shape(in box: CGSize) -> CGRect {
    let v = surface.playerLayer.player?.currentItem?.presentationSize ?? .zero
    let all = CGRect(origin: .zero, size: box)
    return v.width > 0 && v.height > 0 ? AVMakeRect(aspectRatio: v, insideRect: all) : all
  }

  /// Only size, place and turn change, never the shape: that is what stays smooth for a video.
  private func put(_ r: CGRect, turned: CGFloat = 0) {
    let own = surface.playerLayer.videoGravity == .resizeAspectFill ? CGRect(origin: .zero, size: surface.bounds.size) : shape(in: surface.bounds.size)
    let k = max(0.05, min(r.width / max(1, own.width), r.height / max(1, own.height)))
    surface.center = CGPoint(x: r.midX, y: r.midY)
    surface.transform = CGAffineTransform(rotationAngle: turned).scaledBy(x: k, y: k)
  }

  private func lift(dark: CGFloat) -> Bool {
    guard cover == nil, let window = surface.window, surface.superview != nil else { return false }
    let from = surface.convert(surface.bounds, to: window)
    let c = UIView(frame: window.bounds)
    c.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    c.isUserInteractionEnabled = false
    back.backgroundColor = .black
    back.alpha = dark
    // Larger than the screen, so no corner shows while it turns.
    back.frame = c.bounds.insetBy(dx: -600, dy: -600)
    back.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    c.addSubview(back)
    let long = max(window.bounds.width, window.bounds.height), short = min(window.bounds.width, window.bounds.height)
    surface.away = true
    surface.autoresizingMask = []
    surface.backgroundColor = .clear
    // What Flutter shows is the page's box. The picture fills it, or has black above and below in it.
    let seen = AVMakeRect(aspectRatio: shape(in: CGSize(width: long, height: short)).size, insideRect: from)
    surface.transform = .identity
    c.addSubview(surface)
    surface.bounds = CGRect(x: 0, y: 0, width: long, height: short)
    put(seen)
    window.addSubview(c)
    cover = c
    let w = DispatchWorkItem { [weak self] in self?.finish() }
    watchdog = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    return true
  }

  private func fly(_ seconds: Double, _ moves: @escaping () -> Void, then: @escaping () -> Void) {
    let a = UIViewPropertyAnimator(duration: seconds, dampingRatio: 0.92, animations: moves)
    a.addCompletion { _ in then() }
    a.startAnimation()
  }

  func begin(full: Bool, _ result: @escaping FlutterResult) {
    guard lift(dark: full ? 0 : 1), let cover else { return result(nil) }
    ours = true
    self.full = full
    guard full else {
      side = surface.window?.windowScene?.interfaceOrientation == .landscapeLeft ? -1 : 1
      return result("up")
    }
    // The way the phone is held already, or the usual one: its top to the left.
    side = UIDevice.current.orientation == .landscapeRight ? -1 : 1
    let b = cover.bounds
    fly(0.44) {
      self.surface.center = CGPoint(x: b.midX, y: b.midY)
      self.surface.transform = CGAffineTransform(rotationAngle: .pi / 2 * self.side)
      self.back.alpha = 1
    } then: {
      result(self.side > 0 ? "right" : "left")
    }
  }

  /// The screen has its new shape at once. The picture stays where the eye saw it.
  func turned(to size: CGSize) {
    guard ours, let cover else { return }
    let old = surface.center, k = hypot(surface.transform.a, surface.transform.b)
    cover.frame = CGRect(origin: .zero, size: size)
    if size.width > size.height {
      surface.transform = .identity
      surface.center = CGPoint(x: size.width / 2, y: size.height / 2)
    } else {
      surface.center = side > 0 ? CGPoint(x: size.width - old.y, y: old.x) : CGPoint(x: old.y, y: size.height - old.x)
      surface.transform = CGAffineTransform(rotationAngle: .pi / 2 * side).scaledBy(x: k, y: k)
    }
  }

  func end() {
    guard ours, cover != nil else { return }
    guard !full, let rest else { return finish() }
    fly(0.4) {
      self.put(rest)
      self.back.alpha = 0
    } then: {
      self.finish()
    }
  }

  private func finish() {
    watchdog?.cancel()
    watchdog = nil
    ours = false
    surface.away = false
    surface.goHome()
    cover?.removeFromSuperview()
    cover = nil
  }

  /// Called for every turn of the screen, before it happens.
  func willTurn(to size: CGSize, _ c: UIViewControllerTransitionCoordinator) {
    if ours {
      UIView.setAnimationsEnabled(false)
      c.animate(alongsideTransition: { _ in self.turned(to: size) }, completion: { _ in UIView.setAnimationsEnabled(true) })
      return
    }
    // The person turned the phone. The picture goes along with the screen.
    let wide = size.width > size.height
    guard let rest, lift(dark: wide ? 0 : 1) else { return }
    let long = max(size.width, size.height), short = min(size.width, size.height)
    c.animate(
      alongsideTransition: { _ in
        self.cover?.frame = CGRect(origin: .zero, size: size)
        if wide {
          self.surface.transform = .identity
          self.surface.center = CGPoint(x: long / 2, y: short / 2)
          self.back.alpha = 1
        } else {
          self.put(rest)
        }
      },
      completion: { _ in
        // Flutter needs a moment more for its first picture in the new shape.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
          UIView.animate(withDuration: wide ? 0 : 0.18, animations: { self.back.alpha = wide ? 1 : 0 }) { _ in self.finish() }
        }
      })
  }
}

/// The app's one screen. It says when it is about to turn.
final class Screen: FlutterViewController {
  override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
    Player.shared.turner.willTurn(to: size, coordinator)
    super.viewWillTransition(to: size, with: coordinator)
  }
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
    surface.home = box
    surface.goHome()
  }
  private let box = UIView()
  func view() -> UIView { box }
}
