import Darwin
@preconcurrency import Foundation

/// Reads the signed-in account email and subscription tier (`plan_tier`) from
/// the local Antigravity CLI (`agy`) without touching credentials, tokens, or
/// user settings.
///
/// Strategy:
/// 1. Run `agy --no-server --settings <inline statusLine>` in a private 0700
///    empty directory under a PTY (with `open`/`xdg-open`/`BROWSER` stubbed out
///    so a passive probe can never launch browser sign-in). `agy` pipes a JSON
///    payload containing `email` and `plan_tier` to the temporary status-line
///    capture script as soon as initialization finishes (~4s).
/// 2. If the status-line probe fails or yields no email (for example on older
///    `agy` builds), fall back to `agy login --status` to recover the email.
enum AntigravityCLIIdentityProbe {
    static let defaultStatusLineTimeout: TimeInterval = 12
    static let defaultLoginStatusTimeout: TimeInterval = 8
    /// Once `email` arrives in the status-line payload, wait up to this long
    /// for `plan_tier` to follow (it typically arrives 1-2 seconds later).
    static let defaultPlanWaitAfterEmail: TimeInterval = 4.0

    static func resolveBinary(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory(),
        fileManager: FileManager = .default
    ) -> URL? {
        if let override = environment["ANTIGRAVITY_CLI_PATH"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty,
           fileManager.isExecutableFile(atPath: override)
        {
            return URL(fileURLWithPath: override)
        }
        var searchPaths = (environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
            .filter { !$0.isEmpty }
        searchPaths.append(contentsOf: [
            "\(homeDirectory)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
        ])
        var seen = Set<String>()
        for directory in searchPaths where seen.insert(directory).inserted {
            let candidate = URL(fileURLWithPath: directory, isDirectory: true)
                .appendingPathComponent("agy")
            if fileManager.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    static func probe(
        environment: [String: String],
        binaryOverride: URL? = nil,
        statusLineTimeout: TimeInterval = defaultStatusLineTimeout,
        loginStatusTimeout: TimeInterval = defaultLoginStatusTimeout,
        planWaitAfterEmail: TimeInterval = defaultPlanWaitAfterEmail
    ) async -> AntigravityCLIAccountStatus? {
        guard let binary = binaryOverride ?? resolveBinary(environment: environment) else {
            return nil
        }
        let statusLine = await runBlocking {
            probeStatusLineSync(
                binary: binary,
                baseEnvironment: environment,
                timeout: statusLineTimeout,
                planWaitAfterEmail: planWaitAfterEmail)
        }
        if let statusLine = statusLine, statusLine.isComplete {
            return statusLine
        }
        let loginFallback = await runBlocking {
            probeLoginStatusSync(
                binary: binary,
                baseEnvironment: environment,
                timeout: loginStatusTimeout)
        }
        return AntigravityCLIAccountStatus.merged(primary: statusLine, fallback: loginFallback)
    }

    private static func runBlocking<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: work())
            }
        }
    }

