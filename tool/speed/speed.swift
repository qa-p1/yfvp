import AVFoundation
import MediaToolbox

// speed <list | files | file> <address of the folder> <speed>: plays one second and a half, changes the speed like yfvp does, and tells
// how fast it really went, how long it stood, how many pictures came and how much sound.

let kind = CommandLine.arguments[1], base = CommandLine.arguments[2], fast = Float(CommandLine.arguments[3])!
final class Heard { static var frames = 0; static var loud = 0 }

func tap(_ item: AVPlayerItem, _ track: AVAssetTrack) {
  var c = MTAudioProcessingTapCallbacks(
    version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: nil, init: { _, _, out in out.pointee = nil }, finalize: nil, prepare: nil,
    unprepare: nil,
    process: { tap, count, _, list, got, flags in
      MTAudioProcessingTapGetSourceAudio(tap, count, list, flags, nil, got)
      var top: Float = 0
      for b in UnsafeMutableAudioBufferListPointer(list) {
        guard let d = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
        for i in 0..<Int(b.mDataByteSize) / 4 { top = max(top, abs(d[i])) }
      }
      Heard.frames += got.pointee
      if top > 0.01 { Heard.loud += got.pointee }
    })
  let p = AVMutableAudioMixInputParameters(track: track)
  #if OLD_TAP
    var t: Unmanaged<MTAudioProcessingTap>?
    guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &c, kMTAudioProcessingTapCreationFlag_PostEffects, &t) == noErr else { return }
    p.audioTapProcessor = t?.takeRetainedValue()
  #else
    var t: MTAudioProcessingTap?
    guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &c, kMTAudioProcessingTapCreationFlag_PostEffects, &t) == noErr else { return }
    p.audioTapProcessor = t
  #endif
  let mix = AVMutableAudioMix()
  mix.inputParameters = [p]
  item.audioMix = mix
}

func make() async throws -> AVPlayerItem {
  if kind == "list" { return AVPlayerItem(url: URL(string: base + "/all.m3u8")!) }
  if kind == "sound" { return AVPlayerItem(url: URL(string: base + "/a.m3u8")!) }
  let v = AVURLAsset(url: URL(string: base + "/v.mp4")!), a = AVURLAsset(url: URL(string: base + "/a.mp4")!)
  let vt = try await v.loadTracks(withMediaType: .video)[0], at = try await a.loadTracks(withMediaType: .audio)[0]
  let long = try await v.load(.duration)
  let both = AVMutableComposition()
  let cv = both.addMutableTrack(withMediaType: .video, preferredTrackID: 1)!, ca = both.addMutableTrack(withMediaType: .audio, preferredTrackID: 2)!
  try cv.insertTimeRange(CMTimeRange(start: .zero, duration: long), of: vt, at: .zero)
  try ca.insertTimeRange(CMTimeRange(start: .zero, duration: long), of: at, at: .zero)
  let i = AVPlayerItem(asset: both)
  tap(i, ca)
  return i
}

Task { @MainActor in
  let began = Date()
  let item = try await make()
  item.audioTimePitchAlgorithm = .timeDomain
  let out = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
  item.add(out)
  let player = AVPlayer(playerItem: item)
  player.playImmediately(atRate: 1)
  while item.status != .readyToPlay || player.currentTime().seconds < 1.5 {
    if item.status == .failed || Date().timeIntervalSince(began) > 40 {
      print("\(kind) \(fast): never began, \(String(describing: item.error))")
      exit(1)
    }
    try await Task.sleep(nanoseconds: 50_000_000)
  }
  let ready = Date().timeIntervalSince(began) - 1.5
  func run(_ rate: Float, _ seconds: Double) async throws {
    if #available(iOS 16, macOS 13, *) { player.defaultRate = rate }
    player.rate = rate
    Heard.frames = 0
    Heard.loud = 0
    let t0 = Date(), p0 = player.currentTime().seconds
    var waits = 0, looks = 0, pictures = 0
    var last = CMTime.invalid
    while Date().timeIntervalSince(t0) < seconds {
      try await Task.sleep(nanoseconds: 10_000_000)
      looks += 1
      if player.timeControlStatus != .playing { waits += 1 }
      let at = item.currentTime()
      var shown = CMTime.invalid
      if out.hasNewPixelBuffer(forItemTime: at), out.copyPixelBuffer(forItemTime: at, itemTimeForDisplay: &shown) != nil, shown != last {
        pictures += 1
        last = shown
      }
    }
    let took = Date().timeIntervalSince(t0)
    print(
      String(
        format: "%@ asked %.2f: went %.2f, stood %d%%, %.0f pictures a second, sound %.0f%%, canPlayFastForward %@, begins after %.1f s", kind, rate,
        (player.currentTime().seconds - p0) / took, waits * 100 / max(1, looks), Double(pictures) / took,
        Double(Heard.loud) / 441 / took, item.canPlayFastForward ? "yes" : "no", ready))
  }
  try await run(2, 5)
  try await run(fast, 8)
  try await run(1, 3)
  exit(0)
}
RunLoop.main.run()
