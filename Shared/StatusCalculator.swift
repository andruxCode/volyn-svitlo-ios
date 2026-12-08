// Shared/StatusCalculator.swift
import Foundation

struct HourTile: Identifiable {
    let id: Int
    let label: String
    let isNow: Bool
    let isOn: Bool
    let isHalf: Bool
}

struct OutageEvent {
    let startDate: Date
    let durationMin: Int
    let rangeText: String
    let key: String
}

struct PowerStatus {
    let hasData: Bool
    let powerOn: Bool
    let isOffline: Bool
    let isStaleFallback: Bool
    let title: String
    let subtitle: String
    let heroTime: String
    let heroSub: String
    let todayLine: String
    let tomorrowLine: String
    let footerLine: String
    let syncedHm: String
    let currentSlot: Int
    let todaySlots: [Bool]?
    let tiles: [HourTile]
    let upcomingOutages: [OutageEvent]
}

enum StatusCalculator {
    static func compute(now: Date = Date()) -> PowerStatus {
        let store = ScheduleStore.shared
        let group = store.group
        let todayYmd = VolynApi.kyivYmd(dayOffset: 0)
        let tomorrowYmd = VolynApi.kyivYmd(dayOffset: 1)
        let offline = store.isOffline

        var todayRec = store.getDay(todayYmd)
        let tomorrowRec = store.getDay(tomorrowYmd)
        var staleFallback = false
        if todayRec == nil, let latest = store.getLatestDay() {
            todayRec = latest
            staleFallback = true
        }

        let todaySlots = VolynPngParser.maskToSlots(todayRec?.masksByGroup[group])
        let tomorrowSlots = VolynPngParser.maskToSlots(tomorrowRec?.masksByGroup[group])
        let syncedHm = (todayRec?.syncedHm.isEmpty == false ? todayRec!.syncedHm : store.updatedAt)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = VolynApi.kyivTz
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let nowMin = hour * 60 + minute
        let currentSlot = min(47, max(0, nowMin / 30))

        var midComps = DateComponents()
        midComps.year = comps.year
        midComps.month = comps.month
        midComps.day = comps.day
        midComps.hour = 0
        midComps.minute = 0
        midComps.second = 0
        let midnight = cal.date(from: midComps) ?? now

        let tomorrowLine = tomorrowSlots != nil
            ? "Завтра: \(VolynPngParser.formatOutages(tomorrowSlots))"
            : ""

        guard let tSlots = todaySlots else {
            let tiles = (0..<6).map { i -> HourTile in
                let h = (hour + i) % 24
                return HourTile(id: i, label: String(format: "%02d", h), isNow: i == 0, isOn: true, isHalf: false)
            }
            let sub = offline
                ? "Увімкніть інтернет, щоб завантажити графік"
                : "Графік на сьогодні ще не опубліковано"
            return PowerStatus(
                hasData: false, powerOn: true, isOffline: offline, isStaleFallback: false,
                title: "● Немає графіка", subtitle: sub,
                heroTime: offline ? "⚠ Без мережі" : "❄ Очікування",
                heroSub: sub,
                todayLine: "Сьогодні: немає даних", tomorrowLine: tomorrowLine,
                footerLine: offline ? "⚠ Немає інтернету" : "❄ Черга \(group) • \(store.address)",
                syncedHm: syncedHm, currentSlot: currentSlot, todaySlots: nil,
                tiles: tiles, upcomingOutages: []
            )
        }

        let maxSlots = tomorrowSlots != nil ? 96 : 48
        func slotAt(_ idx: Int) -> Bool {
            idx < 48 ? tSlots[idx] : tomorrowSlots![idx - 48]
        }

        let nowOn = tSlots[currentSlot]
        let tiles = (0..<6).map { i -> HourTile in
            let h = (hour + i) % 24
            let s0 = (hour + i) * 2
            let s1 = s0 + 1
            let on0 = s0 < maxSlots ? slotAt(s0) : true
            let on1 = s1 < maxSlots ? slotAt(s1) : true
            let isOn = on0 && on1
            let isHalf = (on0 != on1)
            return HourTile(id: i, label: String(format: "%02d", h), isNow: i == 0, isOn: isOn, isHalf: isHalf)
        }

        var changeSlot = -1
        for s in (currentSlot + 1)..<maxSlots {
            if slotAt(s) != nowOn {
                changeSlot = s
                break
            }
        }

        // Collect all upcoming outage blocks for local notification scheduling
        var upcoming: [OutageEvent] = []
        var s = currentSlot + 1
        while s < maxSlots {
            if !slotAt(s) && (s == 0 || slotAt(s - 1)) {
                var e = s + 1
                while e < maxSlots && !slotAt(e) { e += 1 }
                let startDate = midnight.addingTimeInterval(TimeInterval(s * 30 * 60))
                let durMin = (e - s) * 30
                let startStr = VolynPngParser.slotTime(s % 48)
                let endStr = VolynPngParser.slotTime(e % 48 == 0 ? 48 : e % 48)
                let dayKey = s >= 48 ? tomorrowYmd : todayYmd
                upcoming.append(OutageEvent(
                    startDate: startDate,
                    durationMin: durMin,
                    rangeText: "\(startStr)–\(endStr)",
                    key: "\(dayKey)_\(startStr)"
                ))
                s = e
            } else {
                s += 1
            }
        }

        let todayOutages = VolynPngParser.formatOutages(tSlots)
        let todayLine = (staleFallback && todayRec != nil)
            ? "Збережений графік (\(todayRec!.dayYmd)): \(todayOutages)"
            : "Сьогодні: \(todayOutages)"

        let title = nowOn ? "● СВІТЛО Є" : "● НЕМАЄ СВІТЛА"
        let heroTime: String
        let heroSub: String
        let subtitle: String

        if changeSlot < 0 {
            if nowOn {
                heroTime = "⚡ Світло є"
                heroSub = "Без відключень до кінця доби"
                subtitle = heroSub
            } else {
                heroTime = "🕯 Немає"
                heroSub = "До кінця графіка"
                subtitle = "Відключення до кінця графіка"
            }
        } else {
            let diffMin = changeSlot * 30 - nowMin
            let durLeft = formatDuration(diffMin)
            let timeStr = VolynPngParser.slotTime(changeSlot % 48)
            let dayPrefix = changeSlot >= 48 ? "завтра о " : "о "
            if nowOn {
                let offLen = formatDuration(upcoming.first?.durationMin ?? 180)
                heroTime = "⚡ \(durLeft)"
                heroSub = "до вимкнення • на \(offLen)"
                subtitle = "Вимкнення \(dayPrefix)\(timeStr) (через \(durLeft)) • на \(offLen)"
            } else {
                heroTime = "🕯 \(durLeft)"
                heroSub = "до світла (увімкнуть \(dayPrefix)\(timeStr))"
                subtitle = "Увімкнення \(dayPrefix)\(timeStr) (через \(durLeft))"
            }
        }

        let footerLine = (offline || staleFallback)
            ? "⚠ Немає інтернету • дані можуть бути неточні"
            : "❄ \(group) • \(todayOutages)"

        return PowerStatus(
            hasData: true, powerOn: nowOn, isOffline: offline, isStaleFallback: staleFallback,
            title: title, subtitle: subtitle, heroTime: heroTime, heroSub: heroSub,
            todayLine: todayLine, tomorrowLine: tomorrowLine, footerLine: footerLine,
            syncedHm: syncedHm, currentSlot: currentSlot, todaySlots: tSlots,
            tiles: tiles, upcomingOutages: upcoming
        )
    }

    static func formatDuration(_ totalMin: Int) -> String {
        if totalMin <= 0 { return "<1хв" }
        let h = totalMin / 60
        let m = totalMin % 60
        if h == 0 { return "\(m)хв" }
        if m == 0 { return "\(h)г" }
        return "\(h)г \(m)хв"
    }
}
