import CoreMedia
import ReplayKit
import VideoToolbox

/// Broadcast upload extension: captures the iPhone screen via ReplayKit and
/// encodes it to H.264 Annex B, writing frames into the shared App Group
/// container (`mirror/stream.h264`) where the main app decodes them live
/// (see MirrorPreview) and — next step — a local HLS relay serves them to
/// the CarPlay video pipeline (see README.md, "Screen mirroring").
///
/// Start it from the Cast tab, or from Control Center: long-press Screen
/// Recording and choose CarCast.
final class SampleHandler: RPBroadcastSampleHandler {

    private var compressionSession: VTCompressionSession?
    private var fileHandle: FileHandle?
    private var frameCount = 0

    private var streamURL: URL {
        let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.veeru.carcast")
        let dir = (container ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("mirror", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("stream.h264")
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        // Fresh stream each time.
        try? FileManager.default.removeItem(at: streamURL)
        FileManager.default.createFile(atPath: streamURL.path, contents: nil)
        fileHandle = try? FileHandle(forWritingTo: streamURL)
        frameCount = 0
    }

    override func broadcastPaused() {}
    override func broadcastResumed() {}

    override func broadcastFinished() {
        if let session = compressionSession {
            VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(session)
            compressionSession = nil
        }
        try? fileHandle?.close()
        fileHandle = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case .video:
            encodeVideo(sampleBuffer)
        case .audioApp, .audioMic:
            break // Audio from the mirror is out of scope for this version.
        @unknown default:
            break
        }
    }

    // MARK: - H.264 encoding (Annex B)

    private func encodeVideo(_ sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if compressionSession == nil {
            let width = Int32(CVPixelBufferGetWidth(pixelBuffer))
            let height = Int32(CVPixelBufferGetHeight(pixelBuffer))
            var session: VTCompressionSession?
            let status = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault,
                width: width,
                height: height,
                codecType: kCMVideoCodecType_H264,
                encoderSpecification: nil,
                imageBufferAttributes: nil,
                compressedDataAllocator: nil,
                outputCallback: { refCon, _, status, _, sampleBuffer in
                    guard status == noErr, let sampleBuffer else { return }
                    let handler = Unmanaged<SampleHandler>.fromOpaque(refCon!).takeUnretainedValue()
                    handler.writeEncodedSample(sampleBuffer)
                },
                refcon: Unmanaged.passUnretained(self).toOpaque(),
                compressionSessionOut: &session
            )
            guard status == noErr, let session else { return }
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Baseline_AutoLevel)
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: 60 as CFNumber)
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
            VTCompressionSessionPrepareToEncodeFrames(session)
            compressionSession = session
        }
        guard let session = compressionSession else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        VTCompressionSessionEncodeFrame(session,
                                        imageBuffer: pixelBuffer,
                                        presentationTimeStamp: pts,
                                        duration: .invalid,
                                        frameProperties: nil,
                                        sourceFrameRefcon: nil,
                                        infoFlagsOut: nil)
        frameCount += 1
    }

    /// Convert the encoder's AVCC sample buffers to Annex B and append them
    /// to the shared stream file (SPS/PPS first, then each NAL with a start code).
    private func writeEncodedSample(_ sampleBuffer: CMSampleBuffer) {
        guard let fileHandle else { return }
        // SPS/PPS come from the format description on keyframes.
        if let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
           CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) != nil {
            var sps: [Data] = []
            var pps: [Data] = []
            var parameterSetCount = 0
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(formatDesc, parameterSetIndex: 0,
                                                               parameterSetPointerOut: nil, parameterSetSizeOut: nil,
                                                               parameterSetCountOut: &parameterSetCount, nalUnitHeaderLengthOut: nil)
            for index in 0..<parameterSetCount {
                var pointer: UnsafePointer<UInt8>?
                var size = 0
                CMVideoFormatDescriptionGetH264ParameterSetAtIndex(formatDesc, parameterSetIndex: index,
                                                                   parameterSetPointerOut: &pointer, parameterSetSizeOut: &size,
                                                                   parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
                guard let pointer else { continue }
                let data = Data(bytes: pointer, count: size)
                // Parameter set 0 is SPS, 1 is PPS.
                if index == 0 { sps.append(data) } else { pps.append(data) }
            }
            let isKeyframe = (CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]])?.first?[kCMSampleAttachmentKey_NotSync] == nil
            if isKeyframe {
                for set in sps + pps {
                    fileHandle.write(Data([0, 0, 0, 1]) + set)
                }
            }
        }
        // NAL units are length-prefixed (AVCC); rewrite with Annex B start codes.
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil,
                                         totalLengthOut: &length, dataPointerOut: &dataPointer) == noErr,
              let dataPointer else { return }
        var offset = 0
        while offset + 4 <= length {
            var nalLength: UInt32 = 0
            memcpy(&nalLength, dataPointer + offset, 4)
            nalLength = CFSwapInt32BigToHost(nalLength)
            offset += 4
            guard offset + Int(nalLength) <= length else { break }
            let nal = Data(bytes: dataPointer + offset, count: Int(nalLength))
            fileHandle.write(Data([0, 0, 0, 1]) + nal)
            offset += Int(nalLength)
        }
    }
}
