import AppKit
import CoreGraphics
import Foundation
import SnorlaxKit
import SwiftUI

private enum VerifyError: Error, CustomStringConvertible {
    case message(String)
    case usage(String)
    case noWindow(String)
    case permissionDenied(String)

    var description: String {
        switch self {
        case .message(let text), .usage(let text), .noWindow(let text), .permissionDenied(let text):
            return text
        }
    }

    var exitCode: Int32 {
        switch self {
        case .message: return 1
        case .usage: return 2
        case .noWindow: return 3
        case .permissionDenied: return 4
        }
    }
}

private struct RGB {
    let r: Int
    let g: Int
    let b: Int

    init(hex: UInt32) {
        self.r = Int((hex >> 16) & 0xFF)
        self.g = Int((hex >> 8) & 0xFF)
        self.b = Int(hex & 0xFF)
    }

    init(r: Int, g: Int, b: Int) {
        self.r = r
        self.g = g
        self.b = b
    }

    func matches(_ other: RGB, tolerance: Int) -> Bool {
        abs(r - other.r) <= tolerance
            && abs(g - other.g) <= tolerance
            && abs(b - other.b) <= tolerance
    }

    var luminance: Double {
        0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
    }
}

private struct ThemePalette {
    let plateBorder: RGB
    let moduleBorder: RGB
    let wellBorder: RGB
    let plateHairline: RGB
    let colorScheme: ColorScheme

    static let light = ThemePalette(
        plateBorder: RGB(hex: 0xD8DEE8),
        moduleBorder: RGB(hex: 0xDCE1EA),
        wellBorder: RGB(hex: 0xD5DBE5),
        plateHairline: RGB(hex: 0xE5E9F1),
        colorScheme: .light
    )

    static let dark = ThemePalette(
        plateBorder: RGB(hex: 0x262B37),
        moduleBorder: RGB(hex: 0x242935),
        wellBorder: RGB(hex: 0x212631),
        plateHairline: RGB(hex: 0x282D3A),
        colorScheme: .dark
    )

    static func forScheme(_ scheme: ColorScheme) -> ThemePalette {
        scheme == .dark ? .dark : .light
    }
}

private struct Bitmap {
    let rep: NSBitmapImageRep
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let samplesPerPixel: Int
    let data: UnsafePointer<UInt8>

    init?(rep: NSBitmapImageRep) {
        let srgb = rep.converting(to: .sRGB, renderingIntent: .default) ?? rep
        guard let ptr = srgb.bitmapData else { return nil }
        self.rep = srgb
        self.width = srgb.pixelsWide
        self.height = srgb.pixelsHigh
        self.bytesPerRow = srgb.bytesPerRow
        self.samplesPerPixel = max(3, srgb.samplesPerPixel)
        self.data = UnsafePointer(ptr)
    }

    func pixel(x: Int, y: Int) -> RGB {
        let offset = y * bytesPerRow + x * samplesPerPixel
        return RGB(
            r: Int(data[offset]),
            g: Int(data[offset + 1]),
            b: Int(data[offset + 2])
        )
    }

    func cardBorderDistance(x: Int, y: Int, palette: ThemePalette, includeWell: Bool = false) -> Int {
        let c = pixel(x: x, y: y)
        let dPlate = abs(c.r - palette.plateBorder.r) + abs(c.g - palette.plateBorder.g) + abs(c.b - palette.plateBorder.b)
        let dMod = abs(c.r - palette.moduleBorder.r) + abs(c.g - palette.moduleBorder.g) + abs(c.b - palette.moduleBorder.b)
        var best = min(dPlate, dMod)
        if includeWell {
            let dWell = abs(c.r - palette.wellBorder.r) + abs(c.g - palette.wellBorder.g) + abs(c.b - palette.wellBorder.b)
            best = min(best, dWell)
        }
        return best
    }

    func isCardBorder(x: Int, y: Int, palette: ThemePalette, includeWell: Bool = false) -> Bool {
        let c = pixel(x: x, y: y)
        let tolerance = palette.colorScheme == .dark ? 4 : 8
        if c.matches(palette.plateBorder, tolerance: tolerance) || c.matches(palette.moduleBorder, tolerance: tolerance) {
            return true
        }
        return includeWell && c.matches(palette.wellBorder, tolerance: tolerance)
    }

    func isHairline(x: Int, y: Int, palette: ThemePalette) -> Bool {
        pixel(x: x, y: y).matches(palette.plateHairline, tolerance: 10)
    }
}

private func groupContiguous(_ indices: [Int], maxGap: Int = 1) -> [(start: Int, end: Int)] {
    guard let first = indices.first else { return [] }
    var groups: [(start: Int, end: Int)] = []
    var start = first
    var prev = first
    for idx in indices.dropFirst() {
        if idx - prev <= maxGap {
            prev = idx
        } else {
            groups.append((start, prev))
            start = idx
            prev = idx
        }
    }
    groups.append((start, prev))
    return groups
}

private func verticalBorderColumn(
    in bmp: Bitmap,
    xRange: ClosedRange<Int>,
    yRange: ClosedRange<Int>,
    palette: ThemePalette,
    includeWell: Bool = false,
    minFraction: Double = 0.70
) -> Int? {
    let totalRows = yRange.upperBound - yRange.lowerBound + 1
    guard totalRows > 0 else { return nil }
    var bestX: Int?
    var bestCount = 0
    var bestError = Int.max
    for x in xRange {
        var count = 0
        var totalError = 0
        for y in yRange where bmp.isCardBorder(x: x, y: y, palette: palette, includeWell: includeWell) {
            count += 1
            totalError += bmp.cardBorderDistance(x: x, y: y, palette: palette, includeWell: includeWell)
        }
        if count > bestCount || (count == bestCount && count > 0 && totalError < bestError) {
            bestCount = count
            bestError = totalError
            bestX = x
        }
    }
    guard Double(bestCount) >= Double(totalRows) * minFraction else { return nil }
    return bestX
}

