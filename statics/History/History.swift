import Foundation

/// What is kept for each minute.
enum Lane: Int, CaseIterable, Sendable {
    case cpuUser, cpuSystem, cpuTotal, gpu, memory, download, upload, read, write, charge
    /// 1 while on the charger, 0 on battery. New lanes go at the end, so older files can still be read.
    case pluggedIn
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

    /// Fills in the charge, and whether the charger was in, for minutes Statics didn't record, between readings from macOS's power log.
    /// It only draws a line where little can have happened: the same power source at both ends, and the same charge or a short gap.
    mutating func fillCharge(_ entries: [PowerHistory.Entry], now: Date) {
        let current = Self.minute(of: now)
        for (old, new) in zip(entries, entries.dropFirst()) where old.onBattery == new.onBattery && new.date > old.date {
            let length = new.date.timeIntervalSince(old.date)
            guard old.charge == new.charge || length <= 2 * 3600 else { continue }
            let first = max(Self.minute(of: old.date), current - Self.minutes + 1), last = min(Self.minute(of: new.date), current - 1)
            guard first <= last else { continue }
            for minute in first...last {
                let share = min(1, max(0, Self.date(of: minute).timeIntervalSince(old.date) / length))
                fill(.charge, minute, Float(old.charge + (new.charge - old.charge) * share))
                fill(.pluggedIn, minute, old.onBattery ? 0 : 1)
            }
        }
    }

    /// Leaves anything already recorded alone.
    private mutating func fill(_ lane: Lane, _ minute: Int, _ value: Float) {
        let slot = minute % Self.minutes, cell = slot * Self.stride + lane.rawValue * 3
        if slots[slot] != Int32(minute) {
            guard slots[slot] < Int32(minute) else { return }
            slots[slot] = Int32(minute)
            for index in 0..<Self.stride { cells[slot * Self.stride + index] = 0 }
        }
        guard cells[cell + 1] == 0 else { return }
        cells[cell] = value * 60
        cells[cell + 1] = 60
        cells[cell + 2] = value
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

    /// Nil if the file is damaged. A file from before a lane was added is read, with that lane empty.
    init?(_ data: Data) {
        let header = Self.signature.count + 8, slotBytes = Self.minutes * 4
        guard data.count > header, data.prefix(Self.signature.count).elementsEqual(Self.signature) else { return nil }
        let (lanes, first) = data.withUnsafeBytes { ($0.loadUnaligned(fromByteOffset: 8, as: Int32.self), $0.loadUnaligned(fromByteOffset: 12, as: Int32.self)) }
        guard lanes > 0, lanes <= Int32(Lane.allCases.count) else { return nil }
        let savedStride = Int(lanes) * 3
        guard data.count == header + slotBytes + Self.minutes * savedStride * 4 else { return nil }
        firstMinute = first > 0 ? Int(first) : nil
        _ = slots.withUnsafeMutableBytes { data.copyBytes(to: $0, from: data.startIndex + header ..< data.startIndex + header + slotBytes) }
        var saved = [Float](repeating: 0, count: Self.minutes * savedStride)
        _ = saved.withUnsafeMutableBytes { data.copyBytes(to: $0, from: data.startIndex + header + slotBytes ..< data.endIndex) }
        guard saved.allSatisfy(\.isFinite) else { return nil }
        for slot in 0..<Self.minutes {
            cells.replaceSubrange(slot * Self.stride ..< slot * Self.stride + savedStride, with: saved[slot * savedStride ..< (slot + 1) * savedStride])
        }
    }
}
