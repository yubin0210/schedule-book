import SwiftUI

struct PlanSheet: View {
    let model: TodayPlannerModel
    let reminder: PlannerReminder
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 20
    @State private var chosenSlot: DateInterval?
    @State private var chosenDestination: String?
    @State private var saveError: String?

    private var destinations: [CalendarDestination] { model.snapshot?.destinations ?? [] }
    private var slots: [DateInterval] { model.suggestions(for: reminder, minutes: minutes) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(reminder.title)
                        .font(.headline)
                    Stepper(value: $minutes, in: 5...180, step: 5) {
                        Text("소요 시간 \(minutes)분")
                    }
                    .onChange(of: minutes) { _, _ in
                        chosenSlot = nil
                        saveError = nil
                    }
                }

                Section("추천 시간") {
                    if slots.isEmpty {
                        Text("오늘 남은 일정 사이에 \(minutes)분을 확보할 수 없어요.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(slots, id: \.start) { slot in
                        Button {
                            chosenSlot = slot
                            saveError = nil
                        } label: {
                            HStack {
                                Text(slot.start, format: .dateTime.hour().minute())
                                Text("–")
                                Text(slot.end, format: .dateTime.hour().minute())
                                Spacer()
                                if chosenSlot == slot {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.tint)
                                        .accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosenSlot == slot ? [.isSelected] : [])
                    }
                }

                if !model.isSample {
                    Section("저장할 캘린더") {
                        if destinations.isEmpty {
                            Text("수정할 수 있는 캘린더가 없어요.")
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("캘린더", selection: $chosenDestination) {
                                ForEach(destinations) { destination in
                                    Text("\(destination.name) · \(destination.account)")
                                        .tag(Optional(destination.id))
                                }
                            }
                        }
                    }
                }

                if let saveError {
                    Section { Label(saveError, systemImage: "exclamationmark.circle").foregroundStyle(.secondary) }
                }
                Section {
                    Button {
                        guard let chosenSlot else { return }
                        do {
                            try model.save(reminder, slot: chosenSlot, destination: chosenDestination)
                            dismiss()
                        } catch {
                            saveError = error.localizedDescription
                            if let issue = error as? PlannerError, issue == .slotUnavailable {
                                self.chosenSlot = nil
                            }
                            Task { await model.refresh() }
                        }
                    } label: {
                        Text(model.isSample ? "샘플에 배치" : "Apple 캘린더에 저장")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(chosenSlot == nil || (!model.isSample && !destinations.contains { $0.id == chosenDestination }))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("시간 배치")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .onAppear { chosenDestination = model.preferredDestination(for: reminder) }
        }
    }
}