private func findHairlineColumns(
    in bmp: Bitmap,
    xRange: ClosedRange<Int>,
    yRange: ClosedRange<Int>,
    palette: ThemePalette,
    minFraction: Double = 0.75
) -> [(start: Int, end: Int, center: Double)] {
    let totalRows = yRange.upperBound - yRange.lowerBound + 1
    guard totalRows > 0 else { return [] }
    var matched: [Int] = []
    for x in xRange {
        var count = 0
        for y in yRange where bmp.isHairline(x: x, y: y, palette: palette) {
            count += 1
        }
        if Double(count) >= Double(totalRows) * minFraction {
            matched.append(x)
        }
    }
    return groupContiguous(matched).map { ($0.start, $0.end, Double($0.start + $0.end) / 2.0) }
}

private func makeSnapshot(base: Data, quotas: [[String: Any]]) throws -> Data {
    guard var obj = try JSONSerialization.jsonObject(with: base) as? [String: Any] else {
        throw VerifyError.message("fixture snapshot is not a JSON object")
    }
    obj["quotas"] = quotas

    if var breakdown = obj["breakdown"] as? [[String: Any]], !breakdown.isEmpty {
        var b0 = breakdown[0]
        if var t = b0["today"] as? [String: Any] {
            t["tokens"] = 1_070_000_000
            t["inputTokens"] = 1_060_000_000
            t["cacheReadTokens"] = 1_010_000_000
            t["cacheWriteTokens"] = 4_580_000
            t["outputTokens"] = 5_030_000
            t["costUsd"] = 412.0
            t["requests"] = 5_669
            t["unpricedRequests"] = 332
            t["timedRequests"] = 0
            t["durationMs"] = 0
            t["timedOutputTokens"] = 0
            b0["today"] = t
            breakdown[0] = b0
            obj["breakdown"] = breakdown
        }
    }

    if var agents = obj["byAgent"] as? [[String: Any]], let template = agents.first {
        let extraIds = ["claude-code", "codex", "opencode", "gemini"]
        var existingIds = Set(agents.compactMap { $0["agent"] as? String })
        for id in extraIds where agents.count < 4 && !existingIds.contains(id) {
            var copy = template
            copy["agent"] = id
            agents.append(copy)
            existingIds.insert(id)
        }
        obj["byAgent"] = agents
    }
    if var devices = obj["byDevice"] as? [[String: Any]], let template = devices.first {
        let names = ["macbook-pro", "mac-mini", "studio-node"]
        while devices.count < 3 {
            var copy = template
            let idx = devices.count
            copy["deviceId"] = "00000000-0000-4000-8000-00000000000\(idx + 1)"
            copy["name"] = names[idx]
            copy["isThisDevice"] = false
            devices.append(copy)
        }
        obj["byDevice"] = devices
    }
    if var breakdown = obj["breakdown"] as? [[String: Any]], let template = breakdown.first {
        var existingAgents = Set(breakdown.compactMap { $0["agent"] as? String })
        let extraAgents = ["claude-code", "codex", "opencode", "gemini"]
        for id in extraAgents where existingAgents.count < 4 && !existingAgents.contains(id) {
            var copy = template
            copy["agent"] = id
            breakdown.append(copy)
            existingAgents.insert(id)
        }
        obj["breakdown"] = breakdown
    }

    return try JSONSerialization.data(withJSONObject: obj)
}

@MainActor
private func captureBitmap<V: View>(
    view: V,
    width: CGFloat,
    height: CGFloat?,
    colorScheme: ColorScheme,
    outputURL: URL,
    settleSeconds: TimeInterval = 0.35,
    waitUntil: (() -> Bool)? = nil,
    waitTimeoutSeconds: TimeInterval = 5.0
) throws -> Bitmap {
    let initialHeight = height ?? 900
    let appearanceName: NSAppearance.Name = colorScheme == .dark ? .darkAqua : .aqua
    let window = NSWindow(
        contentRect: NSRect(x: -4000, y: -4000, width: width, height: initialHeight),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.appearance = NSAppearance(named: appearanceName)
    window.backgroundColor = .clear
    window.isOpaque = false
    window.hasShadow = false

    let root = view
        .environment(\.colorScheme, colorScheme)
        .frame(width: width, height: height, alignment: .topLeading)
    let hosting = NSHostingView(rootView: root)
    hosting.appearance = NSAppearance(named: appearanceName)
    hosting.frame = NSRect(x: 0, y: 0, width: width, height: initialHeight)
    window.contentView = hosting

    if let waitUntil {
        let deadline = Date(timeIntervalSinceNow: waitTimeoutSeconds)
        while !waitUntil() {
            if Date() >= deadline {
                throw VerifyError.message("\(outputURL.lastPathComponent): timed out after \(waitTimeoutSeconds)s waiting for async view state")
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: min(settleSeconds, 0.1)))
    } else {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: settleSeconds))
    }
    hosting.layoutSubtreeIfNeeded()

    let finalHeight: CGFloat
    if let height {
        finalHeight = height
    } else {
        let fitted = hosting.fittingSize.height
        finalHeight = max(200, ceil(fitted))
        window.setContentSize(NSSize(width: width, height: finalHeight))
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: finalHeight)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        hosting.layoutSubtreeIfNeeded()
    }

    let bounds = hosting.bounds
    let scale = 2
    let pixelW = Int(bounds.width) * scale
    let pixelH = Int(bounds.height) * scale
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelW,
        pixelsHigh: pixelH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw VerifyError.message("failed to allocate bitmap for \(outputURL.lastPathComponent)")
    }
    rep.size = bounds.size
    hosting.cacheDisplay(in: bounds, to: rep)

    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw VerifyError.message("failed to encode png for \(outputURL.lastPathComponent)")
    }
    try png.write(to: outputURL)
    print("rendered \(outputURL.lastPathComponent) (\(Int(bounds.width))x\(Int(bounds.height))pt @\(scale)x)")

    guard let bitmap = Bitmap(rep: rep) else {
        throw VerifyError.message("failed to read bitmap buffer for \(outputURL.lastPathComponent)")
    }
    return bitmap
}

