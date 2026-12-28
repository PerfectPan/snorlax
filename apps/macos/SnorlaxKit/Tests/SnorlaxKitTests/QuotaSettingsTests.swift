import Foundation
import XCTest
@testable import SnorlaxKit

private actor RecordingQuotaRunner: ProcessRunning {
    var calls: [(arguments: [String], stdin: Data?)] = []
    var shouldFail = false

    func setShouldFail(_ fail: Bool) {
        shouldFail = fail
    }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: Duration) async throws -> ProcessOutput {
        calls.append((arguments, stdin))
        if shouldFail {
            let failure = Failure(
                error: FailureError(code: "keychain", message: "keychain locked"),
                ok: false,
                schemaVersion: 1
            )
            return ProcessOutput(status: 1, stdout: try JSONEncoder().encode(failure), stderr: Data())
        }
        if arguments.first == "refresh" {
            let refresh = RefreshResult(
                failures: 0,
                ok: true,
                records: 0,
                scannedAt: "2026-06-15T14:30:00Z",
                schemaVersion: 1,
                sync: RefreshSync(message: nil, ok: true, pulled: 0, pushed: 0, state: .ok)
            )
            return ProcessOutput(status: 0, stdout: try JSONEncoder().encode(refresh), stderr: Data())
        }
        let result = QuotaResult(
            ok: true,
            quotas: [],
            schemaVersion: 1,
            targets: [
                QuotaTarget(enabled: true, hasKey: true, kind: .api, label: "Team", provider: .zhipu, region: .cn, slot: "default")
            ]
        )
        return ProcessOutput(status: 0, stdout: try JSONEncoder().encode(result), stderr: Data())
    }
}

final class QuotaSettingsTests: XCTestCase {
    @MainActor
    func testSaveApiAccountSendsKeyOnStdinAndClearsDraftOnSuccessFailureAndDisappear() async {
        let runner = RecordingQuotaRunner()
        let client = CollectorClient(executable: URL(fileURLWithPath: "/usr/bin/true"), runner: runner)
        let model = QuotaSettingsModel(client: client)

        // 1. Success path: key is sent over stdin, never in argv, and apiKeyDraft is cleared.
        model.selectedProvider = .zhipu
        model.selectedRegion = .cn
        model.slotDraft = "default"
        model.labelDraft = "Team"
        model.apiKeyDraft = "zp-super-secret-1"
        await model.saveApiAccount()

        XCTAssertEqual(model.apiKeyDraft, "")
        let callsAfterOk = await runner.calls
        XCTAssertEqual(callsAfterOk.count, 2)
        XCTAssertFalse(callsAfterOk[0].arguments.contains("zp-super-secret-1"))
        XCTAssertEqual(String(data: callsAfterOk[0].stdin ?? Data(), encoding: .utf8), "zp-super-secret-1")
        XCTAssertEqual(callsAfterOk[1].arguments.prefix(2), ["refresh", "--quota"])

        // 2. Failure path: apiKeyDraft is still cleared immediately.
        await runner.setShouldFail(true)
        model.apiKeyDraft = "zp-super-secret-2"
        await model.saveApiAccount()
        XCTAssertEqual(model.apiKeyDraft, "")
        XCTAssertEqual(model.notice, "keychain locked")

        // 3. Disappear path: closing Settings wipes any unsaved draft.
        model.apiKeyDraft = "zp-unsaved-secret"
        model.settingsDisappeared()
        XCTAssertEqual(model.apiKeyDraft, "")
    }
}
