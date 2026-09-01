//
//  WebArchive.swift
//  HtmlReview
//
//  Lightweight ZIP extraction built on the system Compression framework.
//  Supports stored (method 0) and deflate (method 8) entries.
//

import Foundation
import Compression

enum WebArchiveError: LocalizedError {
    case badFormat
    case unsupportedMethod(UInt16)
    case decompressFailed(String)

    var errorDescription: String? {
        switch self {
        case .badFormat:
            return "不是有效的 ZIP 文件"
        case .unsupportedMethod(let method):
            return "不支持的压缩方式（method \(method)）"
        case .decompressFailed(let name):
            return "解压失败：\(name)"
        }
    }
}

enum WebArchive {

    private static let localHeaderSignature: UInt32 = 0x04034b50
    private static let centralHeaderSignature: UInt32 = 0x02014b50
    private static let endOfCentralDirectorySignature: UInt32 = 0x06054b50

    /// Extracts `zipURL` into `destDir`. The directory is created if needed.
    static func unzip(zipURL: URL, to destDir: URL) throws {
        let data = try Data(contentsOf: zipURL, options: .mappedIfSafe)
        let fm = FileManager.default
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        let destRoot = destDir.standardizedFileURL
        var offset = 0

        while offset + 30 <= data.count {
            let signature = data.readUInt32(at: offset)
            if signature == centralHeaderSignature || signature == endOfCentralDirectorySignature {
                break
            }
            guard signature == localHeaderSignature else {
                throw WebArchiveError.badFormat
            }

            let flags = data.readUInt16(at: offset + 6)
            let method = data.readUInt16(at: offset + 8)
            var compressedSize = Int(data.readUInt32(at: offset + 18))
            let fileNameLength = Int(data.readUInt16(at: offset + 26))
            let extraLength = Int(data.readUInt16(at: offset + 28))

            let nameStart = offset + 30
            let nameEnd = nameStart + fileNameLength
            guard nameEnd <= data.count else { throw WebArchiveError.badFormat }
            let nameData = data.subdata(in: nameStart..<nameEnd)
            guard let name = decodeFileName(nameData, flags: flags), !name.isEmpty else {
                throw WebArchiveError.badFormat
            }

            let dataStart = nameEnd + extraLength
            guard dataStart <= data.count else { throw WebArchiveError.badFormat }

            // When bit 3 is set the sizes live in a data descriptor after the
            // payload; locate the payload end by scanning for the next header.
            if compressedSize == 0 && flags & 0x08 != 0 {
                compressedSize = scanPayloadLength(in: data, from: dataStart)
            }
            guard dataStart + compressedSize <= data.count else {
                throw WebArchiveError.badFormat
            }

            offset = dataStart + compressedSize
            if flags & 0x08 != 0 {
                // Skip the optional data descriptor (with or without signature).
                if offset + 4 <= data.count,
                   data.readUInt32(at: offset) == 0x08074b50 {
                    offset += 16
                } else {
                    offset += 12
                }
            }

            // Directory entry.
            if name.hasSuffix("/") {
                let dirURL = destRoot.appendingPathComponent(name)
                try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
                continue
            }

            // Zip-slip protection: the resolved path must stay inside destRoot.
            let fileURL = destRoot.appendingPathComponent(name).standardizedFileURL
            guard fileURL.path.hasPrefix(destRoot.path + "/") else { continue }

            let payload = data.subdata(in: dataStart..<(dataStart + compressedSize))
            let fileData: Data
            switch method {
            case 0:
                fileData = payload
            case 8:
                fileData = try inflate(payload, name: name)
            default:
                throw WebArchiveError.unsupportedMethod(method)
            }

            try fm.createDirectory(at: fileURL.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            try fileData.write(to: fileURL)
        }
    }

    // MARK: - Helpers

    /// Decodes an entry file name. GP flag bit 11 means UTF-8; otherwise try
    /// UTF-8 and fall back to GBK (common for archives made on Windows).
    private static func decodeFileName(_ data: Data, flags: UInt16) -> String? {
        if flags & 0x0800 != 0 {
            return String(data: data, encoding: .utf8)
        }
        if let name = String(data: data, encoding: .utf8) {
            return name
        }
        let gbk = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: gbk))
    }

    /// Finds the payload length by scanning for the next header signature or
    /// the data-descriptor signature.
    private static func scanPayloadLength(in data: Data, from start: Int) -> Int {
        var cursor = start
        while cursor + 4 <= data.count {
            let value = data.readUInt32(at: cursor)
            if value == localHeaderSignature
                || value == centralHeaderSignature
                || value == endOfCentralDirectorySignature
                || value == 0x08074b50 {
                break
            }
            cursor += 1
        }
        return cursor - start
    }

    /// Decompresses raw-deflate data using the Compression framework.
    private static func inflate(_ data: Data, name: String) throws -> Data {
        let bufferSize = 64 * 1024
        var output = Data()
        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }
        guard compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE,
                                      COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw WebArchiveError.decompressFailed(name)
        }
        defer { compression_stream_destroy(streamPtr) }

        return try data.withUnsafeBytes { (srcBuffer: UnsafeRawBufferPointer) in
            guard let srcBase = srcBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return Data()
            }
            streamPtr.pointee.src_ptr = srcBase
            streamPtr.pointee.src_size = data.count

            let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
            defer { dstBuffer.deallocate() }

            while true {
                streamPtr.pointee.dst_ptr = dstBuffer
                streamPtr.pointee.dst_size = bufferSize
                let status = compression_stream_process(streamPtr, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let written = bufferSize - streamPtr.pointee.dst_size
                if written > 0 {
                    output.append(dstBuffer, count: written)
                }
                switch status {
                case COMPRESSION_STATUS_OK:
                    continue
                case COMPRESSION_STATUS_END:
                    return output
                default:
                    throw WebArchiveError.decompressFailed(name)
                }
            }
        }
    }
}

private extension Data {
    func readUInt16(at offset: Int) -> UInt16 {
        self.withUnsafeBytes { buffer in
            buffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self)
        }
    }

    func readUInt32(at offset: Int) -> UInt32 {
        self.withUnsafeBytes { buffer in
            buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }
    }
}