private func assertPopoverGeometry(_ bmp: Bitmap, name: String, colorScheme: ColorScheme) throws {
    let palette = ThemePalette.forScheme(colorScheme)
    guard bmp.height <= 1520 else {
        throw VerifyError.message("\(name): height \(bmp.height)px exceeds 1520px (760pt) single-screen budget")
    }

    // 1. Card vertical border rails (x = 22 +- 1, x = 873 +- 1 at 448pt @2x)
    var borderRows: [Int] = []
    let searchLeft = 6...60
    let searchRight = (bmp.width - 61)...(bmp.width - 7)
    for y in 60..<(bmp.height - 90) {
        let hasLeft = searchLeft.contains { bmp.isCardBorder(x: $0, y: y, palette: palette) }
        let hasRight = searchRight.contains { bmp.isCardBorder(x: $0, y: y, palette: palette) }
        if hasLeft && hasRight {
            borderRows.append(y)
        }
    }
    let cardBands = groupContiguous(borderRows, maxGap: 2).filter { $0.end - $0.start + 1 >= 60 }
    guard cardBands.count >= 3 else {
        throw VerifyError.message("\(name): expected >= 3 popover card bands, found \(cardBands.count)")
    }

    for (idx, band) in cardBands.enumerated() {
        guard band.start + 28 <= band.end - 28 else {
            throw VerifyError.message("\(name): card band \(idx) too short for interior border scan (y=\(band.start)...\(band.end))")
        }
        let interior = (band.start + 28)...(band.end - 28)
        guard let leftX = verticalBorderColumn(in: bmp, xRange: searchLeft, yRange: interior, palette: palette),
              let rightX = verticalBorderColumn(in: bmp, xRange: searchRight, yRange: interior, palette: palette) else {
            throw VerifyError.message("\(name): could not locate card borders in band \(idx) (y=\(band.start)...\(band.end))")
        }
        guard abs(leftX - 22) <= 1, abs(rightX - 873) <= 1 else {
            throw VerifyError.message(
                "\(name): card band \(idx) borders misaligned (left=\(leftX) expected 22±1, right=\(rightX) expected 873±1)"
            )
        }
    }
    print("ok [\(name)] card rails: \(cardBands.count) bands aligned at x=22/873 (±1px)")

    // 2. Micro-grid row band inside card 0 (3 internal vertical hairlines near 234, 446, 659)
    let readoutBand = cardBands[0]
    guard readoutBand.start + 80 <= readoutBand.end - 4 else {
        throw VerifyError.message("\(name): readout band too short (y=\(readoutBand.start)...\(readoutBand.end)); unexpected top notice plate?")
    }
    let microCandidateRows = ((readoutBand.start + 80)...(readoutBand.end - 4)).filter { y in
        bmp.isHairline(x: 446, y: y, palette: palette) || bmp.isHairline(x: 447, y: y, palette: palette)
    }
    guard let microBand = groupContiguous(microCandidateRows, maxGap: 2)
        .filter({ $0.end - $0.start + 1 >= 60 })
        .max(by: { ($0.end - $0.start) < ($1.end - $1.start) }) else {
        throw VerifyError.message("\(name): could not locate 4-cell micro-grid band inside readout plate")
    }
    let microInteriorY = (microBand.start + 6)...(microBand.end - 6)
    let microDividers = findHairlineColumns(in: bmp, xRange: 40...(bmp.width - 41), yRange: microInteriorY, palette: palette)
    guard microDividers.count == 3 else {
        throw VerifyError.message(
            "\(name): expected 3 micro-grid vertical dividers, found \(microDividers.count) at \(microDividers.map(\.center))"
        )
    }
    let microCenter = microDividers[1].center

    // 3. Quota center vertical divider inside card 1 (2-column dial row)
    let quotaBand = cardBands[1]
    guard quotaBand.start + 6 <= quotaBand.end - 6 else {
        throw VerifyError.message("\(name): quota band too short (y=\(quotaBand.start)...\(quotaBand.end))")
    }
    let quotaRows = ((quotaBand.start + 6)...(quotaBand.end - 6)).filter { y in
        bmp.isHairline(x: 446, y: y, palette: palette) || bmp.isHairline(x: 447, y: y, palette: palette)
    }
    guard let quotaRowBand = groupContiguous(quotaRows, maxGap: 2)
        .filter({ $0.end - $0.start + 1 >= 60 })
        .first else {
        throw VerifyError.message("\(name): could not locate 2-column quota center divider band")
    }
    let quotaDividers = findHairlineColumns(
        in: bmp,
        xRange: 420...475,
        yRange: (quotaRowBand.start + 6)...(quotaRowBand.end - 6),
        palette: palette
    )
    guard let quotaCenter = quotaDividers.first?.center else {
        throw VerifyError.message("\(name): could not measure quota center divider column")
    }
    guard abs(microCenter - quotaCenter) <= 1.0 else {
        throw VerifyError.message(
            "\(name): center divider drift (micro-grid=\(microCenter), quota=\(quotaCenter))"
        )
    }
    print("ok [\(name)] center divider plumb-line: micro=\(microCenter) quota=\(quotaCenter)")

    // 4. Micro-grid value height uniformity and right-edge clearance
    let cellBounds: [(start: Int, end: Int)] = [
        (23, microDividers[0].start),
        (microDividers[0].end + 1, microDividers[1].start),
        (microDividers[1].end + 1, microDividers[2].start),
        (microDividers[2].end + 1, 872),
    ]
    for (idx, cell) in cellBounds.enumerated() where cell.start + 4 > cell.end - 4 {
        throw VerifyError.message("\(name): micro-grid cell \(idx) too narrow (\(cell.start)...\(cell.end))")
    }
    let isGlyphPixel: (RGB) -> Bool = colorScheme == .dark
        ? { $0.luminance > 85 }
        : { $0.luminance < 210 }
    let inkRows = (microInteriorY.lowerBound...microInteriorY.upperBound).filter { y in
        cellBounds.contains { cell in
            ((cell.start + 4)...(cell.end - 4)).contains { x in
                isGlyphPixel(bmp.pixel(x: x, y: y))
            }
        }
    }
    let textBands = groupContiguous(inkRows, maxGap: 2).filter { $0.end - $0.start + 1 >= 6 }
    guard textBands.count == 3 else {
        throw VerifyError.message("\(name): expected 3 text lines (label/value/sub) in micro-grid, found \(textBands.count)")
    }
    let valueBand = textBands[1]
    var heights: [Int] = []
    var bottoms: [Int] = []
    var clearances: [Int] = []
    for (idx, cell) in cellBounds.enumerated() {
        var minY = Int.max
        var maxY = Int.min
        var maxX = Int.min
        for y in valueBand.start...valueBand.end {
            for x in (cell.start + 4)...(cell.end - 4) where isGlyphPixel(bmp.pixel(x: x, y: y)) {
                minY = min(minY, y)
                maxY = max(maxY, y)
                maxX = max(maxX, x)
            }
        }
        guard minY <= maxY else {
            throw VerifyError.message("\(name): micro-grid cell \(idx) value line is empty")
        }
        heights.append(maxY - minY + 1)
        bottoms.append(maxY)
        clearances.append(cell.end - maxX)
    }
    guard let minH = heights.min(), let maxH = heights.max(), maxH - minH <= 7 else {
        throw VerifyError.message("\(name): micro-grid value heights uneven across cells: \(heights)px (expected spread <= 7px)")
    }
    guard let minBottom = bottoms.min(), let maxBottom = bottoms.max(), maxBottom - minBottom <= 5 else {
        throw VerifyError.message("\(name): micro-grid value baselines drifted across cells: \(bottoms)px (expected spread <= 5px)")
    }
    guard let minClear = clearances.min(), minClear >= 10 else {
        throw VerifyError.message("\(name): micro-grid value too close to right divider: \(clearances)px (expected >= 10px)")
    }
    print("ok [\(name)] micro-grid values: heights=\(heights)px baselines=\(bottoms)px clearances=\(clearances)px")
}

