import Foundation

/// What is kept for each minute.
enum Lane: Int, CaseIterable, Sendable {
    case cpuUser, cpuSystem, cpuTotal, gpu, memory, download, upload, read, write, charge
}

/// One average and one peak per minute for the last 24 hours. Minutes with nothing recorded stay empty.
struct History: Sendable, Equatable {
    static let minutes = 1440
    private static let stride = Lane.allCases.count * 3

    /// The first minute ever recorded, for "Recording since". Minutes are counted from 1970.
    private(set) var firstMinute: Int?
    /// Which minute each slot holds, or 0.
    private var slots = [Int32](repeating: 0, count: minutes)
    /// For each slot and lane: the sum of value × seconds, the seconds recorded, and the highest value.
    private var cells = [Float](repeating: 0, count: minutes * stride)

    static func minute(of date: Date) -> Int { Int((date.timeIntervalSince1970 / 60).rounded(.down)) }
    static func date(of minute: Int) -> Date { Date(timeIntervalSince1970: Double(minute) * 60) }

    /// Records values that held from one moment to another. A stretch that crosses into another minute is shared between them.
    mutating func add(_ values: [Lane: Double], from start: Date, to end: Date) {
        // Anything longer than two readings with the display asleep means time was missed, so leave a gap.
        guard end > start, end.timeIntervalSince(start) < 150 else { return }
        for minute in Self.minute(of: start)...Self.minute(of: end) {
            let from = max(start, Self.date(of: minute)), to = min(end, Self.date(of: minute + 1))
            let seconds = Float(to.timeIntervalSince(from))
            guard seconds > 0 else { continue }
            let slot = minute % Self.minutes
            if slots[slot] != Int32(minute) {
                slots[slot] = Int32(minute)
                for index in 0..<Self.stride { cells[slot * Self.stride + index] = 0 }
            }
            firstMinute = min(firstMinute ?? minute, minute)
            for (lane, value) in values {
                let cell = slot * Self.stride + lane.rawValue * 3
                cells[cell] += Float(value) * seconds
                cells[cell + 1] += seconds
                cells[cell + 2] = max(cells[cell + 2], Float(value))
            }
        }
    }

    struct Summary: Equatable, Sendable { let average: Double; let peak: Double }

    /// The average over the recorded part of some minutes, or nil if none of them were recorded.
    func summary(_ lane: Lane, minutes: Range<Int>) -> Summary? {
        var sum = 0.0, seconds = 0.0, peak = 0.0
        for minute in minutes where minute >= 0 {
            let slot = minute % Self.minutes
            guard slots[slot] == Int32(minute) else { continue }
            let cell = slot * Self.stride + lane.rawValue * 3
            sum += Double(cells[cell])
            seconds += Double(cells[cell + 1])
            peak = max(peak, Double(cells[cell + 2]))
        }
        return seconds > 0 ? Summary(average: sum / seconds, peak: peak) : nil
    }

    // MARK: Saving

    private static let signature: [UInt8] = Array("statics1".utf8)

    /// The signature, the number of lanes, the first minute, then the two arrays as they are in memory.
    func encoded() -> Data {
        var data = Data(Self.signature)
        withUnsafeBytes(of: Int32(Lane.allCases.count).littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(firstMinute ?? 0).littleEndian) { data.append(contentsOf: $0) }
        slots.withUnsafeBytes { data.append(contentsOf: $0) }
        cells.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    init() {}

    /// Nil if the file is damaged or from a version that kept different things.
    init?(_ data: Data) {
        let header = Self.signature.count + 8, slotBytes = Self.minutes * 4, cellBytes = Self.minutes * Self.stride * 4
        guard data.count == header + slotBytes + cellBytes, data.prefix(Self.signature.count).elementsEqual(Self.signature) else { return nil }
        let (lanes, first) = data.withUnsafeBytes { ($0.loadUnaligned(fromByteOffset: 8, as: Int32.self), $0.loadUnaligned(fromByteOffset: 12, as: Int32.self)) }
        guard lanes == Int32(Lane.allCases.count) else { return nil }
        firstMinute = first > 0 ? Int(first) : nil
        _ = slots.withUnsafeMutableBytes { data.copyBytes(to: $0, from: data.startIndex + header ..< data.startIndex + header + slotBytes) }
        _ = cells.withUnsafeMutableBytes { data.copyBytes(to: $0, from: data.startIndex + header + slotBytes ..< data.endIndex) }
        guard cells.allSatisfy(\.isFinite) else { return nil }
    }
}
