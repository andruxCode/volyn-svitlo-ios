// Shared/ScheduleStore.swift
import Foundation

struct CachedDayRecord: Codable {
    let dayYmd: String
    let imagePath: String
    let masksByGroup: [String: String]
    let syncedAtMs: Int64
    let syncedHm: String
}

final class ScheduleStore {
    static let shared = ScheduleStore()
    static let appGroupId = "group.ua.volyn.svitlo51"

    static let defaultGroup = "5.1"
    static let defaultAddress = "Дружби Народів 9"

    private let defaults: UserDefaults

    private init() {
        self.defaults = UserDefaults(suiteName: Self.appGroupId) ?? UserDefaults.standard
    }

    var group: String {
        get { defaults.string(forKey: "group") ?? Self.defaultGroup }
        set { defaults.set(newValue, forKey: "group") }
    }

    var address: String {
        get { defaults.string(forKey: "address") ?? Self.defaultAddress }
        set { defaults.set(newValue, forKey: "address") }
    }

    var isOffline: Bool {
        get { defaults.bool(forKey: "is_offline") }
        set { defaults.set(newValue, forKey: "is_offline") }
    }

    var updatedAt: String {
        get { defaults.string(forKey: "updated_at") ?? "" }
        set { defaults.set(newValue, forKey: "updated_at") }
    }

    func saveDay(_ record: CachedDayRecord) {
        var all = loadAllDays()
        all[record.dayYmd] = record
        // Keep last 14 days
        let sortedKeys = all.keys.sorted()
        if sortedKeys.count > 14 {
            for k in sortedKeys.prefix(sortedKeys.count - 14) {
                all.removeValue(forKey: k)
            }
        }
        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: "cached_days_json")
        }
    }

    func loadAllDays() -> [String: CachedDayRecord] {
        guard let data = defaults.data(forKey: "cached_days_json"),
              let dict = try? JSONDecoder().decode([String: CachedDayRecord].self, from: data) else {
            return [:]
        }
        return dict
    }

    func getDay(_ dayYmd: String) -> CachedDayRecord? {
        loadAllDays()[dayYmd]
    }

    func getLatestDay() -> CachedDayRecord? {
        let all = loadAllDays()
        guard let latestKey = all.keys.sorted().last else { return nil }
        return all[latestKey]
    }
}