private func assertConsoleOuterRails(_ bmp: Bitmap, name: String, colorScheme: ColorScheme) throws {
    let palette = ThemePalette.forScheme(colorScheme)
    let expectedLeft = 20
    let expectedRight = bmp.width - 21
    var borderRows: [Int] = []
    let searchLeft = 6...60
    let searchRight = (bmp.width - 61)...(bmp.width - 7)
    for y in 96..<(bmp.height - 8) {
        let hasLeft = searchLeft.contains { bmp.isCardBorder(x: $0, y: y, palette: palette, includeWell: true) }
        let hasRight = searchRight.contains { bmp.isCardBorder(x: $0, y: y, palette: palette, includeWell: true) }
        if hasLeft && hasRight {
            borderRows.append(y)
        }
    }
    let rowBands = groupContiguous(borderRows, maxGap: 2).filter { $0.end - $0.start + 1 >= 60 }
    guard rowBands.count >= 3 else {
        throw VerifyError.message("\(name): expected >= 3 console row bands, found \(rowBands.count)")
    }
    for (idx, band) in rowBands.enumerated() {
        guard band.start + 28 <= band.end - 28 else {
            throw VerifyError.message("\(name): row band \(idx) too short for interior border scan (y=\(band.start)...\(band.end))")
        }
        let interior = (band.start + 28)...(band.end - 28)
        guard let leftX = verticalBorderColumn(in: bmp, xRange: searchLeft, yRange: interior, palette: palette, includeWell: true),
              let rightX = verticalBorderColumn(in: bmp, xRange: searchRight, yRange: interior, palette: palette, includeWell: true) else {
            throw VerifyError.message("\(name): could not locate outer borders in row band \(idx) (y=\(band.start)...\(band.end))")
        }
        guard abs(leftX - expectedLeft) <= 1, abs(rightX - expectedRight) <= 1 else {
            throw VerifyError.message(
                "\(name): row band \(idx) outer rails misaligned (left=\(leftX) expected \(expectedLeft)±1, right=\(rightX) expected \(expectedRight)±1)"
            )
        }
    }
    print("ok [\(name)] console outer rails: \(rowBands.count) row bands aligned at x=\(expectedLeft)/\(expectedRight) (±1px)")
}

private func horizontalBorderRow(
    in bmp: Bitmap,
    xRange: ClosedRange<Int>,
    yRange: ClosedRange<Int>,
    palette: ThemePalette,
    tolerance: Int? = nil,
    minFraction: Double = 0.75
) -> Int? {
    let totalCols = xRange.upperBound - xRange.lowerBound + 1
    guard totalCols > 0 else { return nil }
    let resolvedTolerance = tolerance ?? (palette.colorScheme == .dark ? 4 : 10)
    let minMatches = Double(totalCols) * minFraction
    var bestY: Int?
    var bestAvgError = Double.infinity
    var bestCount = 0
    for y in yRange {
        var count = 0
        var totalError = 0
        for x in xRange {
            let c = bmp.pixel(x: x, y: y)
            if c.matches(palette.plateBorder, tolerance: resolvedTolerance) {
                count += 1
                totalError += abs(c.r - palette.plateBorder.r)
                    + abs(c.g - palette.plateBorder.g)
                    + abs(c.b - palette.plateBorder.b)
            }
        }
        guard Double(count) >= minMatches else { continue }
        let avgError = Double(totalError) / Double(count)
        if avgError < bestAvgError || (avgError == bestAvgError && count > bestCount) {
            bestAvgError = avgError
            bestCount = count
            bestY = y
        }
    }
    return bestY
}

