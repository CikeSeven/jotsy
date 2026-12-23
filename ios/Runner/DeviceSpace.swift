import Foundation

/// 在媒体队列读取本应用所在卷，供存储管理页显示。iOS 没有 Android 的应用包
/// 占用统计，不伪造 appBytes / dataBytes，继续采用 Dart 的托管目录扫描结果。
enum DeviceSpace {
  static func read() -> [String: Int64]? {
    let volume = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    // 可选键的查询本身也可能抛错，不能让它连带丢掉基本容量。
    let important = try? volume.resourceValues(forKeys: [
      .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
    ])
    if let available = important?.volumeAvailableCapacityForImportantUsage {
      return capacity(total: important?.volumeTotalCapacity, free: available)
    }
    let basic = try? volume.resourceValues(forKeys: [
      .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
    ])
    return capacity(
      total: basic?.volumeTotalCapacity, free: basic?.volumeAvailableCapacity.map(Int64.init))
  }

  static func capacity(total: Int?, free: Int64?) -> [String: Int64]? {
    guard let total, total > 0, let free, free >= 0, free <= Int64(total) else { return nil }
    return ["total": Int64(total), "free": free]
  }
}
