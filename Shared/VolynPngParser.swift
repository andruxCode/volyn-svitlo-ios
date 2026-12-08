// Shared/VolynPngParser.swift
import Foundation
import CoreGraphics
import UIKit

enum VolynPngParser {
    static let groups: [String] = [
        "1.1", "1.2", "2.1", "2.2", "3.1", "3.2",
        "4.1", "4.2", "5.1", "5.2", "6.1", "6.2"
    ]

    private static let expectedW = 1750
    private static let expectedH = 2250
    private static let columns = 24
    private static let inkLevel = 236
    private static let edge = 3
    private static let inset = 6
    private static let tol = 24

    private static let onRGB = (185, 200, 215)
    private static let offRGB = (68, 110, 155)

    private struct Span {
        let start: Int
        let end: Int
        var len: Int { end - start }
    }

    private static func runs(_ flags: [Bool]) -> [Span] {
        var out: [Span] = []
        var start = -1
        for i in 0..<flags.count {
            if flags[i] {
                if start < 0 { start = i }
            } else if start >= 0 {
                out.append(Span(start: start, end: i))
                start = -1
            }
        }
        if start >= 0 { out.append(Span(start: start, end: flags.count)) }
        return out
    }

    private static func near(_ r: Int, _ g: Int, _ b: Int, _ ref: (Int, Int, Int)) -> Bool {
        abs(r - ref.0) <= tol && abs(g - ref.1) <= tol && abs(b - ref.2) <= tol
    }

    static func parse(pngData: Data) throws -> [String: [Bool]] {
        guard let uiImg = UIImage(data: pngData), let cg = uiImg.cgImage else {
            throw NSError(domain: "VolynPng", code: 1, userInfo: [NSLocalizedDescriptionKey: "Не вдалося прочитати графік"])
        }
        let width = cg.width
        let height = cg.height
        guard width == expectedW && height == expectedH else {
            throw NSError(domain: "VolynPng", code: 2, userInfo: [NSLocalizedDescriptionKey: "Неочікуваний розмір графіка"])
        }

        let bytesPerRow = width * 4
        var rgba = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "VolynPng", code: 3, userInfo: [NSLocalizedDescriptionKey: "Помилка обробки зображення"])
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        var ink = [UInt8](repeating: 0, count: width * height)
        var colCounts = [Int](repeating: 0, count: width)
        var maxColCount = 0

        for y in 0..<height {
            let rowOff = y * width
            let byteRowOff = y * bytesPerRow
            for x in 0..<width {
                let p = byteRowOff + x * 4
                let r = Int(rgba[p])
                let g = Int(rgba[p + 1])
                let b = Int(rgba[p + 2])
                let lum = (299 * r + 587 * g + 114 * b) / 1000
                if lum < inkLevel {
                    ink[rowOff + x] = 1
                    colCounts[x] += 1
                }
            }
        }
        for c in colCounts where c > maxColCount { maxColCount = c }

        let threshold = maxColCount / 2
        let colFlags = colCounts.map { $0 > threshold }
        let allCols = runs(colFlags)
        guard allCols.count == columns + 2 else {
            throw NSError(domain: "VolynPng", code: 4, userInfo: [NSLocalizedDescriptionKey: "Не вдалося знайти колонки графіка"])
        }
        let labelCol = allCols[1]
        let timeCols = Array(allCols[2...])

        let xs = [labelCol.start + edge] + timeCols.map { $0.start + edge }
        var rowFlags = [Bool](repeating: false, count: height)
        for y in 0..<height {
            let rowOff = y * width
            var allInked = true
            for x in xs {
                if ink[rowOff + x] == 0 {
                    allInked = false
                    break
                }
            }
            rowFlags[y] = allInked
        }

        let bands = runs(rowFlags)
        let expectedBands = 2 * (1 + groups.count)
        guard bands.count == expectedBands else {
            throw NSError(domain: "VolynPng", code: 5, userInfo: [NSLocalizedDescriptionKey: "Не вдалося знайти рядки графіка"])
        }

        var halves: [[Span]] = []
        for h in 0..<2 {
            let base = h * (1 + groups.count)
            let rows = Array(bands[(base + 1)..<(base + 1 + groups.count)])
            halves.append(rows)
        }

        var result: [String: [Bool]] = [:]
        for g in 0..<groups.count {
            var slots = [Bool](repeating: true, count: 48)
            var idx = 0
            for h in 0..<2 {
                let row = halves[h][g]
                for c in 0..<columns {
                    let col = timeCols[c]
                    var onCount = 0
                    var offCount = 0
                    var total = 0
                    let y0 = row.start + inset
                    let y1 = row.end - inset
                    let x0 = col.start + inset
                    let x1 = col.end - inset
                    if y0 < y1 && x0 < x1 {
                        for y in y0..<y1 {
                            let byteRowOff = y * bytesPerRow
                            for x in x0..<x1 {
                                let p = byteRowOff + x * 4
                                let r = Int(rgba[p])
                                let gg = Int(rgba[p + 1])
                                let b = Int(rgba[p + 2])
                                if near(r, gg, b, onRGB) { onCount += 1 }
                                else if near(r, gg, b, offRGB) { offCount += 1 }
                                total += 1
                            }
                        }
                    }
                    if offCount * 10 >= total * 8 {
                        slots[idx] = false
                    } else if onCount * 10 >= total * 8 {
                        slots[idx] = true
                    } else {
                        slots[idx] = onCount >= offCount
                    }
                    idx += 1
                }
            }
            result[groups[g]] = slots
        }
        return result
    }

    static func slotsToMask(_ slots: [Bool]) -> String {
        String(slots.map { $0 ? "1" : "0" })
    }

    static func maskToSlots(_ mask: String?) -> [Bool]? {
        guard let mask = mask, mask.count == 48 else { return nil }
        return mask.map { $0 == "1" }
    }

    static func formatOutages(_ slots: [Bool]?) -> String {
        guard let slots = slots, slots.count == 48 else { return "немає даних" }
        var parts: [String] = []
        var start = -1
        for i in 0...48 {
            let isOff = i < 48 && !slots[i]
            if isOff {
                if start < 0 { start = i }
            } else if start >= 0 {
                parts.append("\(slotTime(start))–\(slotTime(i))")
                start = -1
            }
        }
        return parts.isEmpty ? "без відключень" : parts.joined(separator: ", ")
    }

    static func slotTime(_ slotIndex: Int) -> String {
        let totalMin = slotIndex * 30
        let h = totalMin / 60
        let m = totalMin % 60
        return String(format: "%02d:%02d", h, m)
    }
}