private func assertSettingsGeometry(
    _ bmp: Bitmap,
    name: String,
    colorScheme: ColorScheme,
    expectedCardCount: Int,
    allowsVerticalOverflow: Bool = false,
    expectsFlushTopCard: Bool = false,
    expectsFirstSidebarRowFlush: Bool = false
) throws {
    guard bmp.width == 1440, bmp.height == 1080 else {
        throw VerifyError.message("\(name): expected 1440x1080px (720x540pt @2x), got \(bmp.width)x\(bmp.height)px")
    }

    let palette = ThemePalette.forScheme(colorScheme)

    // 1. Full-height floating Liquid Glass sidebar enclosing .unified traffic lights:
    // left/right borders at x = 20±2 (10pt) and x = 411±2 (206pt), top border at y = 20±2 (10pt).
    let sidebarY = 60...1020
    guard let sideLeftX = verticalBorderColumn(in: bmp, xRange: 10...30, yRange: sidebarY, palette: palette, minFraction: 0.70),
          let sideRightX = verticalBorderColumn(in: bmp, xRange: 400...422, yRange: sidebarY, palette: palette, minFraction: 0.70) else {
        throw VerifyError.message("\(name): could not locate floating sidebar borders near x=20/411")
    }
    guard abs(sideLeftX - 20) <= 2, abs(sideRightX - 411) <= 2 else {
        throw VerifyError.message("\(name): floating sidebar borders misaligned (left=\(sideLeftX) expected 20±2, right=\(sideRightX) expected 411±2)")
    }
    guard let sidebarTopY = horizontalBorderRow(in: bmp, xRange: 100...300, yRange: 12...32, palette: palette) else {
        throw VerifyError.message("\(name): could not locate floating sidebar top border in y=12...32")
    }
    guard abs(sidebarTopY - 20) <= 2 else {
        throw VerifyError.message("\(name): floating sidebar top border misaligned (sidebarTopY=\(sidebarTopY) expected 20±2)")
    }

    // 2. Inset-grouped fieldMeterPlate() cards inside detail pane aligned at left x ≈ 440 and consistent right rail.
    // Scan wide ranges so an inward-displaced card is caught rather than silently omitted from `cardBands`.
    let expectedLeft = 440
    let legacyScrollerPx = Int((NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) * 2).rounded())
    let usesLegacyGutter = allowsVerticalOverflow && NSScroller.preferredScrollerStyle == .legacy
    let expectedRight = usesLegacyGutter ? (bmp.width - 29 - legacyScrollerPx) : (bmp.width - 29)
    let wideLeft = 416...700
    let wideRight = 701...(bmp.width - 8)
    var borderRows: [Int] = []
    for y in 88..<(bmp.height - 16) {
        let hasLeft = wideLeft.contains { bmp.isCardBorder(x: $0, y: y, palette: palette) }
        let hasRight = wideRight.contains { bmp.isCardBorder(x: $0, y: y, palette: palette) }
        if hasLeft && hasRight {
            borderRows.append(y)
        }
    }
    let cardBands = groupContiguous(borderRows, maxGap: 2).filter { $0.end - $0.start + 1 >= 44 }
    guard cardBands.count == expectedCardCount else {
        throw VerifyError.message("\(name): expected \(expectedCardCount) grouped card band(s) in detail pane, found \(cardBands.count)")
    }
    var referenceRight: Int?
    for (idx, band) in cardBands.enumerated() {
        let cornerInset = min(26, max(16, (band.end - band.start) / 2 - 6))
        let interior = (band.start + cornerInset)...(band.end - cornerInset)
        guard interior.lowerBound <= interior.upperBound else { continue }
        guard let lx = verticalBorderColumn(in: bmp, xRange: wideLeft, yRange: interior, palette: palette, minFraction: 0.70),
              let rx = verticalBorderColumn(in: bmp, xRange: wideRight, yRange: interior, palette: palette, minFraction: 0.70) else {
            throw VerifyError.message("\(name): could not locate grouped card borders in band \(idx) (y=\(band.start)...\(band.end))")
        }
        guard abs(lx - expectedLeft) <= 2, abs(rx - expectedRight) <= 2 else {
            throw VerifyError.message(
                "\(name): grouped card band \(idx) misaligned (left=\(lx) expected \(expectedLeft)±2, right=\(rx) expected \(expectedRight)±2)"
            )
        }
        if let ref = referenceRight {
            guard abs(rx - ref) <= 2 else {
                throw VerifyError.message("\(name): grouped card band \(idx) right rail \(rx) drifted from band 0 right rail \(ref) (±2px)")
            }
        } else {
            referenceRight = rx
        }
    }

    // 3. First detail card top aligns on the y=48pt (96px) horizon with the first sidebar row.
    var topSummary = " sidebarTopY=\(sidebarTopY)"
    var measuredFirstCardTopY: Int?
    if expectsFlushTopCard {
        guard let firstCardTopY = horizontalBorderRow(in: bmp, xRange: 500...900, yRange: 84...108, palette: palette) else {
            throw VerifyError.message("\(name): could not locate first detail card top border in y=84...108")
        }
        guard abs(firstCardTopY - 96) <= 2 else {
            throw VerifyError.message(
                "\(name): first detail card top misaligned (firstCardTopY=\(firstCardTopY) expected 96±2)"
            )
        }
        measuredFirstCardTopY = firstCardTopY
        topSummary += " firstCardTopY=\(firstCardTopY)"
    }
    if expectsFirstSidebarRowFlush, let firstCardTopY = measuredFirstCardTopY {
        let rowRange = 80...340
        let avgLum: (Int) -> Double = { y in
            var sum = 0.0
            for x in rowRange {
                sum += bmp.pixel(x: x, y: y).luminance
            }
            return sum / Double(rowRange.count)
        }
        var bestY: Int?
        var bestJump = 0.0
        for y in 82...110 {
            let jump = avgLum(y) - avgLum(y - 1)
            if jump > bestJump {
                bestJump = jump
                bestY = y
            }
        }
        guard let firstSidebarRowTopY = bestY, bestJump >= 8.0 else {
            throw VerifyError.message(
                "\(name): could not locate first sidebar row top rim in y=82...110 (max jump=\(String(format: "%.1f", bestJump)))"
            )
        }
        guard abs(firstSidebarRowTopY - firstCardTopY) <= 3 else {
            throw VerifyError.message(
                "\(name): first sidebar row top misaligned with first detail card (firstSidebarRowTopY=\(firstSidebarRowTopY), firstCardTopY=\(firstCardTopY), expected diff <= 3px)"
            )
        }
        topSummary += " firstSidebarRowTopY=\(firstSidebarRowTopY)"
    }

    // 4. Header title & inline status rail and vertical centerline (midY=26pt=52px) alignment.
    let bg = bmp.pixel(x: 700, y: 12)
    var headerLeftX: Int?
    var headerRightX: Int?
    var headerMinY: Int?
    var headerMaxY: Int?
    for y in 24...78 {
        for x in 420...(bmp.width - 10) {
            let c = bmp.pixel(x: x, y: y)
            let dist = abs(c.r - bg.r) + abs(c.g - bg.g) + abs(c.b - bg.b)
            if dist > 45 {
                headerLeftX = headerLeftX.map { min($0, x) } ?? x
                headerRightX = headerRightX.map { max($0, x) } ?? x
                headerMinY = headerMinY.map { min($0, y) } ?? y
                headerMaxY = headerMaxY.map { max($0, y) } ?? y
            }
        }
    }
    guard let hLeft = headerLeftX, let hRight = headerRightX, let hMinY = headerMinY, let hMaxY = headerMaxY else {
        throw VerifyError.message("\(name): could not locate header text/status ink in y=24...78")
    }
    let resolvedRight = referenceRight ?? expectedRight
    let headerMidY = Double(hMinY + hMaxY) / 2.0
    guard abs(hLeft - expectedLeft) <= 4 else {
        throw VerifyError.message("\(name): header left rail misaligned (headerLeftX=\(hLeft) expected \(expectedLeft)±4)")
    }
    guard abs(hRight - resolvedRight) <= 6 else {
        throw VerifyError.message("\(name): header right rail misaligned (headerRightX=\(hRight) expected \(resolvedRight)±6)")
    }
    guard abs(headerMidY - 52.0) <= 5.0 else {
        throw VerifyError.message("\(name): header vertical center misaligned (headerMidY=\(headerMidY) expected 52.0±5.0)")
    }

    print("ok [\(name)] settings geometry: sidebar x=\(sideLeftX)/\(sideRightX),\(topSummary), \(cardBands.count) card band(s) aligned at x=\(expectedLeft)/\(resolvedRight) (±2px), headerX=\(hLeft)/\(hRight) headerMidY=\(headerMidY)")
}

