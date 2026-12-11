import Foundation
import Testing
@testable import PlatinaShared

@Suite("Widget snapshot")
struct WidgetSnapshotTests {
    @Test("Written and read back through a file")
    func roundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let snapshot = WidgetSnapshot(
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            games: [.init(id: "NPWR1", name: "Cult of the Lamb", progress: 64, hasPlatinum: true, detail: "Осталось 21")],
            latestTrophy: .init(name: "Улыбка фортуны", gameName: "Cult of the Lamb", type: "silver", earnedAt: Date(timeIntervalSince1970: 1_800_000_000)),
            level: 412, platinums: 41, titles: ["chase": "Иду на платину"]
        )
        WidgetSnapshotStore.write(snapshot, to: url)
        #expect(WidgetSnapshotStore.read(from: url) == snapshot)
        #expect(snapshot.title("chase") == "Иду на платину")
        #expect(snapshot.title("missing") == "missing")
    }

    @Test("The step and the session go through the file")
    func stepAndSession() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let snapshot = WidgetSnapshot(
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000), games: [], latestTrophy: nil,
            level: nil, platinums: 0, titles: [:],
            step: .init(gameId: "NPWR1", gameName: "Astro Bot", chapterId: "c1", stepId: "s2", chapterText: "Глава 1", text: "Найдите бота"),
            session: .init(gameId: "NPWR1", gameName: "Astro Bot", isRunning: true)
        )
        WidgetSnapshotStore.write(snapshot, to: url)
        let read = try #require(WidgetSnapshotStore.read(from: url))
        #expect(read == snapshot)
        #expect(read.step?.stepId == "s2")
        #expect(read.session?.isRunning == true)
        #expect(snapshot.dated(Date(timeIntervalSince1970: 0)) == snapshot.dated(Date(timeIntervalSince1970: 0)))
        #expect(snapshot.dated(Date(timeIntervalSince1970: 0)).step == snapshot.step)
    }

    @Test("A snapshot written before 1.2 still reads, without a step or a session")
    func olderSnapshot() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let json = #"{"updatedAt":"2027-01-15T08:00:00Z","games":[],"platinums":3,"titles":{}}"#
        try Data(json.utf8).write(to: url)
        let read = try #require(WidgetSnapshotStore.read(from: url))
        #expect(read.platinums == 3)
        #expect(read.step == nil)
        #expect(read.session == nil)
    }

    @Test("Nothing to read without a file")
    func missing() {
        #expect(WidgetSnapshotStore.read(from: nil) == nil)
        #expect(WidgetSnapshotStore.read(from: URL(fileURLWithPath: "/nonexistent/snapshot.json")) == nil)
    }
}
