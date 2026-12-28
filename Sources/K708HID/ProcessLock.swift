import Darwin
import K708Core

/// Un solo proceso a la vez: la app y la terminal usan el mismo canal y mezclarían sus paquetes.
/// El sistema libera el bloqueo aunque el proceso termine de golpe.
final class ProcessLock {
    private let descriptor: Int32

    /// Carpeta temporal del usuario según el sistema, no según TMPDIR, para que todos los procesos coincidan.
    static var defaultPath: String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        return (length > 0 && length <= buffer.count ? String(cString: buffer) : "/tmp/") + "k708-macos.lock"
    }

    init(path: String = defaultPath) throws {
        let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw K708Error("no se pudo crear el bloqueo \(path) (errno \(errno))") }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw K708Error("otro proceso está usando el teclado; espera a que termine")
        }
        descriptor = fd
    }

    deinit { close(descriptor) }
}