private struct FixtureCollectorRunner: ProcessRunning {
    let fixturesDirectory: URL

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: Duration) async throws -> ProcessOutput {
        let filename: String? = {
            guard let command = arguments.first else { return nil }
            switch command {
            case "quota": return "quota-result.json"
            case "status": return "status.json"
            case "doctor": return "doctor.json"
            default: return nil
            }
        }()
        guard let filename else {
            return ProcessOutput(status: 1, stdout: Data(), stderr: Data("unsupported fixture command".utf8))
        }
        let data = try Data(contentsOf: fixturesDirectory.appendingPathComponent(filename))
        return ProcessOutput(status: 0, stdout: data, stderr: Data())
    }
}

private func iso(_ date: Date) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: date)
}

private func runLiveCapture(outDir: URL) throws {
    guard CGPreflightScreenCaptureAccess() else {
        throw VerifyError.permissionDenied(
            "verify-ui --live: Screen Recording permission is required to capture running Snorlax windows."
        )
    }
    guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
        throw VerifyError.message("CGWindowListCopyWindowInfo returned nil")
    }
    var targets: [(wid: Int, width: Int, height: Int)] = []
    for entry in list {
        guard (entry[kCGWindowOwnerName as String] as? String) == "Snorlax",
              let wid = entry[kCGWindowNumber as String] as? Int,
              let bounds = entry[kCGWindowBounds as String] as? [String: Any],
              let w = bounds["Width"] as? Double,
              let h = bounds["Height"] as? Double,
              w >= 400, h >= 100 else {
            continue
        }
        let name = (entry[kCGWindowName as String] as? String) ?? ""
        let layer = (entry[kCGWindowLayer as String] as? Int) ?? 0
        let isOnscreen = (entry[kCGWindowIsOnscreen as String] as? Bool) ?? false
        // Why: skip SwiftUI's offscreen untitled layer-0 helper window while keeping titled windows and layer-101 popover.
        guard isOnscreen || !name.isEmpty || layer != 0 else {
            continue
        }
        targets.append((wid, Int(w.rounded()), Int(h.rounded())))
    }
    guard !targets.isEmpty else {
        throw VerifyError.noWindow(
            "verify-ui --live: no initialized Snorlax content window found; open the menu bar popover or Console window once after launch."
        )
    }
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    for target in targets {
        let output = outDir.appendingPathComponent("live-window-\(target.wid)-\(target.width)x\(target.height).png")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = ["-l", String(target.wid), "-x", "-o", output.path]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw VerifyError.message("screencapture exited \(proc.terminationStatus) for window \(target.wid)")
        }
        print("captured \(output.path)")
    }
    print("note: delete \(outDir.path) after inspection; live captures contain local usage data.")
}

@main
struct VerifyUI {
    @MainActor
    static func main() {
        do {
            try run(args: CommandLine.arguments)
        } catch let error as VerifyError {
            fputs("\(error)\n", stderr)
            exit(error.exitCode)
        } catch {
            fputs("verify-ui: \(error)\n", stderr)
            exit(1)
        }
    }

