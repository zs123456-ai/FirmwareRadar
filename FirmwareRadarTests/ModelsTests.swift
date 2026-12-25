import XCTest
@testable import FirmwareRadar

final class ModelsTests: XCTestCase {
    func testOTAVersionNormalization() {
        let firmware = makeFirmware(version: "9.9.27.2.1", build: "24B156")
        XCTAssertEqual(firmware.displayVersion, "27.2.1")
    }

    func testMarketingVersionHasPriority() {
        let firmware = makeFirmware(version: "9.9.1", marketingVersion: "1.2")
        XCTAssertEqual(firmware.displayVersion, "1.2")
    }

    func testSemanticVersionComparison() {
        XCTAssertLessThan(VersionNumber("27.2"), VersionNumber("27.10"))
        XCTAssertLessThan(VersionNumber("27.0"), VersionNumber("27.0.1"))
        XCTAssertFalse(VersionNumber("27.0") < VersionNumber("27.0.0"))
        XCTAssertFalse(VersionNumber("27.0.0") < VersionNumber("27.0"))
    }

    func testFirstSnapshotOnlyEstablishesBaseline() {
        let firmware = makeFirmware(signed: true)
        let device = makeDevice(firmware: [firmware])
        let events = SigningTracker.events(previous: [:], device: device, kind: .ipsw)
        XCTAssertTrue(events.isEmpty)
        let states = SigningTracker.mergedStates(previous: [:], device: device, kind: .ipsw)
        XCTAssertEqual(states[SigningTracker.key(for: .ipsw, firmware: firmware)], true)
    }

    func testTrackerDetectsAllTransitionKinds() {
        let reopened = makeFirmware(build: "A1", signed: true)
        let closed = makeFirmware(build: "B2", signed: false)
        let newRelease = makeFirmware(build: "C3", signed: true)
        let device = makeDevice(firmware: [reopened, closed, newRelease])
        let previous = [
            SigningTracker.key(for: .ipsw, firmware: reopened): false,
            SigningTracker.key(for: .ipsw, firmware: closed): true
        ]
        let events = SigningTracker.events(previous: previous, device: device, kind: .ipsw)
        XCTAssertEqual(Set(events.map(\.eventKind)), Set([.opened, .closed, .newRelease]))
    }

    func testIPSWAndOTAStatesDoNotOverwriteEachOther() {
        let ipsw = makeFirmware(build: "SAME", signed: true)
        let ota = makeFirmware(build: "SAME", signed: false)
        var states = SigningTracker.mergedStates(previous: [:], device: makeDevice(firmware: [ipsw]), kind: .ipsw)
        states = SigningTracker.mergedStates(previous: states, device: makeDevice(firmware: [ota]), kind: .ota)
        XCTAssertEqual(states.count, 2)
        XCTAssertEqual(states[SigningTracker.key(for: .ipsw, firmware: ipsw)], true)
        XCTAssertEqual(states[SigningTracker.key(for: .ota, firmware: ota)], false)
    }

    func testAPIResponseDecoding() throws {
        let json = """
        {
          "name": "Test iPhone",
          "identifier": "iPhone99,1",
          "boardconfig": "D99AP",
          "platform": "t9999",
          "cpid": 33056,
          "bdid": 12,
          "firmwares": [{
            "identifier": "iPhone99,1",
            "version": "27.2",
            "buildid": "24B100",
            "filesize": 1000000,
            "url": "https://updates.cdn-apple.com/test.ipsw",
            "releasedate": "2026-11-09T18:27:42.123Z",
            "signed": true
          }]
        }
        """.data(using: .utf8)!
        let device = try CodingSupport.decoder.decode(Device.self, from: json)
        XCTAssertEqual(device.name, "Test iPhone")
        XCTAssertNotNil(device.firmwares?.first?.releasedate)
        XCTAssertNil(device.firmwares?.first?.sha256sum)
        XCTAssertNil(device.sources)
    }

