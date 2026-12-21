import CoreText
import Flutter
import UIKit

#if compiler(>=6.2)
/// 平台视图只接收 Flutter 解析好的动作与配色，负责绘制单个按钮；
/// 容器布局、玻璃与通道回调由 GlassButtonGroup 统一维护。
@available(iOS 26.0, *)
struct GlassAction: Equatable {
  let id: String
  let label: String
  let enabled: Bool
  let activation: Int?
  let selected: Bool?
  let codePoint: Int
  let fontFamily: String
  let size: CGFloat
  let color: UInt32
  let menu: GlassMenu?
  let slot: GlassToolbarSlot?

  init?(_ row: [String: Any], toolbar: Bool) {
    guard let id = row["id"] as? String, !id.isEmpty,
          let label = row["label"] as? String,
          let enabled = row["enabled"] as? Bool,
          let codePoint = row["codePoint"] as? Int,
          let family = row["fontFamily"] as? String,
          let size = row["size"] as? Double, size.isFinite, size > 0, size <= 48,
          let color = row["color"] as? NSNumber else { return nil }
    self.id = id
    self.label = label
    self.enabled = enabled
    activation = toolbar ? nil : row["activation"] as? Int
    selected = toolbar ? nil : row["selected"] as? Bool
    self.codePoint = codePoint
    fontFamily = family
    self.size = size
    self.color = color.uint32Value
    // 工具栏的来源菜单与顶栏共用版本化动作；「更多」不带 menu，仍回到内联面板。
    menu = (row["menu"] as? [[String: Any]]).map(GlassMenu.init)
    if toolbar {
      guard let slot = GlassToolbarSlot(row) else { return nil }
      self.slot = slot
    } else {
      slot = nil
    }
  }

  @MainActor func configure(_ button: UIButton, back: Bool) {
    let tint = UIColor(jotsyARGB: color)
    var configuration: UIButton.Configuration = back ? .glass() : .plain()
    configuration.cornerStyle = .capsule
    configuration.contentInsets = .zero
    configuration.baseForegroundColor = tint
    let image = GlassGlyph.image(family: fontFamily, codePoint: codePoint, size: size)
      ?? UIImage(systemName: back ? "chevron.left" : "questionmark",
                 withConfiguration: UIImage.SymbolConfiguration(pointSize: size))
    configuration.image = back ? image?.imageFlippedForRightToLeftLayoutDirection() : image
    // 停用色由 Flutter 主题给出（例如保存成功的主色对勾），不要再灰化一次。
    if !enabled { configuration.imageColorTransformer = .init { _ in tint } }
    if let slot, let tool = button as? GlassToolbarButton {
      tool.apply(slot, to: &configuration)
    }
    button.configuration = configuration
    button.isEnabled = enabled && menu?.isEmpty != true
    button.accessibilityLabel = label
    var traits = button.accessibilityTraits
    traits.insert(.button)
    if !back && (slot?.selected ?? selected) == true {
      traits.insert(.selected)
    } else {
      traits.remove(.selected)
    }
    if button.isEnabled {
      traits.remove(.notEnabled)
    } else {
      traits.insert(.notEnabled)
    }
    button.accessibilityTraits = traits
  }
}

/// centerX 是 Flutter 布局给出的逻辑坐标，不按数量重新等分，确保缩进双键、
/// 居中紧凑排列及「更多」末格在面板伸缩、横竖屏与 RTL 下都对齐。
struct GlassToolbarSlot: Equatable {
  let centerX: CGFloat
  let extent: CGFloat
  let selected: Bool
  let selectedColor: UInt32
  let dotColor: UInt32?
  let value: String?

  init?(_ row: [String: Any]) {
    guard let centerX = row["centerX"] as? Double, centerX.isFinite, centerX >= 0,
          let extent = row["extent"] as? Double, extent.isFinite, extent > 0,
          let selected = row["selected"] as? Bool,
          let selectedColor = row["selectedColor"] as? NSNumber else { return nil }
    self.centerX = centerX
    self.extent = extent
    self.selected = selected
    self.selectedColor = selectedColor.uint32Value
    dotColor = (row["dotColor"] as? NSNumber)?.uint32Value
    value = row["value"] as? String
  }

  func frame(in bounds: CGRect, barHeight: CGFloat, rtl: Bool) -> CGRect {
    guard barHeight >= extent else { return .zero }
    let x = rtl ? bounds.width - centerX : centerX
    return CGRect(x: x - extent / 2, y: bounds.height - (barHeight + extent) / 2,
                  width: extent, height: extent)
  }
}

