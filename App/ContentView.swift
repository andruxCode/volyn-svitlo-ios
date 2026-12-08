// App/ContentView.swift
import SwiftUI
import Network
import WidgetKit

final class SvitloViewModel: ObservableObject {
    @Published var status: PowerStatus = StatusCalculator.compute()
    @Published var isRefreshing = false
    @Published var selectedGroup: String = ScheduleStore.shared.group
    @Published var addressText: String = ScheduleStore.shared.address

    private let pathMonitor = NWPathMonitor()
    private var timer: Timer?

    init() {
        OutageNotifier.requestPermission()
        startNetworkMonitor()
        startAutoTimer()
        refreshNow()
    }

    deinit {
        pathMonitor.cancel()
        timer?.invalidate()
    }

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = (path.status == .satisfied)
            ScheduleStore.shared.isOffline = !online
            DispatchQueue.main.async {
                self?.status = StatusCalculator.compute()
                WidgetCenter.shared.reloadAllTimelines()
            }
            if online {
                self?.refreshNow()
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "ua.volyn.svitlo51.net"))
    }

    private func startAutoTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
    }

    func refreshNow() {
        guard !isRefreshing else { return }
        DispatchQueue.main.async { self.isRefreshing = true }
        Task {
            _ = await VolynApi.refresh()
            await MainActor.run {
                self.status = StatusCalculator.compute()
                self.isRefreshing = false
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    func updateGroup(_ newGroup: String) {
        selectedGroup = newGroup
        ScheduleStore.shared.group = newGroup
        status = StatusCalculator.compute()
        WidgetCenter.shared.reloadAllTimelines()
        OutageNotifier.scheduleUpcomingAlerts()
        refreshNow()
    }

    func saveAddress() {
        let trimmed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ScheduleStore.shared.address = trimmed
        status = StatusCalculator.compute()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct ContentView: View {
    @StateObject private var vm = SvitloViewModel()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x131822), Color(hex: 0x1A2233)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Winter Header + Live Connection Pill
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("❄ Світло \(vm.selectedGroup)")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundColor(Color(hex: 0xF0F9FF))
                            Text("Волиньобленерго • \(vm.addressText)")
                                .font(.system(size: 12))
                                .foregroundColor(Color(hex: 0x7DD3FC))
                        }
                        Spacer()
                        Text(vm.status.isOffline || vm.status.isStaleFallback ? "⚠ Без мережі" : "● В мережі")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(vm.status.isOffline || vm.status.isStaleFallback ? Color(hex: 0xFDE68A) : Color(hex: 0x6EE7B7))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background((vm.status.isOffline || vm.status.isStaleFallback ? Color(hex: 0xF59E0B) : Color(hex: 0x10B981)).opacity(0.2))
                            .clipShape(Capsule())
                    }

                    // Offline warning banner
                    if vm.status.isOffline || vm.status.isStaleFallback {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("⚠ Немає інтернету")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Color(hex: 0xFDE68A))
                            Text("Графік може бути неточним. Оновиться сам, щойно з'явиться інтернет.")
                                .font(.system(size: 12))
                                .foregroundColor(Color(hex: 0xFEF3C7))
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0xF59E0B).opacity(0.18))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xF59E0B), lineWidth: 1))
                        .cornerRadius(14)
                    }

                    // Status Card
                    VStack(alignment: .leading, spacing: 8) {
                        Text(vm.status.title)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(!vm.status.hasData ? Color(hex: 0x94A3B8) : (vm.status.powerOn ? Color(hex: 0x34D399) : Color(hex: 0xFB7185)))
                        Text(vm.status.subtitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Color(hex: 0xE0F2FE))
                        Text(vm.status.todayLine)
                            .font(.system(size: 14))
                            .foregroundColor(Color(hex: 0xCBD5E1))
                        if !vm.status.tomorrowLine.isEmpty {
                            Text(vm.status.tomorrowLine)
                                .font(.system(size: 13))
                                .foregroundColor(Color(hex: 0x94A3B8))
                        }
                        if !vm.status.syncedHm.isEmpty {
                            Text("Оновлено о \(vm.status.syncedHm) • Черга \(vm.selectedGroup)")
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: 0x64748B))
                                .padding(.top, 4)
                        }
                    }
                    .winterCard()

                    // 24h Timeline Card
                    VStack(alignment: .leading, spacing: 8) {
                        Text("❄ Шкала на сьогодні (зелений — є, червоний — немає)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: 0x93C5FD))
                        if let slots = vm.status.todaySlots {
                            timelineRow(label: "00:00  •  03:00  •  06:00  •  09:00  •  12:00", slots: slots, offset: 0)
                            timelineRow(label: "12:00  •  15:00  •  18:00  •  21:00  •  24:00", slots: slots, offset: 24)
                        } else {
                            Text("Немає даних для шкали")
                                .font(.system(size: 12))
                                .foregroundColor(Color(hex: 0x64748B))
                        }
                    }
                    .winterCard()

                    // Action Buttons
                    HStack(spacing: 10) {
                        Button(action: { vm.refreshNow() }) {
                            Text(vm.isRefreshing ? "Оновлення..." : "↻ Оновити")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color(hex: 0x2563EB))
                                .cornerRadius(14)
                        }
                        .disabled(vm.isRefreshing)

                        Button(action: { OutageNotifier.sendTestNotification() }) {
                            Text("🔔 Перевірити")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color(hex: 0xD97706))
                                .cornerRadius(14)
                        }
                    }

                    // Settings Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Адреса та черга (нагадує за 15 хв до вимкнення)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(hex: 0x93C5FD))

                        TextField("Адреса", text: $vm.addressText)
                            .padding(10)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(10)
                            .foregroundColor(.white)

                        HStack {
                            Text("Черга:")
                                .foregroundColor(Color(hex: 0xCBD5E1))
                            Spacer()
                            Picker("Черга", selection: Binding(
                                get: { vm.selectedGroup },
                                set: { vm.updateGroup($0) }
                            )) {
                                ForEach(VolynPngParser.groups, id: \.self) { g in
                                    Text(g).tag(g)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(Color(hex: 0x7DD3FC))
                        }

                        Button(action: { vm.saveAddress() }) {
                            Text("Зберегти адресу")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(hex: 0x334155))
                                .cornerRadius(12)
                        }
                    }
                    .winterCard()

                    Text("Щоб додати віджет: затисни пусте місце на екрані iPhone → «+» зліва зверху → знайди «Світло 5.1».")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0x94A3B8))
                        .padding(.top, 2)
                }
                .padding(16)
            }
        }
    }

    private func timelineRow(label: String, slots: [Bool], offset: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10))
                .foregroundColor(Color(hex: 0x94A3B8))
            HStack(spacing: 2) {
                ForEach(0..<24, id: \.self) { c in
                    let idx = offset + c
                    RoundedRectangle(cornerRadius: 3)
                        .fill(slots[idx] ? Color(hex: 0x10B981) : Color(hex: 0xF43F5E))
                        .frame(height: 24)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(idx == vm.status.currentSlot ? Color(hex: 0xFEF08A) : Color.clear, lineWidth: 2)
                        )
                }
            }
        }
    }
}

extension View {
    func winterCard() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [Color(hex: 0x242E3F), Color(hex: 0x1B2230)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color(hex: 0x93C5FD).opacity(0.22), lineWidth: 1))
            .cornerRadius(18)
    }
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
