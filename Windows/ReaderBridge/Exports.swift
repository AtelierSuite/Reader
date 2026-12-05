import Foundation

// Hanami's interface to the Windows app: a C ABI with no dependencies.
//
// The host copies a UTF-8 JSON request (and optionally a byte payload, such as an OPML file) into
// memory it allocated with `reader_alloc`, then calls `reader_call`. The response is JSON, plus an
// optional byte payload, which the host reads through the `reader_response_*` and
// `reader_payload_*` accessors before its next call. Work that takes time runs as a job;
// `reader_pump` runs the main actor's queue for a moment and returns finished jobs and changes.
// Every call must come from the thread that loaded the library, which Swift treats as main.

private nonisolated(unsafe) var response = Buffer()
private nonisolated(unsafe) var payload = Buffer()

private struct Buffer {
    var pointer: UnsafeMutableRawPointer?
    var count = 0

    mutating func replace(with bytes: some Collection<UInt8>) {
        pointer?.deallocate()
        count = bytes.count
        pointer = UnsafeMutableRawPointer.allocate(byteCount: max(count, 1), alignment: 8)
        UnsafeMutableRawBufferPointer(start: pointer, count: count).copyBytes(from: bytes)
    }
}

@_cdecl("reader_alloc")
public func readerAlloc(_ size: Int32) -> UnsafeMutableRawPointer {
    UnsafeMutableRawPointer.allocate(byteCount: max(Int(size), 1), alignment: 8)
}

@_cdecl("reader_free")
public func readerFree(_ pointer: UnsafeMutableRawPointer?) {
    pointer?.deallocate()
}

/// Handles one request. Returns 0; failures are reported inside the response.
@_cdecl("reader_call")
public func readerCall(
    _ request: UnsafeRawPointer, _ requestLength: Int32, _ input: UnsafeRawPointer?, _ inputLength: Int32
) -> Int32 {
    let requestData = Data(bytes: request, count: Int(requestLength))
    let inputData = input.map { Data(bytes: $0, count: Int(inputLength)) }
    let (json, output) = MainActor.assumeIsolated {
        Bridge.shared.handle(requestData, payload: inputData)
    }
    response.replace(with: json)
    payload.replace(with: output ?? Data())
    return 0
}

/// Runs queued main-actor work for up to `milliseconds`, then leaves the events since the last
/// pump in the response.
@_cdecl("reader_pump")
public func readerPump(_ milliseconds: Int32) -> Int32 {
    RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: Double(milliseconds) / 1000))
    let json = MainActor.assumeIsolated { Bridge.shared.drainEvents() }
    response.replace(with: json)
    payload.replace(with: Data())
    return 0
}

@_cdecl("reader_response_pointer")
public func readerResponsePointer() -> UnsafeMutableRawPointer? { response.pointer }

@_cdecl("reader_response_length")
public func readerResponseLength() -> Int32 { Int32(response.count) }

@_cdecl("reader_payload_pointer")
public func readerPayloadPointer() -> UnsafeMutableRawPointer? { payload.pointer }

@_cdecl("reader_payload_length")
public func readerPayloadLength() -> Int32 { Int32(payload.count) }
