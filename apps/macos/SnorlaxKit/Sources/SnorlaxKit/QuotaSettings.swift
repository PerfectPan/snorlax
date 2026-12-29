import Foundation

/// Manages quota provider settings through the collector CLI.
/// API keys are passed exclusively over `stdin` and cleared from memory on save, error, and window close.
@MainActor
public final class QuotaSettingsModel: ObservableObject {
    @Published public private(set) var targets: [QuotaTarget] = []
    @Published public private(set) var loaded = false
    @Published public private(set) var loading = false
    @Published public private(set) var loadError: String?
    @Published public var selectedProvider: QuotaProvider = .zhipu
    @Published public var selectedRegion: Region = .cn
    @Published public var slotDraft = "default"
    @Published public var labelDraft = ""
    @Published public var apiKeyDraft = ""
    @Published public private(set) var running = false
    @Published public private(set) var notice: String?

    public var onDidMutate: (() -> Void)?

    private let client: CollectorClient

    public init(client: CollectorClient) {
        self.client = client
    }

    public var canSaveApiKey: Bool {
        loaded
            && !loading
            && !running
            && (selectedProvider == .zhipu || selectedProvider == .deepseek)
            && !slotDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func errorText(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func mutate(_ args: [String], stdin: Data? = nil) async -> Bool {
        do {
            let result = try await client.run(args, stdin: stdin, as: QuotaResult.self)
            targets = result.targets
            loaded = true
            loadError = nil
            notice = nil
            onDidMutate?()
            return true
        } catch {
            notice = Self.errorText(error)
            return false
        }
    }

    private func refreshAfterSave(successNotice: String? = nil) async {
        do {
            _ = try await client.run(["refresh", "--quota"], as: RefreshResult.self)
            onDidMutate?()
            if let successNotice {
                notice = successNotice
            }
        } catch {
            notice = "Saved configuration; quota refresh failed: \(Self.errorText(error))"
        }
    }

    public func load() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await client.run(["quota", "list"], as: QuotaResult.self)
            targets = result.targets
            loaded = true
            loadError = nil
            notice = nil
        } catch {
            targets = []
            loaded = false
            loadError = Self.errorText(error)
        }
    }

    public func setCliProvider(_ provider: QuotaProvider, enabled: Bool) async {
        guard !running, provider == .codex || provider == .agy else { return }
        running = true
        notice = nil
        defer { running = false }
        let action = enabled ? "enable" : "disable"
        guard await mutate(["quota", action, "--provider", provider.rawValue]) else { return }
        if enabled {
            await refreshAfterSave()
        }
    }

    public func saveApiAccount() async {
        let provider = selectedProvider
        let trimmedKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let slot = slotDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = labelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        // Wipe the in-memory draft before any async suspension so the secret never lingers while waiting on the CLI.
        apiKeyDraft = ""
        defer { apiKeyDraft = "" }
        guard !running, !trimmedKey.isEmpty, !slot.isEmpty else { return }
        running = true
        notice = nil
        defer { running = false }

        var args = ["quota", "set", "--provider", provider.rawValue, "--slot", slot]
        if provider == .zhipu {
            args.append(contentsOf: ["--region", selectedRegion.rawValue])
        }
        if !label.isEmpty {
            args.append(contentsOf: ["--label", label])
        }
        guard await mutate(args, stdin: Data(trimmedKey.utf8)) else { return }
        labelDraft = ""
        await refreshAfterSave(successNotice: "Saved \(QuotaDialBuilder.providerDisplayName(provider)) (\(slot)).")
    }

    public func removeApiAccount(provider: QuotaProvider, slot: String) async {
        guard !running, provider == .zhipu || provider == .deepseek else { return }
        running = true
        notice = nil
        defer { running = false }
        _ = await mutate(["quota", "remove", "--provider", provider.rawValue, "--slot", slot])
    }

    public func settingsDisappeared() {
        apiKeyDraft = ""
    }
}
