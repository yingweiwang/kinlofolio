import Foundation

/// Experimental dependency boundary: this is not a Keychain implementation.
protocol ScratchMemoryClearing {
    func secureClear(_ data: inout Data)
}

struct ScratchMemoryClearer: ScratchMemoryClearing {
    func secureClear(_ data: inout Data) {
        if !data.isEmpty {
            _ = data.withUnsafeMutableBytes { bytes in
                memset_s(bytes.baseAddress, bytes.count, 0, bytes.count)
            }
        }
        data = Data()
    }
}