/// 工具栏只共享父视图的玻璃。选中底色和溢出标记是内容，不再叠加材质。
@available(iOS 26.0, *)
final class GlassToolbarButton: UIButton {
  private var dot: UIView?

  // 不接管正文或颜色输入框的 first responder，保留 UIKit 按压和读屏操作。
  override var canBecomeFirstResponder: Bool { false }

  func apply(_ slot: GlassToolbarSlot, to configuration: inout UIButton.Configuration) {
    isSelected = slot.selected
    accessibilityValue = slot.value
    // 与 Flutter 一致：标准 40pt 命中框，32pt 可见选中区，右上角 6pt 状态点。
    let scale = slot.extent / 40
    if slot.selected {
      configuration.cornerStyle = .fixed
      configuration.background.cornerRadius = 12 * scale
      let inset = 4 * scale
      configuration.background.backgroundInsets = .init(
        top: inset, leading: inset, bottom: inset, trailing: inset
      )
      configuration.background.backgroundColor = UIColor(jotsyARGB: slot.selectedColor)
    }
    if let color = slot.dotColor {
      let marker = dot ?? UIView()
      marker.isUserInteractionEnabled = false
      marker.isAccessibilityElement = false
      marker.backgroundColor = UIColor(jotsyARGB: color)
      marker.frame = CGRect(x: 28 * scale, y: 6 * scale, width: 6 * scale, height: 6 * scale)
      marker.layer.cornerRadius = 3 * scale
      if dot == nil { addSubview(marker) }
      dot = marker
    } else {
      dot?.removeFromSuperview()
      dot = nil
    }
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.contains(point)
  }
}

/// 只从本应用打包的清单取字体。用 CGFont 直接读字形，不全局注册字体，
/// 避免和 Flutter 字体子集或系统中同名的不同版本冲突。
enum GlassGlyph {
  private static let assets: [String: String] = {
    guard let url = assetURL("FontManifest.json"), let data = try? Data(contentsOf: url),
          let manifest = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    else { return [:] }
    var result: [String: String] = [:]
    for entry in manifest {
      guard let family = entry["family"] as? String,
            family.hasPrefix("packages/font_awesome_flutter/"),
            let fonts = entry["fonts"] as? [[String: Any]],
            let asset = fonts.first?["asset"] as? String else { continue }
      result[family] = asset
      result[(family as NSString).lastPathComponent] = asset
    }
    return result
  }()
  @MainActor private static var fonts: [String: CGFont] = [:]
  @MainActor private static let images = NSCache<NSString, UIImage>()

  private static func assetURL(_ asset: String) -> URL? {
    Bundle.main.url(forResource: FlutterDartProject.lookupKey(forAsset: asset), withExtension: nil)
  }

  @MainActor static func image(family: String, codePoint: Int, size: CGFloat) -> UIImage? {
    guard size.isFinite, size > 0, size <= 48, let asset = assets[family],
          let scalar = Unicode.Scalar(codePoint) else { return nil }
    // 菜单版本或选中项改变时复用模板图；明暗与危险色由 UIKit 着色。
    let key = "\(asset):\(codePoint):\(size)" as NSString
    if let image = images.object(forKey: key) { return image }
    if fonts[asset] == nil {
      guard let url = assetURL(asset), let provider = CGDataProvider(url: url as CFURL) else {
        return nil
      }
      fonts[asset] = CGFont(provider)
    }
    guard let font = fonts[asset] else { return nil }
    let ctFont = CTFontCreateWithGraphicsFont(font, size, nil, nil)
    let characters = Array(String(scalar).utf16)
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    guard CTFontGetGlyphsForCharacters(ctFont, characters, &glyphs, characters.count),
          glyphs[0] != 0, let path = CTFontCreatePathForGlyph(ctFont, glyphs[0], nil) else {
      return nil
    }
    let box = path.boundingBoxOfPath
    guard !box.isEmpty else { return nil }
    let canvas = CGSize(width: ceil(box.width), height: ceil(box.height))
    let image = UIGraphicsImageRenderer(size: canvas).image { renderer in
      let context = renderer.cgContext
      context.translateBy(x: canvas.width / 2 - box.midX, y: canvas.height / 2 + box.midY)
      context.scaleBy(x: 1, y: -1)
      context.addPath(path)
      context.fillPath()
    }.withRenderingMode(.alwaysTemplate)
    images.setObject(image, forKey: key)
    return image
  }
}
#endif
