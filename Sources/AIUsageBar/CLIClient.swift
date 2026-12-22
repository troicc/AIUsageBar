import Darwin
@preconcurrency import Foundation

actor CLIClient {
    enum ClientError: LocalizedError {
        case helperMissing
        case launchFailed(String)
        case commandFailed(Int32, String)
        case invalidJSON(String)
        case configurationRejected(String)
        case rollbackFailed(operation: String, rollback: String)

        var errorDescription: String? {
            switch self {
            case .helperMissing:
                return L("The bundled usage engine is missing.")
            case let .launchFailed(message):
                return L("Could not launch the usage engine: %@", message)
            case let .commandFailed(code, message):
                return L("The usage engine exited with code %d: %@", Int(code), message)
            case let .invalidJSON(message):
                return L("The usage engine returned invalid JSON: %@", message)
            case let .configurationRejected(message):
                return L("Configuration was not applied; the previous configuration was restored: %@", message)
            case let .rollbackFailed(operation, rollback):
                return L("Configuration update failed (%@) and the previous configuration could not be restored (%@).", operation, rollback)
            }
        }
    }

    static let engineExecutableName = "AIUsageEngine"

    private let executableURL: URL
    private let configStore: ProviderConfigStore
    /// `claude auth status` spawns a Node process, so refreshes close together
    /// share the answer. Not for longer: until it is asked again, the readings
    /// of an account just signed in to are filed under the one before.
    private var claudeIdentityCache: (fetchedAt: Date, stdout: String)?
    private static let claudeIdentityTTL: TimeInterval = 60
    /// `agy` status-line / login status identity probe cache.
    private var antigravityIdentityCache: (fetchedAt: Date, status: AntigravityCLIAccountStatus?)?
    private static let antigravityIdentityCompleteTTL: TimeInterval = 30 * 60
    private static let antigravityIdentityPartialTTL: TimeInterval = 5 * 60
    private static let antigravityIdentityFailureTTL: TimeInterval = 2 * 60

    init(
        bundle: Bundle = .main,
        configStore: ProviderConfigStore = ProviderConfigStore()
    ) {
        self.configStore = configStore
        if let bundled = bundle.url(forAuxiliaryExecutable: Self.engineExecutableName) {
            self.executableURL = bundled
        } else {
            self.executableURL = bundle.bundleURL
                .appendingPathComponent("Contents/Helpers/\(Self.engineExecutableName)")
        }
    }

    /// Fetches the providers enabled in the app's provider config file.
    /// Do not pass `--provider all` here: that forces unconfigured providers to launch and
    /// diverges from the menu-bar app's normal behavior.
    func fetchEnabled(status: Bool = true) async throws -> [ProviderSnapshot] {
        var arguments = ["--format", "json", "--json-only"]
        if status { arguments.append("--status") }
        let result = try await run(
            arguments: arguments,
            timeout: 120,
            acceptNonZero: true,
            includeLiveUsage: true)
        guard !result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ClientError.commandFailed(result.status, result.stderr)
        }
        do {
            let snapshots = try Self.decodeSnapshots(result.stdout)
            // Only enrich single local CLI accounts, never OAuth/browser or multiple accounts.
            let needsClaudeIdentity = snapshots.filter({ $0.provider == "claude" }).count == 1 &&
                snapshots.contains(where: { $0.provider == "claude" && $0.source == "claude" && $0.error == nil })
            let needsAntigravityIdentity = Self.shouldEnrichAntigravityIdentity(snapshots)
            async let claudeIdentity = needsClaudeIdentity ? claudeIdentityJSON() : nil
            async let antigravityIdentity = needsAntigravityIdentity ? antigravityIdentityStatus() : nil
            var enriched = snapshots
            if let identity = await claudeIdentity {
                enriched = ClaudeCLIAccountStatus.enrich(enriched, json: identity)
            }
            if let status = await antigravityIdentity {
                enriched = AntigravityCLIAccountStatus.enrich(enriched, status: status)
            }
            return enriched
        } catch {
            if result.status != 0 {
                throw ClientError.commandFailed(result.status, result.stderr.isEmpty ? result.stdout : result.stderr)
            }
            throw error
        }
    }

    private func claudeIdentityJSON(now: Date = Date()) async -> String? {
        if let cached = claudeIdentityCache, now.timeIntervalSince(cached.fetchedAt) < Self.claudeIdentityTTL {
            return cached.stdout
        }
        guard let result = try? await run(arguments: ["claude", "auth", "status", "--json"],
            timeout: 10, executableOverride: URL(fileURLWithPath: "/usr/bin/env"))
        else { return nil }
        claudeIdentityCache = (now, result.stdout)
        return result.stdout
    }

    private static func shouldEnrichAntigravityIdentity(_ snapshots: [ProviderSnapshot]) -> Bool {
        let antigravity = snapshots.filter { $0.provider == "antigravity" }
        guard antigravity.count == 1,
              let snapshot = antigravity.first,
              snapshot.error == nil,
              snapshot.usage != nil
        else { return false }
        let lowerSource = snapshot.source?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        guard !lowerSource.contains("oauth"), !lowerSource.contains("admin") else { return false }
        return snapshot.accountDisplayName == nil || snapshot.planDisplayName == nil
    }

    private func antigravityIdentityStatus(now: Date = Date()) async -> AntigravityCLIAccountStatus? {
        if let cached = antigravityIdentityCache {
            let ttl: TimeInterval
            if let status = cached.status {
                ttl = status.isComplete ? Self.antigravityIdentityCompleteTTL : Self.antigravityIdentityPartialTTL
            } else {
                ttl = Self.antigravityIdentityFailureTTL
            }
            if now.timeIntervalSince(cached.fetchedAt) < ttl {
                return cached.status
            }
        }
        let status = await AntigravityCLIIdentityProbe.probe(environment: Self.loginEnvironment())
        antigravityIdentityCache = (Date(), status)
        return status
    }

    /// Returns provider-specific usage/cost JSON for the graphical dashboard.
    /// Some providers expose their history in the usage payload, while local
    /// Codex/Claude scans expose it through `cost`; both are accepted here.
    func dashboardSupplementJSON(provider: String) async -> String? {
        if provider == "antigravity" {
            let environment = Self.loginEnvironment()
            let homes = configStore.antigravityAdditionalProfileHomes()
            return AntigravityLocalUsage.supplementJSON(
                environment: environment,
                additionalProfileHomes: homes)
        }
        // The enabled-provider fetch already supplies the complete raw usage JSON.
        // Only Codex and Claude require the separate local cost-history payload.
        // Combining another usage payload with cost JSON made generic field
        // discovery select daily totals as if they were 30-day aggregates.
        guard provider == "codex" || provider == "claude" else { return nil }
        guard let result = try? await run(
            arguments: ["cost", "--provider", provider, "--format", "json", "--pretty"],
            timeout: 180,
            acceptNonZero: true)
        else { return nil }
        let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let data = text.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data)) != nil
        else { return nil }
        return text
    }

    func listProviders() async throws -> [ProviderDescriptor] {
        // Prefer the current machine-readable command, then retain a text fallback for
        // older upstream tags so the shell can follow the engine without a lockstep UI patch.
        if let result = try? await run(
            arguments: ["config", "providers", "--json"],
            timeout: 30),
           let descriptors = Self.decodeProviderDescriptors(result.stdout),
           !descriptors.isEmpty
        {
            return descriptors
        }
        let result = try await run(arguments: ["config", "providers"], timeout: 30)
        if let descriptors = Self.decodeProviderDescriptors(result.stdout), !descriptors.isEmpty {
            return descriptors
        }
        let parsed = Self.parseProviderText(result.stdout)
        if !parsed.isEmpty { return parsed }
        throw ClientError.invalidJSON("Could not parse `config providers` output")
    }

    func setProvider(_ id: String, enabled: Bool) async throws {
        _ = try await run(arguments: ["config", enabled ? "enable" : "disable", "--provider", id], timeout: 30)
    }

    func saveCredential(
        _ input: ProviderCredentialInput,
        provider: String,
        profile: ProviderAuthenticationProfile
    ) async throws -> CredentialSaveReceipt {
        let backup = try configStore.makeBackup()
        do {
            let receipt = try configStore.save(
                providerID: provider,
                profile: profile,
                input: input)
            _ = try await run(
                arguments: ["config", "validate", "--format", "json", "--pretty"],
                timeout: 30)
            _ = try await probeProvider(provider, profile: profile)
            return receipt
        } catch {
            do {
                try configStore.restore(backup)
            } catch let rollbackError {
                NSLog("Provider configuration rollback failed for %@", provider)
                throw ClientError.rollbackFailed(
                    operation: error.localizedDescription,
                    rollback: rollbackError.localizedDescription)
            }
            NSLog("Provider configuration update rejected for %@; restored previous configuration", provider)
            throw ClientError.configurationRejected(error.localizedDescription)
        }
    }

    func configuredAccounts(provider: String) throws -> [ConfiguredProviderAccount] {
        try configStore.configuredTokenAccounts(providerID: provider)
    }

    func activateConfiguredAccount(
        provider: String,
        accountID: String,
        profile: ProviderAuthenticationProfile
    ) async throws {
        let backup = try configStore.makeBackup()
        do {
            try configStore.activateTokenAccount(providerID: provider, accountID: accountID)
            _ = try await run(
                arguments: ["config", "validate", "--format", "json", "--pretty"],
                timeout: 30)
            _ = try await probeProvider(provider, profile: profile)
        } catch {
            do { try configStore.restore(backup) }
            catch let rollbackError {
                throw ClientError.rollbackFailed(
                    operation: error.localizedDescription,
                    rollback: rollbackError.localizedDescription)
            }
            throw ClientError.configurationRejected(error.localizedDescription)
        }
    }

    func removeConfiguredAccount(provider: String, accountID: String) async throws {
        let backup = try configStore.makeBackup()
        do {
            try configStore.removeTokenAccount(providerID: provider, accountID: accountID)
            _ = try await run(
                arguments: ["config", "validate", "--format", "json", "--pretty"],
                timeout: 30)
        } catch {
            do { try configStore.restore(backup) }
            catch let rollbackError {
                throw ClientError.rollbackFailed(
                    operation: error.localizedDescription,
                    rollback: rollbackError.localizedDescription)
            }
            throw ClientError.configurationRejected(error.localizedDescription)
        }
    }

    func probeProvider(
        _ provider: String,
        profile: ProviderAuthenticationProfile
    ) async throws -> String {
        var arguments = ["--no-color", "--provider", provider]
        if let source = profile.probeSource {
            arguments += ["--source", source]
        }
        let result = try await run(arguments: arguments, timeout: 90)
        let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? L("Provider verification completed successfully.") : text
    }

    func configFileURL() throws -> URL {
        try configStore.ensureConfigFile()
    }

    func refreshBrowserSession(provider: String) async throws -> String {
        let result = try await run(
            arguments: ["cookie", "refresh", "--provider", provider, "--allow-keychain-prompt"],
            timeout: 120)
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func clearBrowserSession(provider: String) async throws -> String {
        let result = try await run(
            arguments: ["cache", "clear", "--cookies", "--provider", provider],
            timeout: 30)
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func validateConfig() async throws -> String {
        try await run(arguments: ["config", "validate", "--format", "json", "--pretty"], timeout: 30).stdout
    }

    func version() async throws -> String {
        try await run(arguments: ["--version"], timeout: 15).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func run(
        arguments: [String],
        timeout: TimeInterval,
        acceptNonZero: Bool = false,
        includeLiveUsage: Bool = false,
        executableOverride: URL? = nil
    ) async throws -> CommandResult {
        let executableURL = executableOverride ?? self.executableURL
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw ClientError.helperMissing
        }

        let processBox = RunningProcess()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments
                var environment = Self.loginEnvironment()
                if executableOverride == nil, let configURL = try? configStore.resolvedConfigURL() {
                    environment[ProviderConfigStore.engineConfigEnvironmentKey] = configURL.path
                }
                if includeLiveUsage {
                    environment["AIUSAGEBAR_INCLUDE_LIVE_USAGE"] = "1"
                    // Engines bundled before the rename read the old variable name.
                    environment[LegacyMigration.liveUsageEnvironmentKey] = "1"
                }
                process.environment = environment

                // Use temporary files rather than pipes. Querying many enabled providers can
                // produce more output than a pipe buffer, which would deadlock if the parent
                // waited for process termination before draining stdout/stderr.
                let temporaryDirectory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("AIUsageBar-\(UUID().uuidString)", isDirectory: true)
                let stdoutURL = temporaryDirectory.appendingPathComponent("stdout")
                let stderrURL = temporaryDirectory.appendingPathComponent("stderr")
                do {
                    try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
                    _ = FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
                    _ = FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
                } catch {
                    continuation.resume(throwing: ClientError.launchFailed(error.localizedDescription))
                    return
                }

                let outputHandle: FileHandle
                let errorHandle: FileHandle
                do {
                    outputHandle = try FileHandle(forWritingTo: stdoutURL)
                    errorHandle = try FileHandle(forWritingTo: stderrURL)
                } catch {
                    try? FileManager.default.removeItem(at: temporaryDirectory)
                    continuation.resume(throwing: ClientError.launchFailed(error.localizedDescription))
                    return
                }
                process.standardOutput = outputHandle
                process.standardError = errorHandle

                let completionGate = CompletionGate()
                let finish: @Sendable (Result<CommandResult, Error>) -> Void = { result in
                    guard completionGate.claim() else { return }
                    continuation.resume(with: result)
                }
                processBox.onCancel = {
                    finish(.failure(CancellationError()))
                    ProcessTree.terminate(process)
                }

                process.terminationHandler = { process in
                    try? outputHandle.close()
                    try? errorHandle.close()
                    let stdoutData = (try? Data(contentsOf: stdoutURL)) ?? Data()
                    let stderrData = (try? Data(contentsOf: stderrURL)) ?? Data()
                    try? FileManager.default.removeItem(at: temporaryDirectory)
                    let stdout = String(decoding: stdoutData, as: UTF8.self)
                    let stderr = String(decoding: stderrData, as: UTF8.self)
                    let result = CommandResult(stdout: stdout, stderr: stderr, status: process.terminationStatus)
                    if process.terminationStatus == 0 || acceptNonZero {
                        finish(.success(result))
                    } else {
                        finish(.failure(ClientError.commandFailed(
                            process.terminationStatus,
                            stderr.isEmpty ? stdout : stderr)))
                    }
                }

                do {
                    try process.run()
                } catch {
                    try? outputHandle.close()
                    try? errorHandle.close()
                    try? FileManager.default.removeItem(at: temporaryDirectory)
                    finish(.failure(ClientError.launchFailed(error.localizedDescription)))
                    return
                }
                processBox.started()

                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    guard completionGate.isPending else { return }
                    finish(.failure(ClientError.commandFailed(124, L("Timed out after %d seconds", Int(timeout)))))
                    // The termination handler still runs once the process exits
                    // and removes the temporary output files.
                    ProcessTree.terminate(process)
                }
            }
        }, onCancel: {
            processBox.cancel()
        })
    }

    static func decodeSnapshots(_ json: String) throws -> [ProviderSnapshot] {
        let data = Data(json.utf8)
        do {
            let root = try JSONSerialization.jsonObject(with: data)
            if let rows = root as? [[String: Any]] {
                return try rows.map { row in
                    let itemData = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
                    let decoded = try JSONCoding.decoder.decode(ProviderSnapshot.self, from: itemData)
                    return attachingRawJSON(decoded, source: String(decoding: itemData, as: UTF8.self))
                }
            }
            if let row = root as? [String: Any] {
                for key in ["providers", "results", "usage", "snapshots"] {
                    if let nested = row[key] as? [[String: Any]] {
                        return try nested.map { item in
                            let itemData = try JSONSerialization.data(withJSONObject: item, options: [.sortedKeys])
                            let decoded = try JSONCoding.decoder.decode(ProviderSnapshot.self, from: itemData)
                            return attachingRawJSON(decoded, source: String(decoding: itemData, as: UTF8.self))
                        }
                    }
                }
                let decoded = try JSONCoding.decoder.decode(ProviderSnapshot.self, from: data)
                return [attachingRawJSON(decoded, source: json)]
            }
            throw ClientError.invalidJSON("Unsupported root shape")
        } catch let error as ClientError {
            throw error
        } catch {
            throw ClientError.invalidJSON(error.localizedDescription)
        }
    }

    private static func attachingRawJSON(_ snapshot: ProviderSnapshot, source: String) -> ProviderSnapshot {
        ProviderSnapshot(
            provider: snapshot.provider,
            version: snapshot.version,
            source: snapshot.source,
            status: snapshot.status,
            usage: snapshot.usage,
            credits: snapshot.credits,
            account: snapshot.account,
            plan: snapshot.plan,
            error: snapshot.error,
            rawJSON: source)
    }

    private static func decodeProviderDescriptors(_ json: String) -> [ProviderDescriptor]? {
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let rows: [[String: Any]]
        if let array = root as? [[String: Any]] {
            rows = array
        } else if let dictionary = root as? [String: Any], let array = dictionary["providers"] as? [[String: Any]] {
            rows = array
        } else {
            return nil
        }
        return rows.compactMap { row in
            guard let id = (row["id"] ?? row["provider"]) as? String else { return nil }
            let name = (row["name"] as? String) ?? ProviderCatalog.displayName(for: id)
            let enabled = (row["enabled"] as? Bool) ?? false
            return ProviderDescriptor(id: id, name: name, enabled: enabled)
        }
    }

    private static func parseProviderText(_ text: String) -> [ProviderDescriptor] {
        text.split(separator: "\n").compactMap { line in
            var value = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, !value.lowercased().hasPrefix("provider") else { return nil }

            let lower = value.lowercased()
            let enabled = lower.contains("enabled") || value.hasPrefix("[x]") || value.hasPrefix("✓") || value.hasPrefix("●")
            for marker in ["[x]", "[ ]", "✓", "○", "●", "enabled", "disabled"] {
                value = value.replacingOccurrences(of: marker, with: "", options: [.caseInsensitive])
            }
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)

            // Upstream commonly prints the stable ID first. Ignore punctuation around it.
            guard let token = value.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == ":" }).first else { return nil }
            let id = String(token).trimmingCharacters(in: CharacterSet(charactersIn: "-–—:|"))
            guard !id.isEmpty, id.range(of: "^[a-z0-9][a-z0-9_-]*$", options: .regularExpression) != nil else { return nil }
            return ProviderDescriptor(id: id, name: ProviderCatalog.displayName(for: id), enabled: enabled)
        }
    }

    private static func loginEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let commonPaths = [
            "/opt/homebrew/bin", "/usr/local/bin", "\(NSHomeDirectory())/.local/bin",
            "\(NSHomeDirectory())/.npm-global/bin", "\(NSHomeDirectory())/.volta/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin"
        ]
        let currentPath = environment["PATH"] ?? ""
        environment["PATH"] = (commonPaths + [currentPath]).joined(separator: ":")
        environment["TERM"] = "dumb"
        environment["NO_COLOR"] = "1"
        SystemProxyEnvironment.apply(to: &environment)
        return environment
    }
}

