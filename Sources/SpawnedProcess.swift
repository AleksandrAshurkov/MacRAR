import Foundation

/// Starts a program with byte-exact arguments.
/// Foundation's `Process` rewrites every argument in decomposed Unicode (NFD): "й" becomes "и" + a combining mark.
/// Archive entry names then no longer match, and passwords differ from the ones other programs use.
final class SpawnedProcess {
    struct SpawnError: LocalizedError {
        let code: Int32
        var errorDescription: String? { String(cString: strerror(code)) }
    }

    private let path: String
    private let arguments: [String]
    private let environment: [String: String]
    private let directory: String?
    private var pid: pid_t = 0
    private var status: Int32?
    private let lock = NSLock()

    init(path: String, arguments: [String], environment: [String: String], directory: String?) {
        self.path = path; self.arguments = arguments; self.environment = environment; self.directory = directory
    }

    /// File descriptors stay open in this process; a nil descriptor means /dev/null.
    func run(input: Int32? = nil, output: Int32? = nil, error: Int32? = nil) throws {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        for (target, source, mode) in [(Int32(0), input, O_RDONLY), (1, output, O_WRONLY), (2, error, O_WRONLY)] {
            if let source { posix_spawn_file_actions_adddup2(&actions, source, target) }
            else { posix_spawn_file_actions_addopen(&actions, target, "/dev/null", mode, 0) }
        }
        if let directory { posix_spawn_file_actions_addchdir_np(&actions, directory) }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none); sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &all)
        // CLOEXEC_DEFAULT: the child gets only the three descriptors above, so pipes close when they should
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))

        var argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
        var envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var child: pid_t = 0
        let code = posix_spawn(&child, path, &actions, &attributes, &argv, &envp)
        guard code == 0 else { throw SpawnError(code: code) }
        lock.lock(); pid = child; lock.unlock()
    }

    /// Exit code; 128 + signal number when the program was killed.
    @discardableResult
    func waitUntilExit() -> Int32 {
        lock.lock(); let child = pid; let known = status; lock.unlock()
        if let known { return known }
        guard child > 0 else { return -1 }
        // WNOWAIT keeps the process id reserved until the lock is held: terminate() can never hit a reused id
        var info = siginfo_t()
        while waitid(P_PID, id_t(child), &info, WEXITED | WNOWAIT) == -1, errno == EINTR {}
        lock.lock(); defer { lock.unlock() }
        if let status { return status }
        var raw: Int32 = 0
        while waitpid(child, &raw, 0) == -1, errno == EINTR {}
        let signal = raw & 0x7f
        let code = signal == 0 ? (raw >> 8) & 0xff : 128 + signal
        status = code
        return code
    }

    func terminate() {
        lock.lock(); defer { lock.unlock() }
        if pid > 0, status == nil { kill(pid, SIGTERM) }
    }
}

/// Programs connected with pipes: `7zz x -so a.tar.gz | 7zz x -si -ttar`.
final class Pipeline {
    private let processes: [SpawnedProcess]
    private let output = Pipe()
    private var links: [Pipe] = []
    private var earlyErrors: FileHandle?

    init(_ processes: [SpawnedProcess]) { self.processes = processes }

    func start() throws {
        links = processes.dropLast().map { _ in Pipe() }
        earlyErrors = links.isEmpty ? nil : Self.unlinkedFile()
        defer { (links + [output]).forEach { try? $0.fileHandleForWriting.close() } }
        for (i, process) in processes.enumerated() {
            let input = i == 0 ? nil : links[i - 1].fileHandleForReading.fileDescriptor
            let isLast = i == processes.count - 1
            let out = (isLast ? output : links[i]).fileHandleForWriting.fileDescriptor
            do { try process.run(input: input, output: out, error: isLast ? out : earlyErrors?.fileDescriptor) }
            catch { terminate(); processes[..<i].forEach { $0.waitUntilExit() }; throw error }
        }
    }

    func terminate() { processes.forEach { $0.terminate() } }

    /// Blocks until everything has finished. Returns the first failure in the chain, not only the last program's code:
    /// in a damaged .tar.gz it is the first program that notices the wrong checksum.
    /// strict: false → only the last program counts (listing does not need the checksum of the whole archive).
    func finish(strict: Bool, onData: (Data) -> Void) -> (code: Int32, errors: String) {
        while true {
            let data = output.fileHandleForReading.availableData
            if data.isEmpty { break }
            onData(data)
        }
        let code = processes.last?.waitUntilExit() ?? -1
        let lastOK = code == 0 || code == 1
        if strict && lastOK {
            // The last program may stop at the end of the tar data. Read what is left, so that the previous one
            // reaches its checksum instead of failing with a broken pipe.
            for link in links { while !link.fileHandleForReading.availableData.isEmpty {} }
        } else {
            processes.dropLast().forEach { $0.terminate() }
        }
        let codes = processes.dropLast().map { $0.waitUntilExit() }
        guard strict, lastOK, let bad = codes.first(where: { $0 != 0 }) else { return (code, "") }
        try? earlyErrors?.seek(toOffset: 0)
        let text = (try? earlyErrors?.readToEnd()).flatMap { $0 }.map { String(decoding: $0, as: UTF8.self) } ?? ""
        return (bad, text)
    }

    private static func unlinkedFile() -> FileHandle? {
        var template = Array((NSTemporaryDirectory() + "macrar.XXXXXX").utf8CString)
        let fd = mkstemp(&template)
        guard fd >= 0 else { return nil }
        unlink(template)
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }
}
