import Darwin
import Foundation

final class SingleInstanceLock {
    enum Result {
        case acquired(SingleInstanceLock)
        case alreadyRunning
        case unavailable
    }

    private let descriptor: Int32

    private init(descriptor: Int32) { self.descriptor = descriptor }

    deinit { close(descriptor) }

    static func acquire(in directory: URL) -> Result {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return .unavailable
        }

        let path = directory.appendingPathComponent("instance.lock").path
        let descriptor = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { return .unavailable }
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            return .acquired(SingleInstanceLock(descriptor: descriptor))
        }
        let contention = errno == EWOULDBLOCK
        close(descriptor)
        return contention ? .alreadyRunning : .unavailable
    }
}