/// Lets task cancellation reach a process that may not have started yet.
private final class RunningProcess: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var isRunning = false
    private var cancelHandler: (() -> Void)?

    var onCancel: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return cancelHandler }
        set { lock.lock(); cancelHandler = newValue; lock.unlock() }
    }

    func started() {
        lock.lock()
        isRunning = true
        let cancelNow = cancelled
        let handler = cancelHandler
        lock.unlock()
        if cancelNow { handler?() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let handler = isRunning ? cancelHandler : nil
        lock.unlock()
        handler?()
    }
}

/// Stops a helper and everything it spawned. Provider probes start `node`,
/// `claude` and similar children that survive a plain SIGTERM to the parent.
enum ProcessTree {
    static func terminate(_ process: Process, grace: TimeInterval = 3) {
        let root = process.processIdentifier
        guard root > 0 else { return }
        let initial = descendants(of: root)
        signal([root] + initial, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + grace) {
            // Re-scan: children may have forked while shutting down.
            let remaining = Array(Set(initial + descendants(of: root)))
            signal(remaining, SIGKILL)
            if process.isRunning { kill(root, SIGKILL) }
        }
    }

    private static func signal(_ pids: [pid_t], _ signal: Int32) {
        for pid in pids where pid > 0 { kill(pid, signal) }
    }

    static func descendants(of root: pid_t) -> [pid_t] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var processes = [kinfo_proc](
            repeating: kinfo_proc(),
            count: size / MemoryLayout<kinfo_proc>.stride + 16)
        size = processes.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 3, &processes, &size, nil, 0) == 0 else { return [] }
        var childrenByParent: [pid_t: [pid_t]] = [:]
        for entry in processes.prefix(size / MemoryLayout<kinfo_proc>.stride) {
            childrenByParent[entry.kp_eproc.e_ppid, default: []].append(entry.kp_proc.p_pid)
        }
        var result: [pid_t] = []
        var seen: Set<pid_t> = [root]
        var queue = [root]
        while let next = queue.popLast() {
            for child in childrenByParent[next] ?? [] where seen.insert(child).inserted {
                result.append(child)
                queue.append(child)
            }
        }
        return result
    }
}

private final class CompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    var isPending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !completed
    }

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !completed else { return false }
        completed = true
        return true
    }
}

private struct CommandResult {
    let stdout: String
    let stderr: String
    let status: Int32
}
