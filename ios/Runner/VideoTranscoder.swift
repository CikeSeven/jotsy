import AVFoundation
import Foundation

enum VideoTranscodeError: String, Error {
  case unreadable = "Source is missing or unreadable."
  case unsupported = "Cannot transcode all source tracks."
  case encoding = "Could not read or encode media samples."
  case invalidOutput = "The encoded video failed verification."
  case destination = "Cannot create a new output file."
}

/// 单次 MP4 转码。除取消信号外，读写、收尾和临时文件都由同一串行队列持有，
/// 以免 cancelWriting 与 append 并发；进度和唯一一次结果只回主线程。
final class VideoTranscoder {
  typealias Completion = (Result<Bool, VideoTranscodeError>) -> Void

  private let queue = DispatchQueue(
    label: "com.jotsy.diary.video.encode", qos: .userInitiated, autoreleaseFrequency: .workItem
  )
  private let cancelLock = NSLock()
  private var cancelled = false
  private let progress: (Double) -> Void
  private var completion: Completion?
  private var output: VideoOutput?
  private var reader: AVAssetReader?
  private var writer: AVAssetWriter?
  private var tracks: [VideoTranscodeTrack] = []
  private var finalizing = false
  private var lastProgress: Double = -1
  private var lastReport = DispatchTime.now()
  private var watchdog: DispatchSourceTimer?
  private var lastActivity = DispatchTime.now()

  init(progress: @escaping (Double) -> Void, completion: @escaping Completion) {
    self.progress = progress
    self.completion = completion
  }

  private var isCancelled: Bool {
    cancelLock.lock()
    defer { cancelLock.unlock() }
    return cancelled
  }

  func cancel() {
    // 不能只把取消排在队尾：writer 持续就绪时取样循环可能很久才让出队列。
    cancelLock.lock()
    cancelled = true
    cancelLock.unlock()
    queue.async { self.finish(.success(false)) }
  }

  func start(source: URL, target: URL, preset: VideoTranscodePreset) {
    queue.async {
      guard !self.isCancelled, let probe = VideoProbe(source) else {
        self.finish(.failure(.unreadable))
        return
      }
      guard let output = VideoOutput(target: target, extension: "mp4") else {
        self.finish(.failure(.destination))
        return
      }
      self.output = output
      do {
        try self.encode(probe, to: output, preset: preset)
      } catch {
        self.finish(.failure(error as? VideoTranscodeError ?? .encoding))
      }
    }
  }

  private func encode(_ source: VideoProbe, to output: VideoOutput, preset: VideoTranscodePreset) throws {
    let reader = try AVAssetReader(asset: source.asset)
    let writer = try AVAssetWriter(outputURL: output.staging, fileType: .mp4)
    self.reader = reader
    self.writer = writer
    tracks = try VideoTranscodeTrack.configure(
      source: source, preset: preset, reader: reader, writer: writer
    )
    guard !isCancelled, writer.startWriting(), reader.startReading() else {
      throw VideoTranscodeError.encoding
    }
    // 两轨沿用同一时间轴和原始样本时间戳，保留非零起点、音画偏移与变帧率。
    writer.startSession(atSourceTime: .zero)
    watchForStall()
    for track in tracks {
      track.input.requestMediaDataWhenReady(on: queue) { [weak self, weak track] in
        guard let self, let track, !track.finished, let reader = self.reader,
              let writer = self.writer else { return }
        self.pump(track, source: source, reader: reader, writer: writer)
      }
    }
  }

  private func pump(
    _ track: VideoTranscodeTrack, source: VideoProbe, reader: AVAssetReader, writer: AVAssetWriter
  ) {
    while track.input.isReadyForMoreMediaData {
      guard !isCancelled, writer.status == .writing, reader.status != .failed else {
        finish(.failure(.encoding))
        return
      }
      let sample = autoreleasepool { track.output.copyNextSampleBuffer() }
      guard let sample else {
        // 单轨先结束时 reader 可能仍在读取另一轨；最后一轨必须正常读完。
        guard track.receivedMedia, reader.status == .reading || reader.status == .completed else {
          finish(.failure(.encoding))
          return
        }
        track.finished = true
        track.input.markAsFinished()
        if tracks.allSatisfy(\.finished) { finalize(source, reader: reader, writer: writer) }
        return
      }
      guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
      guard track.input.append(sample) else {
        finish(.failure(.encoding))
        return
      }
      track.receivedMedia = true
      lastActivity = .now()
      if track.input.mediaType == .video {
        report(CMSampleBufferGetPresentationTimeStamp(sample).seconds / source.duration)
      }
    }
  }

  private func report(_ fraction: Double) {
    guard fraction.isFinite, lastProgress < 0 || lastActivity >= lastReport + .milliseconds(250) else {
      return
    }
    // 1 只在回读校验且发布成功后发出。
    let value = min(0.99, max(0, fraction))
    guard value > lastProgress else { return }
    lastProgress = value
    lastReport = lastActivity
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.isCancelled else { return }
      self.progress(value)
    }
  }

  private func watchForStall() {
    // 后台切换或编码器失败时 writer 可能不再请求样本，不能让后续视频永远忙碌。
    lastActivity = .now()
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now() + 1, repeating: 1)
    timer.setEventHandler { [weak self] in
      guard let self, self.completion != nil else { return }
      if self.writer?.status == .failed || self.reader?.status == .failed
        || DispatchTime.now() > self.lastActivity + .seconds(60) {
        self.finish(.failure(.encoding))
      }
    }
    watchdog = timer
    timer.resume()
  }

  private func finalize(_ source: VideoProbe, reader: AVAssetReader, writer: AVAssetWriter) {
    guard reader.status == .completed, writer.status == .writing, let output else {
      finish(.failure(.encoding))
      return
    }
    // 样本已送完不代表封装一定有回调，给这一阶段单独的超时窗口。
    finalizing = true
    lastActivity = .now()
    writer.finishWriting { [weak self] in
      guard let self else {
        output.discard()
        return
      }
      self.queue.async {
        // 取消/超时后即使 AVFoundation 迟到写出文件，也只能清掉本次随机暂存，
        // 不再验收、发布或触发第二次结果。闭包不持有 writer，避免等不到回调时互相持有。
        guard self.completion != nil, let writer = self.writer else {
          output.discard()
          return
        }
        self.finalizing = false
        guard !self.isCancelled, writer.status == .completed,
              VideoTranscodeTrack.verify(output.staging, source: source) else {
          self.finish(.failure(.invalidOutput))
          return
        }
        // 原子发布是提交点，取消不能再删除已交给 Dart 的成品。
        guard !self.isCancelled, output.publish() else {
          self.finish(.failure(.destination))
          return
        }
        self.finish(.success(true))
      }
    }
  }

  private func finish(_ result: Result<Bool, VideoTranscodeError>) {
    guard let completion else { return }
    self.completion = nil
    watchdog?.cancel()
    if reader?.status == .reading { reader?.cancelReading() }
    if let writer, writer.status == .writing {
      if finalizing {
        // cancelWriting 会同步等待编码器。若封装本身卡死，不能再让其阻塞通道释放。
        DispatchQueue.global(qos: .utility).async { [output] in
          writer.cancelWriting()
          output?.discard()
        }
      } else {
        writer.cancelWriting()
      }
    }
    tracks.removeAll()
    reader = nil
    writer = nil
    output?.discard()
    let success = (try? result.get()) == true
    let answer = !success && isCancelled ? .success(false) : result
    DispatchQueue.main.async { [progress] in
      if success { progress(1) }
      completion(answer)
    }
  }
}
