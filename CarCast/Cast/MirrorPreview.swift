import AVFoundation
import SwiftUI
import VideoToolbox

/// Live preview of the screen mirror on the iPhone itself.
///
/// The broadcast extension writes H.264 Annex B frames into the shared App
/// Group container (`mirror/stream.h264`). This view decodes them with
/// VideoToolbox and shows them in real time. It proves the capture pipeline
/// end to end; the same frame stream is what a local HLS relay would serve
/// to the CarPlay video pipeline (see README.md, "Screen mirroring").
final class MirrorDecoder: NSObject, ObservableObject {
    @Published var latestImage: CGImage?
    @Published var isReceiving = false

    private var decompressionSession: VTDecompressionSession?
    private var formatDescription: CMFormatDescription?
    private let fileURL: URL
    private var fileOffset: UInt64 = 0
    private var timer: Timer?
    private var pendingNALs: [Data] = []

    override init() {
        let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.veeru.carcast")
        fileURL = (container ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("mirror/stream.h264")
        super.init()
    }

    func start() {
        stop()
        fileOffset = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.drainNewBytes()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let session = decompressionSession {
            VTDecompressionSessionInvalidate(session)
            decompressionSession = nil
        }
        formatDescription = nil
        pendingNALs = []
    }

    // MARK: - Annex B parsing

    private func drainNewBytes() {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > fileOffset else { return }
        try? handle.seek(toOffset: fileOffset)
        let data = handle.readDataToEndOfFile()
        fileOffset = size
        guard !data.isEmpty else { return }
        isReceiving = true
        parseAnnexB(data)
    }

    /// Split Annex B stream on 00 00 00 01 / 00 00 01 start codes.
    private func parseAnnexB(_ data: Data) {
        var buffer = Data()
        if let leftover = pendingNALs.popLast() { buffer.append(leftover) }
        buffer.append(data)
        var nalStart = buffer.startIndex
        var index = buffer.startIndex
        var found: [(Range<Data.Index>, Data)] = []
        while index < buffer.endIndex {
            if buffer[index] == 0,
               buffer.distance(from: index, to: buffer.endIndex) >= 4,
               buffer[index + 1] == 0,
               buffer[index + 2] == 0,
               buffer[index + 3] == 1 {
                if nalStart < index { found.append((nalStart..<index, buffer[nalStart..<index])) }
                nalStart = index + 4
                index = nalStart
            } else if buffer[index] == 0,
                      buffer.distance(from: index, to: buffer.endIndex) >= 3,
                      buffer[index + 1] == 0,
                      buffer[index + 2] == 1 {
                if nalStart < index { found.append((nalStart..<index, buffer[nalStart..<index])) }
                nalStart = index + 3
                index = nalStart
            } else {
                index = buffer.index(after: index)
            }
        }
        // Keep the trailing partial NAL for the next read.
        if nalStart < buffer.endIndex {
            pendingNALs = [Data(buffer[nalStart...])]
        }
        for (_, nal) in found { handleNAL(Data(nal)) }
    }

    private func handleNAL(_ nal: Data) {
        guard let first = nal.first else { return }
        let nalType = first & 0x1F
        if nalType == 7 || nalType == 8 { // SPS / PPS
            rebuildSession(with: nal, type: nalType)
            return
        }
        guard nalType == 5 || nalType == 1, let session = decompressionSession else { return }
        decode(nal, session: session)
    }

    private var sps: Data?
    private var pps: Data?

    private func rebuildSession(with nal: Data, type: UInt8) {
        if type == 7 { sps = nal } else { pps = nal }
        guard let sps, let pps else { return }
        // Build the format description with the parameter-set pointers only
        // alive inside the withUnsafeBytes closures — never stored.
        var desc: CMFormatDescription?
        let status: OSStatus = sps.withUnsafeBytes { spsBytes in
            pps.withUnsafeBytes { ppsBytes in
                guard let spsAddr = spsBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let ppsAddr = ppsBytes.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return paramErr
                }
                var sets = [spsAddr, ppsAddr]
                var sizes = [sps.count, pps.count]
                return sets.withUnsafeBufferPointer { setsPtr in
                    sizes.withUnsafeBufferPointer { sizesPtr in
                        CMVideoFormatDescriptionCreateFromH264ParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 2,
                            parameterSetPointers: setsPtr.baseAddress!,
                            parameterSetSizes: sizesPtr.baseAddress!,
                            nalUnitHeaderLength: 4,
                            formatDescriptionOut: &desc
                        )
                    }
                }
            }
        }
        guard status == noErr, let desc else { return }
        formatDescription = desc
        if let old = decompressionSession { VTDecompressionSessionInvalidate(old) }
        var session: VTDecompressionSession?
        var callback = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { refCon, _, status, _, imageBuffer, _, _ in
                guard status == noErr, let imageBuffer else { return }
                let decoder = Unmanaged<MirrorDecoder>.fromOpaque(refCon!).takeUnretainedValue()
                var cgImage: CGImage?
                VTCreateCGImageFromCVPixelBuffer(imageBuffer, options: nil, imageOut: &cgImage)
                if let cgImage {
                    DispatchQueue.main.async { decoder.latestImage = cgImage }
                }
            },
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        let attrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        ]
        VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: desc,
            decoderSpecification: nil,
            imageBufferAttributes: attrs as CFDictionary,
            outputCallback: &callback,
            decompressionSessionOut: &session
        )
        decompressionSession = session
    }

    private func decode(_ nal: Data, session: VTDecompressionSession) {
        // Length-prefix the NAL (AVCC format: 4-byte big-endian length).
        var prefixed = Data()
        var length = UInt32(nal.count).bigEndian
        prefixed.append(Data(bytes: &length, count: 4))
        prefixed.append(nal)

        var blockBuffer: CMBlockBuffer?
        var sampleBuffer: CMSampleBuffer?
        // blockAllocator kCFAllocatorDefault makes the block buffer copy the
        // bytes, so `prefixed` can go out of scope safely.
        let status = prefixed.withUnsafeBytes { ptr in
            CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: UnsafeMutableRawPointer(mutating: ptr.baseAddress!),
                blockLength: prefixed.count,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: prefixed.count,
                flags: 0,
                blockBufferOut: &blockBuffer
            )
        }
        guard status == noErr, let blockBuffer else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .invalid, decodeTimeStamp: .invalid)
        CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: [blockBuffer.dataLength],
            sampleBufferOut: &sampleBuffer
        )
        guard let sampleBuffer else { return }
        VTDecompressionSessionDecodeFrame(session, sampleBuffer: sampleBuffer, flags: [], frameRefcon: nil, infoFlagsOut: nil)
    }
}

struct MirrorPreview: View {
    @StateObject private var decoder = MirrorDecoder()

    var body: some View {
        ZStack {
            Color.black
            if let image = decoder.latestImage {
                Image(decorative: image, scale: 1.0)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "rectangle.on.rectangle")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    Text(decoder.isReceiving ? "Connecting…" : "Mirror preview — start casting to see your screen here")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
            }
        }
        .onAppear { decoder.start() }
        .onDisappear { decoder.stop() }
    }
}
