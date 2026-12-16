import DiskArbitration
import Foundation
import IOKit
import IOKit.storage

/// Read and write speed of all physical drives together. Disk images are left out, because their traffic also reaches the real drive.
final class StorageSpeedReader {
    struct Count: Equatable { let read: UInt64; let written: UInt64 }

    private var drivers: [UInt64: io_registry_entry_t] = [:]
    private var last: (counts: [UInt64: Count], time: Double)?

    deinit { drivers.values.forEach { IOObjectRelease($0) } }

    /// Looks for drives that were plugged in or removed.
    func refreshDrives() {
        var found: [UInt64: io_registry_entry_t] = [:]
        Registry.each(kIOBlockStorageDriverClass) { driver in
            let connection = Registry.inherited(driver, "Protocol Characteristics", as: [String: Any].self)?["Physical Interconnect"] as? String
            guard connection != "Virtual Interface" else { return }
            IOObjectRetain(driver)
            found[Registry.identifier(driver)] = driver
        }
        drivers.values.forEach { IOObjectRelease($0) }
        drivers = found
    }

    func reset() { last = nil }

    func read() -> StorageSpeed? {
        if drivers.isEmpty { refreshDrives() }
        let counts = drivers.compactMapValues { driver -> Count? in
            guard let statistics = Registry.property(driver, kIOBlockStorageDriverStatisticsKey, as: [String: Any].self),
                  let read = statistics[kIOBlockStorageDriverStatisticsBytesReadKey] as? UInt64,
                  let written = statistics[kIOBlockStorageDriverStatisticsBytesWrittenKey] as? UInt64 else { return nil }
            return Count(read: read, written: written)
        }
        guard !counts.isEmpty else { return nil }
        let now = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
        defer { last = (counts, now) }
        return last.flatMap { Self.speed(from: $0.counts, to: counts, seconds: now - $0.time) }
    }

    /// Only compares drives present both times, so plugging one in doesn't look like a burst.
    static func speed(from old: [UInt64: Count], to new: [UInt64: Count], seconds: Double) -> StorageSpeed? {
        guard seconds > 0 else { return nil }
        var read: UInt64 = 0, written: UInt64 = 0
        for (id, count) in new {
            guard let before = old[id], count.read >= before.read, count.written >= before.written else { continue }
            read += count.read - before.read
            written += count.written - before.written
        }
        return StorageSpeed(read: Double(read) / seconds, write: Double(written) / seconds)
    }
}

/// Free space on the startup drive and up to three others. Slow enough to run only once a minute.
enum VolumeReader {
    static func read() -> [Volume] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeIsLocalKey, .volumeIsRootFileSystemKey,
        ]
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        var seen: Set<String> = [], volumes: [Volume] = []
        let startup = URL(filePath: "/")
        for url in [startup] + mounted.filter({ $0.path != "/" }) {
            // Volumes in one container share their space, so list it once. Network drives can hang, so they are left out.
            guard let device = device(of: url), seen.insert(container(of: device)).inserted, url == startup || !isDiskImage(url),
                  let values = try? url.resourceValues(forKeys: keys), values.volumeIsLocal == true,
                  let total = values.volumeTotalCapacity, total > 0, let now = values.volumeAvailableCapacity else { continue }
            let withPurgeable = max(Int64(now), values.volumeAvailableCapacityForImportantUsage ?? 0)
            volumes.append(Volume(name: values.volumeName ?? url.lastPathComponent, total: Int64(total), free: withPurgeable, purgeable: withPurgeable - Int64(now)))
            if volumes.count == 4 { break }
        }
        return volumes
    }

    /// For example "/dev/disk3s1s1".
    private static func device(of url: URL) -> String? {
        var info = statfs()
        guard statfs(url.path, &info) == 0 else { return nil }
        let name = withUnsafeBytes(of: &info.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return name.hasPrefix("/dev/disk") ? name : nil
    }

    /// "/dev/disk3s1s1" is in "/dev/disk3".
    static func container(of device: String) -> String {
        let digits = device.dropFirst("/dev/disk".count).prefix(while: \.isNumber)
        return "/dev/disk" + digits
    }

    private static func isDiskImage(_ url: URL) -> Bool {
        guard let session = DASessionCreate(nil), let disk = DADiskCreateFromVolumePath(nil, session, url as CFURL),
              let description = DADiskCopyDescription(disk) as? [String: Any] else { return false }
        return description[kDADiskDescriptionDeviceProtocolKey as String] as? String == "Virtual Interface"
    }
}