    private static func preparePrivateProbeDirectory() -> URL? {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("aiusagebar-agy-identity-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            for command in ["open", "xdg-open"] {
                let stubURL = directory.appendingPathComponent(command)
                guard fileManager.createFile(
                    atPath: stubURL.path,
                    contents: Data("#!/bin/sh\nexit 1\n".utf8),
                    attributes: [.posixPermissions: 0o700])
                else {
                    try? fileManager.removeItem(at: directory)
                    return nil
                }
            }
            return directory
        } catch {
            try? fileManager.removeItem(at: directory)
            return nil
        }
    }

    private static func probeEnvironment(
        base: [String: String],
        stubDirectory: URL,
        term: String
    ) -> [String: String] {
        var env = base
        env.removeValue(forKey: "ANTIGRAVITY_OAUTH_CREDENTIALS_JSON")
        env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        let currentPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = "\(stubDirectory.path):\(currentPath)"
        env["BROWSER"] = stubDirectory.appendingPathComponent("open").path
        env["TERM"] = term
        return env
    }

    private static func probeStatusLineSync(
        binary: URL,
        baseEnvironment: [String: String],
        timeout: TimeInterval,
        planWaitAfterEmail: TimeInterval
    ) -> AntigravityCLIAccountStatus? {
        let fileManager = FileManager.default
        guard let directory = preparePrivateProbeDirectory() else { return nil }
        defer { try? fileManager.removeItem(at: directory) }

        let outputURL = directory.appendingPathComponent("statusline.json")
        let hookURL = directory.appendingPathComponent("statusline-capture.sh")
        let hookBody = """
        #!/bin/sh
        [ -n "$AIUSAGEBAR_STATUSLINE_OUT" ] || exit 0
        tmp="${AIUSAGEBAR_STATUSLINE_OUT}.tmp.$$"
        cat > "$tmp" && mv -f "$tmp" "$AIUSAGEBAR_STATUSLINE_OUT"
        """
        guard fileManager.createFile(
            atPath: hookURL.path,
            contents: Data(hookBody.utf8),
            attributes: [.posixPermissions: 0o700])
        else { return nil }

        let settingsObject: [String: Any] = [
            "statusLine": [
                "type": "command",
                "command": hookURL.path,
                "enabled": true,
            ],
        ]
        guard let settingsData = try? JSONSerialization.data(withJSONObject: settingsObject),
              let settingsJSON = String(data: settingsData, encoding: .utf8)
        else { return nil }

        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        var size = winsize(ws_row: 24, ws_col: 140, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&masterFD, &slaveFD, nil, nil, &size) == 0 else { return nil }

        let slaveHandle = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: true)
        var environment = probeEnvironment(base: baseEnvironment, stubDirectory: directory, term: "xterm-256color")
        environment["AIUSAGEBAR_STATUSLINE_OUT"] = outputURL.path
        environment.removeValue(forKey: "NO_COLOR")

        let process = Process()
        process.executableURL = binary
        process.arguments = ["--no-server", "--settings", settingsJSON]
        process.environment = environment
        process.currentDirectoryURL = directory
        process.standardInput = slaveHandle
        process.standardOutput = slaveHandle
        process.standardError = slaveHandle

        do {
            try process.run()
        } catch {
            try? slaveHandle.close()
            _ = close(masterFD)
            return nil
        }
        try? slaveHandle.close()

        let drainer = PTYDrainer(masterFD: masterFD)
        drainer.start()

        let deadline = Date().addingTimeInterval(max(1, timeout))
        var bestStatus: AntigravityCLIAccountStatus?
        var emailFirstSeenAt: Date?

        while Date() < deadline {
            if let data = try? Data(contentsOf: outputURL), !data.isEmpty,
               let parsed = AntigravityCLIAccountStatus.parseStatusLinePayload(data)
            {
                bestStatus = AntigravityCLIAccountStatus.merged(primary: parsed.status, fallback: bestStatus)
                if let best = bestStatus, best.isComplete {
                    break
                }
                if bestStatus?.email != nil, emailFirstSeenAt == nil {
                    emailFirstSeenAt = Date()
                }
                if let seenAt = emailFirstSeenAt {
                    let state = parsed.agentState?.lowercased() ?? ""
                    let readyWithoutTier = !state.isEmpty && state != "authenticating" && state != "initializing"
                    if readyWithoutTier || Date().timeIntervalSince(seenAt) >= planWaitAfterEmail {
                        break
                    }
                }
            }
            if !process.isRunning { break }
            Thread.sleep(forTimeInterval: 0.12)
        }

        if process.isRunning {
            terminateAndWait(process, grace: 1.5)
        }
        drainer.stopAndClose()

        // One final read in case the hook wrote right before shutdown.
        if let data = try? Data(contentsOf: outputURL), !data.isEmpty,
           let parsed = AntigravityCLIAccountStatus.parseStatusLinePayload(data)
        {
            bestStatus = AntigravityCLIAccountStatus.merged(primary: parsed.status, fallback: bestStatus)
        }
        return bestStatus
    }

    private static func probeLoginStatusSync(
        binary: URL,
        baseEnvironment: [String: String],
        timeout: TimeInterval
    ) -> AntigravityCLIAccountStatus? {
        let fileManager = FileManager.default
        guard let directory = preparePrivateProbeDirectory() else { return nil }
        defer { try? fileManager.removeItem(at: directory) }

        let stdoutURL = directory.appendingPathComponent("stdout")
        guard fileManager.createFile(atPath: stdoutURL.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let stdoutHandle = try? FileHandle(forWritingTo: stdoutURL)
        else { return nil }

        let process = Process()
        process.executableURL = binary
        process.arguments = ["login", "--status"]
        process.environment = probeEnvironment(base: baseEnvironment, stubDirectory: directory, term: "dumb")
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdoutHandle
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            try? stdoutHandle.close()
            return nil
        }

        let deadline = Date().addingTimeInterval(max(1, timeout))
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            terminateAndWait(process, grace: 1.0)
            try? stdoutHandle.close()
            return nil
        }
        try? stdoutHandle.close()
        guard process.terminationStatus == 0,
              let data = try? Data(contentsOf: stdoutURL)
        else { return nil }
        let output = String(decoding: data, as: UTF8.self)
        return AntigravityCLIAccountStatus.fromLoginStatus(output)
    }

    private static func terminateAndWait(_ process: Process, grace: TimeInterval) {
        let root = process.processIdentifier
        guard root > 0 else { return }
        let descendants = ProcessTree.descendants(of: root)
        for pid in [root] + descendants where pid > 0 {
            _ = kill(pid, SIGTERM)
        }
        let deadline = Date().addingTimeInterval(grace)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        // Children can outlive the main process: one that ignored the request goes too.
        for pid in Set(descendants + ProcessTree.descendants(of: root)) where pid > 0 {
            _ = kill(pid, SIGKILL)
        }
        if process.isRunning {
            _ = kill(root, SIGKILL)
            let killDeadline = Date().addingTimeInterval(1.0)
            while process.isRunning && Date() < killDeadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
    }
}

/// Continuously drains a PTY master descriptor so a TUI subprocess never blocks
/// on a full kernel buffer, and shuts down cleanly without closing twice.
private final class PTYDrainer: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var stopRequested = false
    private let finished = DispatchGroup()

    init(masterFD: Int32) {
        self.fd = masterFD
    }

    func start() {
        finished.enter()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            defer { self.finished.leave() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while !self.shouldStop {
                var pfd = pollfd(fd: self.fd, events: Int16(POLLIN), revents: 0)
                let ready = poll(&pfd, 1, 100)
                if ready < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if ready == 0 { continue }
                if (pfd.revents & Int16(POLLIN)) != 0 {
                    let count = read(self.fd, &buffer, buffer.count)
                    if count <= 0 { break }
                } else if (pfd.revents & Int16(POLLHUP | POLLERR | POLLNVAL)) != 0 {
                    break
                }
            }
        }
    }

    func stopAndClose() {
        lock.lock()
        stopRequested = true
        lock.unlock()
        _ = finished.wait(timeout: .now() + 1.0)
        _ = close(fd)
    }

    private var shouldStop: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopRequested
    }
}
