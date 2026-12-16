import Foundation
import IOKit

/// Short helpers for macOS's registry of hardware and drivers.
enum Registry {
    /// Calls `body` with each service of a class. The object is released afterwards, so retain it to keep it.
    static func each(_ className: String, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        walk(iterator, body)
    }

    static func eachChild(of entry: io_registry_entry_t, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        walk(iterator, body)
    }

    private static func walk(_ iterator: io_iterator_t, _ body: (io_registry_entry_t) -> Void) {
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            body(entry)
            IOObjectRelease(entry)
        }
    }

    static func property<T>(_ entry: io_registry_entry_t, _ key: String, as type: T.Type = T.self) -> T? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue() as? T
    }

    /// Looks for a property on an entry and everything above it.
    static func inherited<T>(_ entry: io_registry_entry_t, _ key: String, as type: T.Type = T.self) -> T? {
        let options = IOOptionBits(kIORegistryIterateParents | kIORegistryIterateRecursively)
        return IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, nil, options) as? T
    }

    static func name(_ entry: io_registry_entry_t) -> String {
        var name = [CChar](repeating: 0, count: 128)
        guard IORegistryEntryGetName(entry, &name) == KERN_SUCCESS else { return "" }
        return String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    static func identifier(_ entry: io_registry_entry_t) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(entry, &id)
        return id
    }
}
