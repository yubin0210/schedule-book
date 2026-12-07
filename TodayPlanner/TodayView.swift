import EventKit
import SwiftUI

struct TodayView: View {
    @State private var model = TodayPlannerModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    heading
                    if let day = model.snapshot {
                        dayContent(day)
                    } else {
                        welcome
                    }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .toolbar {
                if model.isSample {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("내 일정 연결") { Task { await model.connect() } }
                    }
                }
            }
            .refreshable { await model.refresh() }
            .sheet(item: $model.selectedReminder) { reminder in
                PlanSheet(model: model, reminder: reminder)
            }
        }
        .task { await model.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            Task { await model.refresh() }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(model.snapshot?.day.start ?? .now, format: .dateTime.month().day().weekday(.wide))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text("Schedule Book")
                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            if model.isSample {
                Label("샘플 일정", systemImage: "calendar")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 34))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("할 일에 시간을 잡아보세요")
                    .font(.title2.bold())
                Text("미리 알림에서 할 일을 고르면 오늘 일정 사이의 빈 시간을 찾아드려요.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 12) {
                Button {
                    if model.needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    } else {
                        Task { await model.connect() }
                    }
                } label: {
                    if model.isConnecting {
                        ProgressView().tint(.white).frame(maxWidth: .infinity)
                    } else {
                        Text(model.needsSettings ? "설정 열기" : "캘린더와 미리 알림 연결")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.isConnecting)

                Button("샘플로 둘러보기") { model.showSample() }
                    .buttonStyle(.borderless)
                    .disabled(model.isConnecting)
            }
        }
        .padding(24)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }

    private func dayContent(_ day: DaySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if let status = model.status {
                Label(status, systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.tint)
                    .accessibilityIdentifier("save-status")
            }
            if let error = model.error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            section("할 일 고르기") {
                if day.reminders.isEmpty {
                    emptyText("미완료 미리 알림이 없어요.")
                } else {
                    ForEach(day.reminders) { reminder in
                        Button { model.selectedReminder = reminder } label: {
                            HStack(spacing: 12) {
                                Image(systemName: day.linkedEvents[reminder.id] == nil ? "circle" : "clock")
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(reminder.title)
                                        .font(.body.weight(.medium))
                                    if let due = reminder.dueDate {
                                        Text(due.formatted(reminder.hasDueTime
                                                           ? .dateTime.month().day().hour().minute()
                                                           : .dateTime.month().day()) + " 마감")
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let event = day.linkedEvents[reminder.id] {
                                        Text(event.slot.start, format: .dateTime.month().day().hour().minute())
                                            .font(.footnote)
                                            .foregroundStyle(.tint)
                                    }
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if reminder.id != day.reminders.last?.id { Divider() }
                    }
                }
            }
            section("오늘 일정") {
                if day.events.isEmpty {
                    emptyText("오늘 등록된 일정이 없어요.")
                } else {
                    ForEach(day.events) { event in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            if event.isAllDay {
                                Text("종일")
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(max(day.day.start, event.slot.start), format: .dateTime.hour().minute())
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(event.title).font(.body.weight(.medium))
                                if !event.calendarName.isEmpty {
                                    Text(event.calendarName).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 7)
                        .accessibilityElement(children: .combine)
                        if event.id != day.events.last?.id { Divider() }
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 3, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 17))
        }
    }

    private func emptyText(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .padding(.vertical, 10)
    }
}