    @MainActor
    private static func run(args: [String]) throws {
        if args.count == 3 && args[1] == "--live" {
            try runLiveCapture(outDir: URL(fileURLWithPath: args[2]))
            return
        }
        guard args.count == 3 else {
            throw VerifyError.usage(
                "usage: verify-ui <fixture-snapshot.json> <output-dir>\n       verify-ui --live <output-dir>"
            )
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let fixtureURL = URL(fileURLWithPath: args[1])
        let outDir = URL(fileURLWithPath: args[2])
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let dataDir = DataDirectory.resolve()
        let snapshotURL = SnapshotFile.url(in: dataDir)
        let baseData = try Data(contentsOf: fixtureURL)
        guard let baseObj = try JSONSerialization.jsonObject(with: baseData) as? [String: Any] else {
            throw VerifyError.message("fixture snapshot is not a JSON object")
        }
        let now = (baseObj["generatedAt"] as? String).flatMap { UsageFormat.instant($0) } ?? Date()
        let devA = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f"

        let zhipu: [String: Any] = [
            "deviceId": devA,
            "provider": "zhipu",
            "accountKey": "slot:default",
            "label": NSNull(),
            "plan": "max",
            "status": "ok",
            "errorCode": NSNull(),
            "observedAt": iso(now.addingTimeInterval(-60)),
            "windows": [
                [
                    "id": "5h",
                    "label": "5h",
                    "windowSeconds": 18000,
                    "remainingPercent": 99,
                    "usedPercent": 1,
                    "resetsAt": iso(now.addingTimeInterval(4 * 3600 + 20 * 60)),
                ],
                [
                    "id": "7d",
                    "label": "7d",
                    "windowSeconds": 604800,
                    "remainingPercent": 99,
                    "usedPercent": 1,
                    "resetsAt": iso(now.addingTimeInterval(5 * 86400 + 4 * 3600)),
                ],
                [
                    "id": "mcp-1mo",
                    "group": "MCP",
                    "label": "MCP 1mo",
                    "windowSeconds": 2592000,
                    "remainingPercent": 99,
                    "remaining": 3950,
                    "limit": 4000,
                    "resetsAt": iso(now.addingTimeInterval(18 * 86400)),
                ],
            ],
            "balances": [],
        ]
        let codexHealthy: [String: Any] = [
            "deviceId": devA,
            "provider": "codex",
            "accountKey": "acct:0123456789abcdef",
            "label": NSNull(),
            "plan": "prolite",
            "status": "ok",
            "errorCode": NSNull(),
            "observedAt": iso(now.addingTimeInterval(-120)),
            "windows": [
                [
                    "id": "7d",
                    "label": "7d",
                    "windowSeconds": 604800,
                    "remainingPercent": 97,
                    "usedPercent": 3,
                    "resetsAt": iso(now.addingTimeInterval(6 * 86400 + 19 * 3600)),
                ],
            ],
            "balances": [],
        ]
        let codexWarning: [String: Any] = [
            "deviceId": devA,
            "provider": "codex",
            "accountKey": "acct:0123456789abcdef",
            "label": NSNull(),
            "plan": "prolite",
            "status": "ok",
            "errorCode": NSNull(),
            "observedAt": iso(now.addingTimeInterval(-120)),
            "windows": [
                [
                    "id": "7d",
                    "label": "7d",
                    "windowSeconds": 604800,
                    "remainingPercent": 12,
                    "usedPercent": 88,
                    "resetsAt": iso(now.addingTimeInterval(1 * 86400 + 6 * 3600)),
                ],
            ],
            "balances": [],
        ]
        let deepseekMultiCurrency: [String: Any] = [
            "deviceId": devA,
            "provider": "deepseek",
            "accountKey": "slot:default",
            "label": NSNull(),
            "plan": NSNull(),
            "status": "ok",
            "errorCode": NSNull(),
            "observedAt": iso(now.addingTimeInterval(-90)),
            "windows": [],
            "balances": [
                [
                    "id": "cny-balance",
                    "unit": "CNY",
                    "available": true,
                    "unlimited": false,
                    "remaining": 58.2,
                ],
                [
                    "id": "usd-balance",
                    "unit": "USD",
                    "available": true,
                    "unlimited": false,
                    "remaining": 10.0,
                ],
            ],
        ]
        let agyHealthy: [String: Any] = [
            "deviceId": devA,
            "provider": "agy",
            "accountKey": "slot:default",
            "label": NSNull(),
            "plan": NSNull(),
            "status": "ok",
            "errorCode": NSNull(),
            "observedAt": iso(now.addingTimeInterval(-120)),
            "windows": [
                [
                    "id": "Gemini-Models:gemini-weekly",
                    "group": "Gemini Models",
                    "label": "Weekly Limit Remaining",
                    "windowSeconds": 604800,
                    "remainingPercent": 95,
                    "resetsAt": iso(now.addingTimeInterval(2 * 86400 + 10 * 3600)),
                ],
                [
                    "id": "Gemini-Models:gemini-5h",
                    "group": "Gemini Models",
                    "label": "Five Hour Limit Remaining",
                    "windowSeconds": 18000,
                    "remainingPercent": 79,
                    "resetsAt": iso(now.addingTimeInterval(1 * 3600 + 50 * 60)),
                ],
                [
                    "id": "Claude-and-GPT-models:3p-weekly",
                    "group": "Claude and GPT models",
                    "label": "Weekly Limit Remaining",
                    "windowSeconds": 604800,
                    "remainingPercent": 100,
                    "resetsAt": NSNull(),
                ],
                [
                    "id": "Claude-and-GPT-models:3p-5h",
                    "group": "Claude and GPT models",
                    "label": "Five Hour Limit Remaining",
                    "windowSeconds": 18000,
                    "remainingPercent": 100,
                    "resetsAt": NSNull(),
                ],
            ],
            "balances": [],
        ]
        let agyError: [String: Any] = [
            "deviceId": devA,
            "provider": "agy",
            "accountKey": "slot:default",
            "label": NSNull(),
            "plan": NSNull(),
            "status": "error",
            "errorCode": "timeout",
            "observedAt": iso(now.addingTimeInterval(-120)),
            "windows": [],
            "balances": [],
        ]

        try makeSnapshot(base: baseData, quotas: [zhipu, codexHealthy, agyHealthy]).write(to: snapshotURL)
        let model = MenuModel(enableHostEffects: false)
        model.popoverWindow = .today
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))

        let darkPopover3 = try captureBitmap(
            view: PopoverView(model: model, referenceNow: now),
            width: 448,
            height: nil,
            colorScheme: .dark,
            outputURL: outDir.appendingPathComponent("01-dark-popover-3dials-today.png")
        )
        let darkConsoleMin = try captureBitmap(
            view: ConsoleView(model: model, referenceNow: now),
            width: 1080,
            height: 740,
            colorScheme: .dark,
            outputURL: outDir.appendingPathComponent("03-dark-console-min-1080x740.png"),
            settleSeconds: 0.5
        )
        let darkConsoleDefault = try captureBitmap(
            view: ConsoleView(model: model, referenceNow: now),
            width: 1200,
            height: 820,
            colorScheme: .dark,
            outputURL: outDir.appendingPathComponent("04-dark-console-1200x820.png"),
            settleSeconds: 0.5
        )
        model.settingsPane = .general
        model.setAppearance(.dark)
        let darkSettingsGeneral = try captureBitmap(
            view: SettingsView(model: model, isOffscreenRender: true),
            width: 720,
            height: 540,
            colorScheme: .dark,
            outputURL: outDir.appendingPathComponent("05-dark-settings-general-720x540.png"),
            settleSeconds: 0.45
        )
        model.settingsPane = .sync
        let darkSettingsSync = try captureBitmap(
            view: SettingsView(model: model, isOffscreenRender: true),
            width: 720,
            height: 540,
            colorScheme: .dark,
            outputURL: outDir.appendingPathComponent("09-dark-settings-sync-720x540.png"),
            settleSeconds: 0.45
        )
        model.settingsPane = .diagnostics
        let darkSettingsDiagnostics = try captureBitmap(
            view: SettingsView(model: model, isOffscreenRender: true),
            width: 720,
            height: 540,
            colorScheme: .dark,
            outputURL: outDir.appendingPathComponent("11-dark-settings-diagnostics-720x540.png"),
            settleSeconds: 0.45
        )

