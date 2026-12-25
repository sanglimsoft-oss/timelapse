import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let worker = DispatchQueue(label: "timelapse.video", qos: .userInitiated)
  private var brightness: CGFloat?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "timelapse/device",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let on = args["on"] as? Bool ?? false
    switch call.method {
    case "status":
      result(status())
    case "keepAwake":
      UIApplication.shared.isIdleTimerDisabled = on
      result(nil)
    case "dim":
      if on {
        if brightness == nil { brightness = UIScreen.main.brightness }
        UIScreen.main.brightness = 0.01
      } else if let old = brightness {
        UIScreen.main.brightness = old
        brightness = nil
      }
      result(nil)
    case "encode":
      background(result) {
        let size = try VideoWriter.encode(
          frames: args["frames"] as! [String],
          output: args["output"] as! String,
          width: args["width"] as! Int,
          height: args["height"] as! Int,
          shortSide: args["shortSide"] as! Int,
          fps: args["fps"] as! Int,
          bitrate: args["bitrate"] as! Int)
        return ["width": size.0, "height": size.1]
      }
    case "join":
      background(result) {
        try VideoWriter.join(
          inputs: args["inputs"] as! [String], output: args["output"] as! String)
        return nil
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func background(_ result: @escaping FlutterResult, _ work: @escaping () throws -> Any?) {
    // Lets a segment finish when the app is sent to the background.
    var task = UIBackgroundTaskIdentifier.invalid
    let end = {
      if task != .invalid {
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
      }
    }
    task = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
    worker.async {
      let value: Any?
      do {
        value = try work()
      } catch {
        value = FlutterError(code: "video", message: "\(error)", details: nil)
      }
      DispatchQueue.main.async {
        result(value)
        end()
      }
    }
  }

  private func status() -> [String: Any] {
    let device = UIDevice.current
    device.isBatteryMonitoringEnabled = true
    let level = device.batteryLevel
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    return [
      "freeBytes": values?.volumeAvailableCapacityForImportantUsage ?? 0,
      "battery": level < 0 ? 100 : Int((level * 100).rounded()),
      "charging": device.batteryState == .charging || device.batteryState == .full,
      "thermal": ProcessInfo.processInfo.thermalState.rawValue,
    ]
  }
}

/// Turns JPEG pictures into H.264 files and joins them.
enum VideoWriter {
  struct Failure: Error {
    let reason: String
  }

  static func encode(
    frames: [String], output: String, width: Int, height: Int,
    shortSide: Int, fps: Int, bitrate: Int
  ) throws -> (Int, Int) {
    var width = width
    var height = height
    if width == 0 {
      guard let first = frames.lazy.compactMap({ UIImage(contentsOfFile: $0) }).first else {
        throw Failure(reason: "No readable picture.")
      }
      let portrait = first.size.height > first.size.width
      let long = shortSide * 16 / 9
      width = portrait ? shortSide : long
      height = portrait ? long : shortSide
    }
    let url = URL(fileURLWithPath: output)
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: bitrate,
          AVVideoAllowFrameReorderingKey: false,
        ],
      ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
      ])
    writer.add(input)
    guard writer.startWriting() else { throw Failure(reason: "Cannot write.") }
    writer.startSession(atSourceTime: .zero)
    var written = 0
    for path in frames {
      try autoreleasepool {
        guard let image = UIImage(contentsOfFile: path), let pool = adaptor.pixelBufferPool
        else { return }
        while !input.isReadyForMoreMediaData {
          if writer.status != .writing { throw Failure(reason: "Writing stopped.") }
          Thread.sleep(forTimeInterval: 0.01)
        }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { throw Failure(reason: "No buffer.") }
        try draw(image, into: buffer, width: width, height: height)
        let time = CMTime(value: CMTimeValue(written), timescale: CMTimeScale(fps))
        if !adaptor.append(buffer, withPresentationTime: time) {
          throw Failure(reason: "Append failed.")
        }
        written += 1
      }
    }
    if written == 0 { throw Failure(reason: "No readable picture.") }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(written), timescale: CMTimeScale(fps)))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    if writer.status != .completed { throw Failure(reason: "Video not completed.") }
    return (width, height)
  }

  /// Fills the buffer with the picture, cropping what sticks out.
  private static func draw(
    _ image: UIImage, into buffer: CVPixelBuffer, width: Int, height: Int
  ) throws {
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard
      let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
          | CGBitmapInfo.byteOrder32Little.rawValue)
    else { throw Failure(reason: "No context.") }
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    let scale = max(CGFloat(width) / image.size.width, CGFloat(height) / image.size.height)
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    UIGraphicsPushContext(context)
    image.draw(
      in: CGRect(
        x: (CGFloat(width) - size.width) / 2,
        y: (CGFloat(height) - size.height) / 2,
        width: size.width,
        height: size.height))
    UIGraphicsPopContext()
  }

  static func join(inputs: [String], output: String) throws {
    let composition = AVMutableComposition()
    guard
      let track = composition.addMutableTrack(
        withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
    else { throw Failure(reason: "No track.") }
    var at = CMTime.zero
    for path in inputs {
      let asset = AVURLAsset(url: URL(fileURLWithPath: path))
      guard let source = asset.tracks(withMediaType: .video).first else {
        throw Failure(reason: "Unreadable segment.")
      }
      try track.insertTimeRange(source.timeRange, of: source, at: at)
      at = CMTimeAdd(at, source.timeRange.duration)
    }
    let url = URL(fileURLWithPath: output)
    try? FileManager.default.removeItem(at: url)
    guard
      let export = AVAssetExportSession(
        asset: composition, presetName: AVAssetExportPresetPassthrough)
    else { throw Failure(reason: "Cannot join.") }
    export.outputURL = url
    export.outputFileType = .mp4
    let done = DispatchSemaphore(value: 0)
    export.exportAsynchronously { done.signal() }
    done.wait()
    if export.status != .completed { throw Failure(reason: "Join failed.") }
  }
}
