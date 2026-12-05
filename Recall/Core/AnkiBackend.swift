//
//  AnkiBackend.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Foundation
import RecallBridge
import SwiftProtobuf

/// Thin wrapper over Anki's Rust backend. Every method is a protobuf
/// request/response dispatched by (service, method) index; typed wrappers live
/// in Generated/AnkiBackend+Methods.swift.
///
/// The Rust backend is internally synchronized, so this is safe to call from
/// any thread. Calls block, so keep long ones (sync, import) off the main actor.
final class AnkiBackend: @unchecked Sendable {
    private let handle: OpaquePointer

    init(preferredLanguages: [String] = Locale.preferredLanguages) throws {
        var initMsg = Anki_Backend_BackendInit()
        initMsg.preferredLangs = preferredLanguages.map { $0.replacingOccurrences(of: "-", with: "_") }
        let bytes: [UInt8] = try initMsg.serializedBytes()

        var err = RecallBuffer(data: nil, len: 0)
        let ptr = bytes.withUnsafeBufferPointer { buf in
            recall_backend_open(buf.baseAddress, buf.count, &err)
        }
        guard let ptr else {
            let message = Self.takeString(err) ?? "Unknown error"
            throw AnkiError(kind: .ioError, message: "Couldn't start Anki backend: \(message)")
        }
        handle = ptr
    }

    deinit {
        recall_backend_close(handle)
    }

    func call<Input: SwiftProtobuf.Message, Output: SwiftProtobuf.Message>(
        service: UInt32, method: UInt32, _ input: Input
    ) throws -> Output {
        let inBytes: [UInt8] = try input.serializedBytes()
        var out = RecallBuffer(data: nil, len: 0)
        let status = inBytes.withUnsafeBufferPointer { buf in
            recall_backend_command(handle, service, method, buf.baseAddress, buf.count, &out)
        }
        let outData = Self.takeData(out)

        switch status {
        case 0:
            return try Output(serializedBytes: outData)
        case 1:
            let err = try Anki_Backend_BackendError(serializedBytes: outData)
            throw AnkiError(err)
        default:
            let message = String(decoding: outData, as: UTF8.self)
            throw AnkiError(kind: .ankidroidPanicError, message: message)
        }
    }

    private static func takeData(_ buf: RecallBuffer) -> Data {
        guard let ptr = buf.data else { return Data() }
        let data = Data(bytes: ptr, count: buf.len)
        recall_buffer_free(buf)
        return data
    }

    private static func takeString(_ buf: RecallBuffer) -> String? {
        guard buf.data != nil else { return nil }
        return String(decoding: takeData(buf), as: UTF8.self)
    }
}

struct AnkiError: LocalizedError, Sendable {
    typealias Kind = Anki_Backend_BackendError.Kind

    let kind: Kind
    let message: String

    init(kind: Kind, message: String) {
        self.kind = kind
        self.message = message
    }

    init(_ err: Anki_Backend_BackendError) {
        kind = err.kind
        message = err.message
    }

    var errorDescription: String? { message }

    var isAuthError: Bool { kind == .syncAuthError }
    var isInterrupted: Bool { kind == .interrupted }
}
