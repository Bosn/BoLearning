import Darwin
import Foundation

struct GoRunResult {
    let stdout: String
    let stderr: String
    let status: Int32
    let seconds: Double
    var passed: Bool { status == 0 }
}

enum GoRunner {
    static let maxInput = 32 * 1024
    static let maxOutput = 64 * 1024
    #if !APP_STORE || DEBUG
    private static let maxCode = 128 * 1024
    private static let temporaryRoot: URL = {
        let url = FileManager.default.temporaryDirectory
        guard let path = realpath(url.path, nil) else { return url }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path))
    }()
    private static let testCache: URL = {
        let folder = temporaryRoot.appendingPathComponent("bolearn-go-cache-" + UUID().uuidString)
        atexit { try? FileManager.default.removeItem(at: GoRunner.testCache) }
        return folder
    }()

    static func matches(_ output: String, expected: String) -> Bool {
        func normalize(_ value: String) -> String {
            var text = value.replacingOccurrences(of: "\r\n", with: "\n")
            if text.hasSuffix("\n") { text.removeLast() }
            return text
        }
        return normalize(output) == normalize(expected)
    }

    static func run(code: String, inputs: [String], workDirectory: URL? = nil) async throws -> [GoRunResult] {
        guard !inputs.isEmpty, inputs.count <= 20, code.utf8.count <= maxCode,
              inputs.allSatisfy({ $0.utf8.count <= maxInput }) else { throw ExerciseError("ex.error.size") }
        let work = Task.detached(priority: .userInitiated) { try runJob(code: code, inputs: inputs, workDirectory: workDirectory) }
        return try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
    }

    static func locateToolchain(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        let fm = FileManager.default
        var candidates = (environment["PATH"] ?? "").split(separator: ":").filter { $0.hasPrefix("/") }.map { String($0) + "/go" }
        if let root = environment["GOROOT"], root.hasPrefix("/") { candidates.insert(root + "/bin/go", at: 0) }
        candidates += ["/opt/homebrew/bin/go", "/usr/local/bin/go", "/usr/local/go/bin/go"]
        for candidate in candidates {
            guard fm.isExecutableFile(atPath: candidate), let path = realpath(candidate, nil) else { continue }
            let binary = URL(fileURLWithPath: String(cString: path))
            free(path)
            let root = binary.deletingLastPathComponent().deletingLastPathComponent()
            // A complete local SDK supplies compiler tools directly. Never execute arbitrary
            // version-manager shims just to discover their configuration.
            if fm.fileExists(atPath: root.appendingPathComponent("src/runtime").path),
               fm.fileExists(atPath: root.appendingPathComponent("pkg/tool").path) { return binary }
        }
        return nil
    }

    private static func runJob(code: String, inputs: [String], workDirectory: URL?) throws -> [GoRunResult] {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: "/usr/bin/sandbox-exec") else { throw ExerciseError("ex.error.sandbox") }
        guard let go = locateToolchain() else { throw ExerciseError("ex.error.goinstall") }
        let toolchain = go.deletingLastPathComponent().deletingLastPathComponent()
        let root: URL
        let cache: URL
        if let workDirectory {
            guard let path = realpath(workDirectory.path, nil) else { throw StoreError.unsafePath }
            root = URL(fileURLWithPath: String(cString: path)); free(path)
            cache = root.appendingPathComponent("go-build-cache")
            var info = stat()
            if lstat(cache.path, &info) == 0 {
                guard (info.st_mode & S_IFMT) == S_IFDIR else { throw StoreError.unsafePath }
            } else if errno != ENOENT { throw StoreError.unsafePath }
        } else {
            root = temporaryRoot
            cache = testCache
        }
        let job = root.appendingPathComponent("bolearn-go-" + UUID().uuidString)
        let temp = job.appendingPathComponent("tmp")
        let program = job.appendingPathComponent("exercise")
        let access: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try fm.createDirectory(at: temp, withIntermediateDirectories: true, attributes: access)
        defer { try? fm.removeItem(at: job) }
        try fm.createDirectory(at: cache, withIntermediateDirectories: true, attributes: access)
        try code.write(to: job.appendingPathComponent("main.go"), atomically: true, encoding: .utf8)
        let environment = ["PATH": go.deletingLastPathComponent().path, "GOROOT": toolchain.path,
                           "HOME": job.path, "TMPDIR": temp.path, "GOCACHE": cache.path, "GOTOOLCHAIN": "local",
                           "GOENV": "off", "GOPROXY": "off", "GOSUMDB": "off", "GO111MODULE": "off",
                           "CGO_ENABLED": "0", "GOMAXPROCS": "2", "GOMEMLIMIT": "256MiB", "GOTELEMETRY": "off"]
        func quote(_ path: String) -> String {
            "\"" + path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        // Explicit read grants let dyld load the OS runtime. The learner's home, network,
        // services and subprocess creation have no grant in the exercise profile.
        let base = """
        (version 1)
        (deny default)
        (allow file-read* (literal "/") (subpath "/usr/lib") (subpath "/System/Library")
              (subpath "/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld")
              (literal "/dev/null") (literal "/dev/random") (literal "/dev/urandom"))
        (allow sysctl-read)
        (allow signal (target self))
        """
        let buildProfile = base + """

        (allow process-fork)
        (allow process-exec (subpath \(quote(toolchain.path))))
        (allow file-read* (subpath \(quote(toolchain.path))) (subpath \(quote(job.path))) (subpath \(quote(cache.path))))
        (allow file-write* (subpath \(quote(job.path))) (subpath \(quote(cache.path))) (literal "/dev/null"))
        """
        let runProfile = base + """

        (allow process-exec (literal \(quote(program.path))))
        (allow file-read* (literal \(quote(program.path))) (literal \(quote(job.path))))
        """
        let build = try bounded(profile: buildProfile, executable: go.path,
                                arguments: ["build", "-p=2", "-trimpath", "-o", program.path, "main.go"],
                                input: "", job: job, environment: environment, timeout: 60)
        guard build.passed else { return Array(repeating: build, count: inputs.count) }
        var results: [GoRunResult] = []
        for input in inputs {
            try Task.checkCancellation()
            results.append(try bounded(profile: runProfile, executable: program.path, arguments: [],
                                       input: input, job: job,
                                       environment: ["GOMAXPROCS": "2", "GOMEMLIMIT": "128MiB"],
                                       timeout: 4))
        }
        return results
    }

    private static func bounded(profile: String, executable: String, arguments: [String], input: String,
                                job: URL, environment: [String: String], timeout: Double) throws -> GoRunResult {
        try Task.checkCancellation()
        let proc = Process()
        // Arguments are passed positionally. No submitted text is interpreted by the shell.
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", "ulimit -c 0; ulimit -t " + String(Int(timeout) + 1) +
                          "; ulimit -f 131072; ulimit -n 128; exec /usr/bin/sandbox-exec \"$@\"", "bolearn",
                          "-p", profile, executable] + arguments
        proc.currentDirectoryURL = job
        proc.environment = environment
        let inputURL = job.appendingPathComponent("stdin")
        try Data(input.utf8).write(to: inputURL)
        let inputHandle = try FileHandle(forReadingFrom: inputURL)
        defer { try? inputHandle.close() }
        proc.standardInput = inputHandle
        let out = Pipe(), err = Pipe()
        proc.standardOutput = out
        proc.standardError = err
        let handles = [out.fileHandleForReading, err.fileHandleForReading]
        for handle in handles { _ = fcntl(handle.fileDescriptor, F_SETFL, O_NONBLOCK) }
        defer { for handle in handles { try? handle.close() } }
        let start = ProcessInfo.processInfo.systemUptime
        try proc.run()
        try? out.fileHandleForWriting.close()
        try? err.fileHandleForWriting.close()
        let pid = proc.processIdentifier
        func stop() {
            if getpgid(pid) == pid { _ = kill(-pid, SIGKILL) }
            else if proc.isRunning { _ = kill(pid, SIGKILL) }
        }
        defer { if proc.isRunning { stop(); proc.waitUntilExit() } }
        var buffers = [Data(), Data()]
        var bytes = [UInt8](repeating: 0, count: 8192)
        var cutoff: String?
        repeat {
            try Task.checkCancellation()
            for (index, handle) in handles.enumerated() {
                while buffers[0].count + buffers[1].count < maxOutput {
                    let n = read(handle.fileDescriptor, &bytes, min(bytes.count, maxOutput - buffers[0].count - buffers[1].count))
                    if n <= 0 { break }
                    buffers[index].append(contentsOf: bytes.prefix(n))
                }
            }
            var usage = rusage_info_v2()
            let footprint = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            }
            if buffers[0].count + buffers[1].count >= maxOutput { cutoff = L("ex.error.output") }
            else if footprint == 0 && usage.ri_phys_footprint > 384 * 1024 * 1024 { cutoff = L("ex.error.memory") }
            else if ProcessInfo.processInfo.systemUptime - start >= timeout { cutoff = L("ex.error.timeout") }
            if cutoff != nil { stop(); break }
            guard proc.isRunning else {
                // The final write can race the process-termination observation.
                for (index, handle) in handles.enumerated() {
                    while buffers[0].count + buffers[1].count < maxOutput {
                        let n = read(handle.fileDescriptor, &bytes, min(bytes.count, maxOutput - buffers[0].count - buffers[1].count))
                        if n <= 0 { break }
                        buffers[index].append(contentsOf: bytes.prefix(n))
                    }
                }
                if buffers[0].count + buffers[1].count >= maxOutput { cutoff = L("ex.error.output") }
                break
            }
            Thread.sleep(forTimeInterval: 0.015)
        } while true
        proc.waitUntilExit()
        let diagnostic = String(decoding: buffers[1], as: UTF8.self)
        return GoRunResult(stdout: String(decoding: buffers[0], as: UTF8.self),
                           stderr: [diagnostic, cutoff ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"),
                           status: cutoff == nil ? proc.terminationStatus : -1,
                           seconds: ProcessInfo.processInfo.systemUptime - start)
    }
    #else
    static func matches(_ output: String, expected: String) -> Bool { false }
    static func run(code: String, inputs: [String], workDirectory: URL? = nil) async throws -> [GoRunResult] {
        throw ExerciseError("ex.error.questions")
    }
    #endif
}
