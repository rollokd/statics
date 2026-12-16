import Darwin
import Foundation

/// Memory use, split the way Activity Monitor splits it.
struct MemoryReader {
    private let total = ProcessInfo.processInfo.physicalMemory

    func read() -> MemoryReading? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Self.reading(
            internalPages: UInt64(stats.internal_page_count), purgeable: UInt64(stats.purgeable_count),
            wired: UInt64(stats.wire_count), compressed: UInt64(stats.compressor_page_count),
            pageSize: UInt64(pageSize), total: total)
    }

    static func reading(
        internalPages: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64, pageSize: UInt64, total: UInt64
    ) -> MemoryReading {
        MemoryReading(
            app: (internalPages - min(internalPages, purgeable)) * pageSize,
            wired: wired * pageSize, compressed: compressed * pageSize, total: total)
    }
}