        let lightPopover3 = try captureBitmap(
            view: PopoverView(model: model, referenceNow: now),
            width: 448,
            height: nil,
            colorScheme: .light,
            outputURL: outDir.appendingPathComponent("06-light-popover-3dials-today.png")
        )
        let lightConsoleDefault = try captureBitmap(
            view: ConsoleView(model: model, referenceNow: now),
            width: 1200,
            height: 820,
            colorScheme: .light,
            outputURL: outDir.appendingPathComponent("07-light-console-1200x820.png"),
            settleSeconds: 0.5
        )
        model.settingsPane = .general
        model.setAppearance(.auto)
        let lightSettingsGeneral = try captureBitmap(
            view: SettingsView(model: model, isOffscreenRender: true),
            width: 720,
            height: 540,
            colorScheme: .light,
            outputURL: outDir.appendingPathComponent("08-light-settings-general-720x540.png"),
            settleSeconds: 0.45
        )
        let fixturesDir = fixtureURL.deletingLastPathComponent()
        let populatedModel = MenuModel(
            enableHostEffects: false,
            client: CollectorClient(
                executable: URL(fileURLWithPath: "/usr/bin/true"),
                runner: FixtureCollectorRunner(fixturesDirectory: fixturesDir)
            )
        )
        populatedModel.settingsPane = .quotas
        populatedModel.setAppearance(.auto)
        let lightSettingsQuotas = try captureBitmap(
            view: SettingsView(model: populatedModel, isOffscreenRender: true),
            width: 720,
            height: 540,
            colorScheme: .light,
            outputURL: outDir.appendingPathComponent("10-light-settings-quotas-720x540.png"),
            settleSeconds: 0.1,
            waitUntil: {
                !populatedModel.quotaSettings.loading
                    && (populatedModel.quotaSettings.loaded || populatedModel.quotaSettings.loadError != nil)
            }
        )
        guard populatedModel.quotaSettings.loaded,
              !populatedModel.quotaSettings.loading,
              populatedModel.quotaSettings.loadError == nil,
              populatedModel.quotaSettings.targets.contains(where: { $0.kind == .cli }),
              populatedModel.quotaSettings.targets.contains(where: {
                  $0.kind == .api && $0.provider == .deepseek && $0.slot == "default" && $0.hasKey
              }) else {
            throw VerifyError.message(
                "10-light-settings-quotas-720x540.png: expected populated CLI + configured deepseek/default API quota targets (loadError: \(populatedModel.quotaSettings.loadError ?? "none"))"
            )
        }
        // Use a fresh model so `loadError` and `deviceNameError` start nil and `waitUntil` observes both requests completing.
        let unavailableModel = MenuModel(enableHostEffects: false)
        unavailableModel.settingsPane = .quotas
        unavailableModel.setAppearance(.dark)
        let darkSettingsQuotasUnavailable = try captureBitmap(
            view: SettingsView(model: unavailableModel, isOffscreenRender: true),
            width: 720,
            height: 540,
            colorScheme: .dark,
            outputURL: outDir.appendingPathComponent("12-dark-settings-quotas-unavailable-720x540.png"),
            settleSeconds: 0.1,
            waitUntil: {
                !unavailableModel.quotaSettings.loading
                    && unavailableModel.quotaSettings.loadError != nil
                    && unavailableModel.deviceNameError != nil
            }
        )
        guard !unavailableModel.quotaSettings.loaded,
              !unavailableModel.quotaSettings.loading,
              let quotaError = unavailableModel.quotaSettings.loadError,
              unavailableModel.deviceNameError == quotaError else {
            throw VerifyError.message("12-dark-settings-quotas-unavailable-720x540.png: expected matching unavailable status and quota error state")
        }

        try makeSnapshot(base: baseData, quotas: [zhipu, codexWarning, deepseekMultiCurrency, agyError]).write(to: snapshotURL)
        let edgeModel = MenuModel(enableHostEffects: false)
        edgeModel.popoverWindow = .last7d
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))

        let darkPopover4 = try captureBitmap(
            view: PopoverView(model: edgeModel, referenceNow: now),
            width: 448,
            height: nil,
            colorScheme: .dark,
            outputURL: outDir.appendingPathComponent("02-dark-popover-4dials-edge-7d.png")
        )

        try assertPopoverGeometry(darkPopover3, name: "01-dark-popover-3dials-today.png", colorScheme: .dark)
        try assertPopoverGeometry(darkPopover4, name: "02-dark-popover-4dials-edge-7d.png", colorScheme: .dark)
        try assertConsoleOuterRails(darkConsoleMin, name: "03-dark-console-min-1080x740.png", colorScheme: .dark)
        try assertConsoleOuterRails(darkConsoleDefault, name: "04-dark-console-1200x820.png", colorScheme: .dark)
        try assertSettingsGeometry(darkSettingsGeneral, name: "05-dark-settings-general-720x540.png", colorScheme: .dark, expectedCardCount: 3, expectsFlushTopCard: true, expectsFirstSidebarRowFlush: true)
        try assertPopoverGeometry(lightPopover3, name: "06-light-popover-3dials-today.png", colorScheme: .light)
        try assertConsoleOuterRails(lightConsoleDefault, name: "07-light-console-1200x820.png", colorScheme: .light)
        try assertSettingsGeometry(lightSettingsGeneral, name: "08-light-settings-general-720x540.png", colorScheme: .light, expectedCardCount: 3, expectsFlushTopCard: true, expectsFirstSidebarRowFlush: true)
        try assertSettingsGeometry(darkSettingsSync, name: "09-dark-settings-sync-720x540.png", colorScheme: .dark, expectedCardCount: 2)
        try assertSettingsGeometry(lightSettingsQuotas, name: "10-light-settings-quotas-720x540.png", colorScheme: .light, expectedCardCount: 3, allowsVerticalOverflow: true)
        try assertSettingsGeometry(darkSettingsDiagnostics, name: "11-dark-settings-diagnostics-720x540.png", colorScheme: .dark, expectedCardCount: 2)
        try assertSettingsGeometry(darkSettingsQuotasUnavailable, name: "12-dark-settings-quotas-unavailable-720x540.png", colorScheme: .dark, expectedCardCount: 4, allowsVerticalOverflow: true, expectsFlushTopCard: true)
        print("verify-ui: all pixel-rail assertions passed.")
    }
}
