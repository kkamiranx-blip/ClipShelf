import Foundation

/// Resident memory iOS counts against the current process, in MB. This is the
/// figure jetsam compares with the extension limit, so it is the number that matters.
enum MemoryProbe {
    static func footprintMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPointer, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576
    }

    static func footprintText() -> String {
        footprintMB().map { String(format: "%.1f MB", $0) } ?? "unavailable"
    }
}
