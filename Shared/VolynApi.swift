// Shared/VolynApi.swift
import Foundation

enum VolynApi {
    private static let baseUrl = "https://api-voe-poweron.inneti.net"
    private static let optionsUrl =
        "\(baseUrl)/api/options?option_key[]=pw_gpv_image_today&option_key[]=pw_gpv_image_tomorrow"
    private static let archiveUrl = "\(baseUrl)/api/archive_gpv_graphs?dateGraph[after]="
    static let kyivTz = TimeZone(identifier: "Europe/Kyiv") ?? TimeZone(secondsFromGMT: 7200)!

    static func kyivYmd(dayOffset: Int = 0) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = kyivTz
        let date = cal.date(byAdding: .day, value: dayOffset, to: Date()) ?? Date()
        let fmt = DateFormatter()
        fmt.calendar = cal
        fmt.timeZone = kyivTz
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    static func kyivNowHm() -> String {
        let fmt = DateFormatter()
        fmt.timeZone = kyivTz
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: Date())
    }

    @discardableResult
    static func refresh() async -> Bool {
        let store = ScheduleStore.shared
        let nowHm = kyivNowHm()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        do {
            let optionsData = try await fetchData(urlString: optionsUrl, jsonLd: true)
            let paths = parseOptionPaths(optionsData)
            let todayYmd = kyivYmd(dayOffset: 0)
            let tomorrowYmd = kyivYmd(dayOffset: 1)

            if paths.isEmpty {
                store.isOffline = false
                store.updatedAt = nowHm
                return true
            }

            let yesterdayYmd = kyivYmd(dayOffset: -1)
            let archiveData = try await fetchData(urlString: archiveUrl + yesterdayYmd, jsonLd: true)
            let archiveMap = parseArchive(archiveData)

            var dayToPath: [String: String] = [:]
            var dayToId: [String: Int] = [:]

            for (i, path) in paths.enumerated() {
                let day: String
                let id: Int
                if let entry = archiveMap[path] {
                    day = entry.dayYmd
                    id = entry.id
                } else {
                    day = (i == 0) ? todayYmd : tomorrowYmd
                    id = Int.max - i
                }
                if dayToId[day] == nil || id > dayToId[day]! {
                    dayToId[day] = id
                    dayToPath[day] = path
                }
            }

            try await syncDay(dayYmd: todayYmd, path: dayToPath[todayYmd], nowMs: nowMs, nowHm: nowHm)
            try await syncDay(dayYmd: tomorrowYmd, path: dayToPath[tomorrowYmd], nowMs: nowMs, nowHm: nowHm)

            store.isOffline = false
            store.updatedAt = nowHm
            OutageNotifier.scheduleUpcomingAlerts()
            return true
        } catch {
            store.isOffline = true
            OutageNotifier.scheduleUpcomingAlerts()
            return false
        }
    }

    private static func syncDay(dayYmd: String, path: String?, nowMs: Int64, nowHm: String) async throws {
        guard let path = path, !path.isEmpty else { return }
        let store = ScheduleStore.shared
        if let existing = store.getDay(dayYmd), existing.imagePath == path {
            return
        }
        let pngData = try await fetchData(urlString: baseUrl + path, jsonLd: false)
        let parsed = try VolynPngParser.parse(pngData: pngData)
        var masks: [String: String] = [:]
        for (grp, slots) in parsed {
            masks[grp] = VolynPngParser.slotsToMask(slots)
        }
        store.saveDay(CachedDayRecord(
            dayYmd: dayYmd,
            imagePath: path,
            masksByGroup: masks,
            syncedAtMs: nowMs,
            syncedHm: nowHm
        ))
    }

    private static func fetchData(urlString: String, jsonLd: Bool) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.setValue("VolynSvitloIOS/1.0", forHTTPHeaderField: "User-Agent")
        if jsonLd {
            req.setValue("application/ld+json", forHTTPHeaderField: "Accept")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private static func extractMembers(_ data: Data) -> [[String: Any]] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let arr = obj as? [[String: Any]] { return arr }
        if let dict = obj as? [String: Any], let arr = dict["hydra:member"] as? [[String: Any]] {
            return arr
        }
        return []
    }

    private static func parseOptionPaths(_ data: Data) -> [String] {
        var todayVal: String?
        var tomorrowVal: String?
        for m in extractMembers(data) {
            let key = m["option_key"] as? String ?? ""
            let val = m["value"] as? String ?? ""
            if key == "pw_gpv_image_today" && val.hasPrefix("/") {
                todayVal = val
            } else if key == "pw_gpv_image_tomorrow" && val.hasPrefix("/") {
                tomorrowVal = val
            }
        }
        var out: [String] = []
        if let t = todayVal { out.append(t) }
        if let tm = tomorrowVal, tm != todayVal { out.append(tm) }
        return out
    }

    private static func parseArchive(_ data: Data) -> [String: (id: Int, dayYmd: String)] {
        var out: [String: (id: Int, dayYmd: String)] = [:]
        for m in extractMembers(data) {
            guard let img = m["imageUrl"] as? [String: Any],
                  let path = img["contentUrl"] as? String, path.hasPrefix("/"),
                  let dateGraph = m["dateGraph"] as? String, dateGraph.count >= 10,
                  let id = m["id"] as? Int else { continue }
            out[path] = (id, String(dateGraph.prefix(10)))
        }
        return out
    }
}
