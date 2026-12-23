import AVFoundation
import Foundation

struct VideoTranscodePreset {
  let shortSide: Int
  let videoBitrate: Int
  let audioBitrate: Int
}

/// 为每条源轨成对装配解码和编码端。某条轨不支持就整次失败，不能把有声视频
/// 当作无声视频写回。仅写样本的队列可更新这两个状态。
final class VideoTranscodeTrack {
  let output: AVAssetReaderTrackOutput
  let input: AVAssetWriterInput
  var receivedMedia = false
  var finished = false

  private init(
    track: AVAssetTrack, reader: AVAssetReader, writer: AVAssetWriter,
    settings: [String: Any], transform: CGAffineTransform = .identity
  ) throws {
    guard track.isEnabled, track.isDecodable,
          writer.canApply(outputSettings: settings, forMediaType: track.mediaType)
    else { throw VideoTranscodeError.unsupported }
    output = Self.decodedOutput(track)
    input = AVAssetWriterInput(mediaType: track.mediaType, outputSettings: settings)
    if track.mediaType == .video { input.transform = transform }
    guard reader.canAdd(output), writer.canAdd(input) else { throw VideoTranscodeError.unsupported }
    reader.add(output)
    writer.add(input)
  }

  // 读端和写端都指定 BT.709，避免将 HDR 传递函数原样标到 8 位 H.264 上。
  private static let color: [String: String] = [
    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
  ]

  private static func decodedOutput(_ track: AVAssetTrack) -> AVAssetReaderTrackOutput {
    let settings: [String: Any] = track.mediaType == .video
      ? [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        AVVideoColorPropertiesKey: color,
      ]
      : [AVFormatIDKey: kAudioFormatLinearPCM]
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
    output.alwaysCopiesSampleData = false
    return output
  }

  static func configure(
    source: VideoProbe, preset: VideoTranscodePreset, reader: AVAssetReader, writer: AVAssetWriter
  ) throws -> [VideoTranscodeTrack] {
    let audio = source.asset.tracks(withMediaType: .audio)
    // 暂不合并多机位或多语言轨，否则 Dart 替换原件后无法恢复其它轨。
    guard source.asset.tracks(withMediaType: .video).count == 1, audio.count <= 1
    else { throw VideoTranscodeError.unsupported }
    let video = source.video
    let size = video.naturalSize
    let shortSide = min(source.displaySize.width, source.displaySize.height)
    let scale = min(1, CGFloat(preset.shortSide) / shortSide)
    // H.264 的 4:2:0 要求偶数尺寸。按显示短边算比例，但编码仍用旋转前的像素布局。
    func even(_ side: CGFloat) -> CGFloat {
      min((side / 2).rounded(.down), (side * scale / 2).rounded()) * 2
    }
    let encoded = CGSize(width: even(size.width), height: even(size.height))
    guard (2...8192).contains(encoded.width), (2...8192).contains(encoded.height)
    else { throw VideoTranscodeError.unsupported }
    // 旋转、镜像矩阵保留；旧的平移量基于原始尺寸，缩放后要把新边界移回原点。
    var transform = video.preferredTransform
    transform.tx = 0
    transform.ty = 0
    let bounds = CGRect(origin: .zero, size: encoded).applying(transform)
    transform.tx = -bounds.minX
    transform.ty = -bounds.minY
    let estimated = Int(exactly: video.estimatedDataRate.rounded()) ?? 0
    let sourceRate = estimated > 0 ? estimated : source.bitrate
    let bitrate = sourceRate > 0 ? min(sourceRate, preset.videoBitrate) : preset.videoBitrate
    let picture = try VideoTranscodeTrack(
      track: video, reader: reader, writer: writer,
      settings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(encoded.width), AVVideoHeightKey: Int(encoded.height),
        AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
        AVVideoColorPropertiesKey: color,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate],
      ], transform: transform
    )
    guard let audio = audio.first else { return [picture] }
    guard let formats = audio.formatDescriptions as? [CMAudioFormatDescription],
          let description = formats.first,
          let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
          (1...2).contains(stream.mChannelsPerFrame)
    else { throw VideoTranscodeError.unsupported }
    let sound = try VideoTranscodeTrack(
      track: audio, reader: reader, writer: writer,
      settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVNumberOfChannelsKey: Int(stream.mChannelsPerFrame),
        AVSampleRateKey: stream.mSampleRate == 48000 ? 48000 : 44100,
        AVEncoderBitRateKey: preset.audioBitrate,
        AVEncoderBitRateStrategyKey: AVAudioBitRateStrategy_Constant,
      ]
    )
    return [picture, sound]
  }

  /// writer 完成不等于文件可用。重新打开暂存 MP4，核对每轨时长并实际解码各一份
  /// 样本，避免空音轨、损坏文件或被截断的视频触发 Dart 替换原件。
  static func verify(_ url: URL, source: VideoProbe) -> Bool {
    guard let result = VideoProbe(url), result.asset.isPlayable,
          abs(result.duration - source.duration) < 0.25,
          let reader = try? AVAssetReader(asset: result.asset) else { return false }
    var outputs: [AVAssetReaderTrackOutput] = []
    for type in [AVMediaType.video, .audio] {
      let before = source.asset.tracks(withMediaType: type)
      let after = result.asset.tracks(withMediaType: type)
      guard before.count == after.count else { return false }
      for (original, written) in zip(before, after) {
        let seconds = written.timeRange.duration.seconds
        guard seconds > 0, abs(seconds - original.timeRange.duration.seconds) < 0.25,
              written.isEnabled, written.isDecodable else { return false }
        let output = decodedOutput(written)
        guard reader.canAdd(output) else { return false }
        reader.add(output)
        outputs.append(output)
      }
    }
    guard reader.startReading() else { return false }
    defer { reader.cancelReading() }
    return outputs.allSatisfy { output in
      guard let sample = output.copyNextSampleBuffer() else { return false }
      return CMSampleBufferGetNumSamples(sample) > 0 && CMSampleBufferDataIsReady(sample)
    }
  }
}
