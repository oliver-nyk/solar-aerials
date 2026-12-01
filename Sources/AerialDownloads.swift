import AVFoundation
import SwiftUI

struct AerialDownload {
    let clip: AerialClip
    let source: URL
    let destination: URL

    static func isAppleURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil else { return false }
        return host == "apple.com" || host.hasSuffix(".apple.com")
    }

    var writableDirectory: URL? {
        let files = FileManager.default
        var parent = destination.deletingLastPathComponent()
        while !files.fileExists(atPath: parent.path), parent.path != "/" {
            parent.deleteLastPathComponent()
        }
        var isDirectory: ObjCBool = false
        guard files.fileExists(atPath: parent.path, isDirectory: &isDirectory), isDirectory.boolValue,
              files.isWritableFile(atPath: parent.path) else { return nil }
        return parent
    }
}

struct AerialDownloadPlan: Identifiable {
    let id = UUID()
    let jobs: [AerialDownload]
    let knownBytes: Int64
    let unknownCount: Int

    var sizeDescription: String {
        let size = ByteCountFormatter.string(fromByteCount: knownBytes, countStyle: .file)
        if unknownCount == 0 { return tr("Estimated size: %@", size) }
        if knownBytes > 0 { return tr("Estimated size: at least %@. Some sizes are unavailable.", size) }
        return tr("Estimated size unavailable")
    }
}

@MainActor
final class AerialDownloads: ObservableObject {
    @Published var proposal: AerialDownloadPlan?
    @Published private(set) var estimating = false
    @Published private(set) var activeIDs: Set<String> = []
    @Published private(set) var failures: [String: String] = [:]
    @Published private(set) var notice: String?

    var busy: Bool { estimating || !activeIDs.isEmpty }

    private let session: URLSession

    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration, delegate: AppleRedirects(), delegateQueue: nil)
    }

    func prepare(_ jobs: [AerialDownload], library: WallpaperLibrary) {
        guard !busy, proposal == nil else { return }
        let missing = jobs.filter { library.localVideo(for: $0.clip) == nil }
        guard !missing.isEmpty else { return }
        notice = nil
        guard missing.allSatisfy({ $0.writableDirectory != nil }) else {
            notice = tr("This Mac’s wallpaper cache is protected. Download these videos in System Wallpaper Settings.")
            return
        }
        estimating = true
        Task {
            let sizes = await withTaskGroup(of: Int64?.self) { group in
                for job in missing {
                    group.addTask { [session] in await Self.estimatedBytes(from: job.source, session: session) }
                }
                var sizes: [Int64?] = []
                for await size in group { sizes.append(size) }
                return sizes
            }
            let known = sizes.compactMap { $0 }
            proposal = AerialDownloadPlan(jobs: missing, knownBytes: known.reduce(0, +),
                                         unknownCount: missing.count - known.count)
            estimating = false
        }
    }

    func start(_ plan: AerialDownloadPlan, library: WallpaperLibrary, didInstall: @escaping (AerialClip) -> Void) {
        proposal = nil
        guard !busy else { return }
        let missing = plan.jobs.filter { library.localVideo(for: $0.clip) == nil }
        guard !missing.isEmpty else { return }
        let parents = missing.compactMap(\.writableDirectory)
        guard parents.count == missing.count else {
            notice = tr("This Mac’s wallpaper cache is protected. Download these videos in System Wallpaper Settings.")
            return
        }
        if missing.count == plan.jobs.count, let parent = parents.first,
           let capacity = try? parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]),
           let available = [capacity.volumeAvailableCapacityForImportantUsage, capacity.volumeAvailableCapacity.map(Int64.init)]
               .compactMap({ $0 }).max(), available < plan.knownBytes {
            notice = tr("There isn’t enough disk space for these downloads.")
            return
        }
        activeIDs = Set(missing.map(\.clip.id))
        notice = nil
        for job in missing {
            failures.removeValue(forKey: job.clip.id)
            Task {
                do {
                    try await Self.transfer(job, session: session)
                    didInstall(job.clip)
                } catch {
                    if library.localVideo(for: job.clip) != nil {
                        didInstall(job.clip)
                    } else {
                        failures[job.clip.id] = error.localizedDescription
                    }
                }
                activeIDs.remove(job.clip.id)
            }
        }
    }

    private nonisolated static func estimatedBytes(from source: URL, session: URLSession) async -> Int64? {
        var request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "HEAD"
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.expectedContentLength > 0 else { return nil }
        return http.expectedContentLength
    }

    private nonisolated static func transfer(_ job: AerialDownload, session: URLSession) async throws {
        if WallpaperLibrary.isVideo(job.destination) { return }
        var request = URLRequest(url: job.source)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (file, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        try await install(file, response: response, destination: job.destination)
    }

    nonisolated static func install(_ file: URL, response: URLResponse, destination: URL) async throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let bytes = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              http.expectedContentLength <= 0 || Int64(bytes) == http.expectedContentLength,
              WallpaperLibrary.isVideo(file) else {
            throw InvalidVideo()
        }

        let files = FileManager.default
        let directory = destination.deletingLastPathComponent()
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let staging = directory.appendingPathComponent(".\(UUID().uuidString).download.mov")
        defer { try? files.removeItem(at: staging) }
        try files.moveItem(at: file, to: staging)
        guard let tracks = try? await AVURLAsset(url: staging).loadTracks(withMediaType: .video),
              !tracks.isEmpty else {
            throw InvalidVideo()
        }
        // Publish the verified file with a same-directory rename. An existing system download wins.
        do { try files.moveItem(at: staging, to: destination) }
        catch {
            guard WallpaperLibrary.isVideo(destination) else { throw error }
        }
    }

    private struct InvalidVideo: LocalizedError {
        var errorDescription: String? { tr("Apple didn’t return a complete aerial video.") }
    }
}

private final class AppleRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.flatMap { AerialDownload.isAppleURL($0) ? request : nil })
    }
}