    func testCSVExportEscapesCommas() throws {
        let item = ComparedFirmware(deviceID: "iPhone99,1", deviceName: "Test, iPhone", kind: .ipsw, firmware: makeFirmware())
        let url = try ExportCenter.comparisonCSV([item])
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try Data(contentsOf: url)
        let content = try XCTUnwrap(String(data: data.dropFirst(3), encoding: .utf8))
        XCTAssertTrue(content.contains("\"Test, iPhone\""))
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
    }

    func testHardwareCatalogMapsKnownDevices() {
        XCTAssertEqual(HardwareCatalog.marketingName(for: "iPhone16,1"), "iPhone 15 Pro")
        XCTAssertEqual(HardwareCatalog.chipName(for: "iPhone16,1"), "A17 Pro")
        XCTAssertEqual(HardwareCatalog.marketingName(for: "iPad16,5"), "iPad Pro 13 英寸 (M4)")
        XCTAssertNil(HardwareCatalog.marketingName(for: "iPhone99,1"))
        XCTAssertFalse(HardwareCatalog.isKnown("iPhone99,1"))
    }

    func testRetryPolicyBacksOffAndCaps() {
        XCTAssertEqual(RetryPolicy.delay(forAttempt: 1), 0.5, accuracy: 0.001)
        XCTAssertEqual(RetryPolicy.delay(forAttempt: 2), 1.0, accuracy: 0.001)
        XCTAssertEqual(RetryPolicy.delay(forAttempt: 3), 2.0, accuracy: 0.001)
        XCTAssertEqual(RetryPolicy.delay(forAttempt: 9), 4.0, accuracy: 0.001)
    }

    func testRetryPolicyClassifiesFailures() {
        XCTAssertTrue(RetryPolicy.shouldRetry(statusCode: 429))
        XCTAssertTrue(RetryPolicy.shouldRetry(statusCode: 503))
        XCTAssertFalse(RetryPolicy.shouldRetry(statusCode: 404))
        XCTAssertFalse(RetryPolicy.shouldRetry(statusCode: 200))

        let timeout = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        XCTAssertTrue(RetryPolicy.shouldRetry(error: timeout))
        let cancelled = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        XCTAssertFalse(RetryPolicy.shouldRetry(error: cancelled))
        XCTAssertFalse(RetryPolicy.shouldRetry(error: CancellationError()))
        XCTAssertFalse(RetryPolicy.shouldRetry(error: APIError(message: "bad payload")))
    }

    func testNetworkSnapshotDescribesRestrictions() {
        let cellular = NetworkSnapshot(status: .online, interface: .cellular, isExpensive: true, isConstrained: false)
        XCTAssertEqual(cellular.title, "蜂窝网络")
        XCTAssertEqual(cellular.restrictionNote, "正在使用蜂窝数据")

        let constrained = NetworkSnapshot(status: .online, interface: .wifi, isExpensive: false, isConstrained: true)
        XCTAssertEqual(constrained.restrictionNote, "低数据模式开启")

        let offline = NetworkSnapshot(status: .offline, interface: nil, isExpensive: false, isConstrained: false)
        XCTAssertEqual(offline.systemImage, "wifi.slash")
        XCTAssertFalse(offline.isOnline)
    }

    private func makeFirmware(
        version: String = "27.2",
        build: String = "24B100",
        signed: Bool = true,
        marketingVersion: String? = nil
    ) -> Firmware {
        Firmware(
            identifier: "iPhone99,1",
            version: version,
            buildid: build,
            sha1sum: "abc",
            md5sum: "def",
            sha256sum: String(repeating: "a", count: 64),
            filesize: 1_000_000,
            url: URL(string: "https://updates.cdn-apple.com/\(build).ipsw")!,
            releasedate: Date(timeIntervalSince1970: 1_800_000_000),
            uploaddate: nil,
            signed: signed,
            prerequisitebuildid: nil,
            prerequisiteversion: nil,
            releasetype: nil,
            marketingversion: marketingVersion
        )
    }

    private func makeDevice(firmware: [Firmware]) -> Device {
        Device(
            name: "Test iPhone",
            identifier: "iPhone99,1",
            boards: nil,
            boardconfig: "D99AP",
            platform: "t9999",
            cpid: 33056,
            bdid: 12,
            firmwares: firmware,
            sources: [.ipsw, .ota]
        )
    }
}
