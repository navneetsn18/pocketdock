import AppKit
import PockerCore
import SwiftUI

struct MeetingsModuleView: View {
    @Bindable var vm: PockerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Upcoming Meetings (24h)")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if !vm.hasCalendarAccess {
                    Button("Connect Calendar") {
                        Task { await vm.requestCalendarAccess() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            if !vm.hasCalendarAccess {
                Text("Grant Apple Calendar access to show meetings, 5-minute alerts, and 1-click Zoom/Meet join links.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if vm.meetings.isEmpty {
                Text("No upcoming meetings in the next 24 hours.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(vm.meetings) { m in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Text("\(m.calendarName) · \(timeLabel(m.startDate))")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let url = m.joinURL {
                                    Button("Join ↗") {
                                        NSWorkspace.shared.open(url)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .frame(minHeight: 200, maxHeight: 300)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func timeLabel(_ date: Date) -> String {
        let mins = Int(date.timeIntervalSinceNow / 60)
        if mins <= 0 { return "Now" }
        if mins < 60 { return "In \(mins)m" }
        let df = DateFormatter()
        df.dateFormat = "h:mm a"
        return df.string(from: date)
    }
}

struct RemindersModuleView: View {
    @Bindable var vm: PockerViewModel
    @State private var draftTitle: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Reminders (\(vm.allReminders.count))")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if !vm.hasRemindersAccess {
                    Button("Sync Apple Reminders") {
                        Task { await vm.requestRemindersAccess() }
                    }
                    .font(.system(size: 10))
                }
            }

            HStack(spacing: 6) {
                TextField("Add a reminder...", text: $draftTitle)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .onSubmit { submit() }
                Button("Add", action: submit)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if vm.allReminders.isEmpty {
                Text("All caught up! Add a reminder above.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(vm.allReminders) { rem in
                            HStack(spacing: 8) {
                                Button {
                                    vm.completeReminder(rem)
                                } label: {
                                    Image(systemName: "circle")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(rem.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Text(rem.isFromAppleReminders ? "Apple Reminders · \(rem.listName)" : "PocketDock")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
                .frame(minHeight: 190, maxHeight: 280)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func submit() {
        vm.addReminder(title: draftTitle)
        draftTitle = ""
    }
}

struct NotesModuleView: View {
    @Bindable var vm: PockerViewModel
    @State private var title: String = ""
    @State private var bodyText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Notes (\(vm.hubState.notes.count))")
                .font(.system(size: 12, weight: .semibold))

            VStack(spacing: 6) {
                TextField("Note title...", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                HStack(spacing: 6) {
                    TextField("Details (optional)...", text: $bodyText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                    Button("Save") {
                        vm.addNote(title: title, body: bodyText)
                        title = ""
                        bodyText = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if vm.hubState.notes.isEmpty {
                Text("Jot down quick notes or export them to Apple Notes.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(vm.hubState.notes) { note in
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(note.title)
                                        .font(.system(size: 12, weight: .semibold))
                                    if !note.body.isEmpty {
                                        Text(note.body)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                                Button {
                                    vm.sendToAppleNotes(note)
                                } label: {
                                    Image(systemName: "arrow.up.forward.app")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.plain)
                                .help("Send to Apple Notes")

                                Button {
                                    vm.deleteNote(id: note.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .frame(minHeight: 160, maxHeight: 260)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

struct WellnessModuleView: View {
    @Bindable var vm: PockerViewModel
    @State private var newTitle: String = ""
    @State private var newKind: WellnessKind = .medicine
    @State private var editingItemId: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Water, Medicine & Stand Up")
                .font(.system(size: 12, weight: .semibold))

            HStack(spacing: 6) {
                Picker("", selection: $newKind) {
                    ForEach(WellnessKind.allCases, id: \.self) { k in
                        Text(k.title).tag(k)
                    }
                }
                .labelsHidden()
                .frame(width: 96)

                TextField("Add reminder (e.g. Vitamin D, Stretch)", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))

                Button("Add") {
                    vm.addWellness(
                        kind: newKind,
                        title: newTitle,
                        intervalMinutes: newKind == .standUp ? 45 : 60,
                        dailyGoal: newKind == .medicine ? 1 : 8,
                        scheduledTimes: newKind == .medicine ? ["09:00"] : [],
                        activeStartHour: 9,
                        activeEndHour: newKind == .standUp ? 19 : 22
                    )
                    newTitle = ""
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(vm.hubState.wellness) { item in
                        wellnessCard(item)
                    }
                }
            }
            .frame(minHeight: 200, maxHeight: 300)
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func wellnessCard(_ item: WellnessItem) -> some View {
        let accent: Color = switch item.kind {
        case .water: .cyan
        case .medicine: .green
        case .standUp: .orange
        }
        let isEditing = editingItemId == item.id

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: item.kind.iconName)
                    .font(.system(size: 13))
                    .foregroundStyle(accent)
                    .frame(width: 26, height: 26)
                    .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitleText(for: item))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if item.kind == .water {
                    Button("+\(item.servingML)ml") {
                        vm.logWellness(id: item.id, amountML: item.servingML)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else {
                    Button(item.kind == .standUp ? "Stood ✓" : "+1 Taken") {
                        vm.logWellness(id: item.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        editingItemId = isEditing ? nil : item.id
                    }
                } label: {
                    Image(systemName: isEditing ? "xmark" : "pencil")
                        .font(.system(size: 10))
                        .frame(width: 20, height: 20)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Configure schedule & amount")
            }

            if item.kind == .water && item.dailyGoalML > 0 {
                let ratio = min(1.0, Double(item.completedML) / Double(item.dailyGoalML))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule().fill(Color.cyan).frame(width: geo.size.width * ratio)
                    }
                }
                .frame(height: 5)
            }

            if isEditing {
                WellnessEditorView(item: item) { updated in
                    vm.updateWellness(updated)
                    editingItemId = nil
                } onDelete: {
                    vm.deleteWellness(id: item.id)
                    editingItemId = nil
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    private func subtitleText(for item: WellnessItem) -> String {
        switch item.kind {
        case .water:
            return "\(item.completedML)/\(item.dailyGoalML) ml · every \(item.intervalMinutes)m (\(item.activeStartHour):00–\(item.activeEndHour):00)"
        case .medicine:
            let times = item.scheduledTimes.isEmpty ? "No times" : item.scheduledTimes.joined(separator: ", ")
            return "\(item.completedToday)/\(max(1, item.scheduledTimes.count)) · \(times)"
        case .standUp:
            return "\(item.completedToday)/\(item.dailyGoal) breaks · every \(item.intervalMinutes)m (\(item.activeStartHour):00–\(item.activeEndHour):00)"
        }
    }
}

private struct WellnessEditorView: View {
    @State private var item: WellnessItem
    @State private var doseTime: Date = Date()
    let onSave: (WellnessItem) -> Void
    let onDelete: () -> Void

    init(item: WellnessItem, onSave: @escaping (WellnessItem) -> Void, onDelete: @escaping () -> Void) {
        _item = State(initialValue: item)
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
            HStack(spacing: 8) {
                Toggle("Notifications", isOn: $item.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 10))
                Spacer()
                Button("Delete", role: .destructive, action: onDelete)
                    .font(.system(size: 10))
            }

            if item.kind == .medicine {
                HStack(spacing: 6) {
                    DatePicker("Add time", selection: $doseTime, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                    Button("+ Add Time") {
                        let df = DateFormatter()
                        df.locale = Locale(identifier: "en_US_POSIX")
                        df.dateFormat = "HH:mm"
                        let str = df.string(from: doseTime)
                        if !item.scheduledTimes.contains(str) {
                            item.scheduledTimes.append(str)
                            item.scheduledTimes.sort()
                        }
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 4) {
                    ForEach(item.scheduledTimes, id: \.self) { t in
                        HStack(spacing: 3) {
                            Text(t)
                                .font(.system(size: 10, design: .monospaced))
                            Button {
                                item.scheduledTimes.removeAll { $0 == t }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 9))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                }
            } else {
                if item.kind == .water {
                    HStack(spacing: 6) {
                        Text("Goal (ml):")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        TextField("2500", value: $item.dailyGoalML, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10, design: .monospaced))
                            .frame(width: 64)
                        Text("Glass (ml):")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        TextField("250", value: $item.servingML, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10, design: .monospaced))
                            .frame(width: 54)
                    }
                }

                HStack(spacing: 6) {
                    Text("Every:")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $item.intervalMinutes) {
                        Text("20m").tag(20)
                        Text("30m").tag(30)
                        Text("45m").tag(45)
                        Text("60m").tag(60)
                        Text("90m").tag(90)
                        Text("120m").tag(120)
                    }
                    .labelsHidden()
                    .frame(width: 68)

                    Text("From:")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Stepper("\(item.activeStartHour):00", value: $item.activeStartHour, in: 5...18)
                        .font(.system(size: 10, design: .monospaced))
                    Text("To:")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Stepper("\(item.activeEndHour):00", value: $item.activeEndHour, in: 12...23)
                        .font(.system(size: 10, design: .monospaced))
                }
            }

            HStack {
                Spacer()
                Button("Save Schedule") {
                    onSave(item)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }
}

struct BirthdaysModuleView: View {
    @Bindable var vm: PockerViewModel
    @State private var name: String = ""
    @State private var date: Date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Upcoming Birthdays")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if !vm.hasContactsAccess {
                    Button("Sync Contacts") {
                        Task { await vm.requestContactsAccess() }
                    }
                    .font(.system(size: 10))
                }
            }

            HStack(spacing: 6) {
                TextField("Friend's name...", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                DatePicker("", selection: $date, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Button("Add") {
                    vm.addBirthday(name: name, date: date)
                    name = ""
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if vm.upcomingBirthdays.isEmpty {
                Text("No birthdays added yet. Sync Apple Contacts or add one above.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 150)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(vm.upcomingBirthdays.prefix(20)) { b in
                            HStack {
                                Image(systemName: "gift.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                                Text(b.name)
                                    .font(.system(size: 12, weight: .medium))
                                Spacer()
                                Text(b.displayCountdown())
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(b.daysUntilNext() == 0 ? .green : .secondary)
                                if !b.isFromContacts {
                                    Button {
                                        vm.deleteBirthday(id: b.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
                .frame(minHeight: 170, maxHeight: 270)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }
}
