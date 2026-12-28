import Darwin
import Foundation

enum StoreError: String, LocalizedError {
    case unopened = "store.unopened"
    case unsafePath = "store.unsafePath"
    case gitPrivacy = "store.gitPrivacy"
    case unsupportedVersion = "store.unsupportedVersion"
    case malformedData = "store.malformedData"
    case changedElsewhere = "store.changedElsewhere"
    case invalidOutline = "store.invalidOutline"
    case missingLesson = "store.missingLesson"
    case busy = "store.busy"
    case materialTasksPending = "tasks.workspaceBusy"

    var errorDescription: String? { L(rawValue) }
}

enum LibraryJSON {
    static func encode<T: Encodable>(_ value: T, pretty: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var scalar = encoder.singleValueContainer()
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            try scalar.encode(formatter.string(from: date))
        }
        return try encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let scalar = try decoder.singleValueContainer()
            let string = try scalar.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: string) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            guard let date = formatter.date(from: string) else { throw StoreError.malformedData }
            return date
        }
        do { return try decoder.decode(type, from: data) }
        catch is DecodingError { throw StoreError.malformedData }
    }
}

/// The root is canonical and every descendant is checked before reads, writes, and copies.
struct LibraryFiles {
    let root: URL
    private let manager = FileManager.default

    init(repository: URL) throws {
        let directory = repository.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard directory.isFileURL, manager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { throw StoreError.unsafePath }
        #if !APP_STORE
        try Self.checkGitPrivacy(at: directory)
        #endif
        root = directory.appendingPathComponent("learning-data", isDirectory: true)
        try Self.rejectSymbolicLink(root)
        if manager.fileExists(atPath: root.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else { throw StoreError.unsafePath }
        } else {
            try manager.createDirectory(at: root, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        }
    }

    #if !APP_STORE
    private static func checkGitPrivacy(at directory: URL) throws {
        // Look for .git rather than treating a broken Git command as proof that the folder is safe.
        var ancestor = directory
        while !FileManager.default.fileExists(atPath: ancestor.appendingPathComponent(".git").path) {
            let parent = ancestor.deletingLastPathComponent()
            if parent.path == ancestor.path || parent.path == "/" { return }
            ancestor = parent
        }
        let ignored = try git(["check-ignore", "--quiet", "--", "learning-data/"], at: directory)
        let tracked = try git(["ls-files", "--error-unmatch", "--", "learning-data"], at: directory)
        guard ignored == 0, tracked == 1 else { throw StoreError.gitPrivacy }
    }

    private static func git(_ arguments: [String], at directory: URL) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", directory.path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    #endif

    private static func rejectSymbolicLink(_ url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) == 0 {
            guard (info.st_mode & S_IFMT) != S_IFLNK else { throw StoreError.unsafePath }
        } else if errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    func url(_ path: String) throws -> URL {
        let parts = path.components(separatedBy: "/")
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0") })
        else { throw StoreError.unsafePath }
        var result = root
        try Self.rejectSymbolicLink(result)
        for part in parts {
            result.appendPathComponent(part)
            try Self.rejectSymbolicLink(result)
        }
        return result
    }

    func withLock<T>(_ work: () throws -> T) throws -> T {
        let lock = try url(".writer.lock")
        let descriptor = Darwin.open(lock.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw StoreError.unsafePath }
        defer { Darwin.close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { throw StoreError.busy }
        defer { flock(descriptor, LOCK_UN) }
        return try work()
    }

    func read(_ path: String) throws -> Data? {
        let file = try url(path)
        guard manager.fileExists(atPath: file.path) else { return nil }
        return try Data(contentsOf: file)
    }

    func write(_ data: Data, to path: String) throws {
        let file = try url(path)
        try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        try data.write(to: file, options: .atomic)
    }

    func names(in path: String?) throws -> [String] {
        let directory = try path.map(url) ?? root
        guard manager.fileExists(atPath: directory.path) else { return [] }
        return try manager.contentsOfDirectory(atPath: directory.path).sorted()
    }

    func remove(_ path: String) throws {
        try manager.removeItem(at: url(path))
    }

    func move(_ from: String, to: String) throws {
        try manager.moveItem(at: url(from), to: url(to))
    }

    func copyTree(_ from: String, to: String) throws {
        let source = try url(from)
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: source.path, isDirectory: &isDirectory) else { return }
        if isDirectory.boolValue {
            try manager.createDirectory(at: url(to), withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            for name in try names(in: from) {
                try copyTree(from + "/" + name, to: to + "/" + name)
            }
        } else {
            try write(Data(contentsOf: source), to: to)
        }
    }
}
