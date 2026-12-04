import AppKit
import PocketDockCore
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
        let daysLabel = daysSummary(item.activeWeekdays)
        let window = "\(WellnessItem.formatHour(item.activeStartHour))–\(WellnessItem.formatHour(item.activeEndHour))"
        switch item.kind {
        case .water:
            return "\(item.completedML)/\(item.dailyGoalML) ml · \(item.intervalMinutes)m · \(window) · \(daysLabel)"
        case .medicine:
            let times = item.scheduledTimes.isEmpty ? "No times" : item.scheduledTimes.joined(separator: ", ")
            return "\(item.completedToday)/\(max(1, item.scheduledTimes.count)) · \(times) · \(daysLabel)"
        case .standUp:
            return "\(item.completedToday)/\(item.dailyGoal) breaks · \(item.intervalMinutes)m · \(window) · \(daysLabel)"
        }
    }

    private func daysSummary(_ days: [Int]) -> String {
        let set = Set(days)
        if set.count == 7 { return "Daily" }
        if set == Set(WellnessItem.workWeekdays) { return "Mon–Fri" }
        let names = [1: "Su", 2: "Mo", 3: "Tu", 4: "We", 5: "Th", 6: "Fr", 7: "Sa"]
        return days.sorted().compactMap { names[$0] }.joined(separator: ",")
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
                    .frame(width: 66)

                    Text("From:")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $item.activeStartHour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(WellnessItem.formatHour(h)).tag(h)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 72)

                    Text("To:")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $item.activeEndHour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(WellnessItem.formatHour(h)).tag(h)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 72)
                }
            }

            // Weekday Selector (1 = Sun ... 7 = Sat)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Active Days:")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Mon–Fri") { item.activeWeekdays = WellnessItem.workWeekdays }
                        .font(.system(size: 9))
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    Button("All") { item.activeWeekdays = WellnessItem.allWeekdays }
                        .font(.system(size: 9))
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    ForEach([(2, "M"), (3, "T"), (4, "W"), (5, "T"), (6, "F"), (7, "S"), (1, "S")], id: \.0) { wd, label in
                        let selected = item.activeWeekdays.contains(wd)
                        Button {
                            if selected {
                                item.activeWeekdays.removeAll { $0 == wd }
                            } else {
                                item.activeWeekdays.append(wd)
                            }
                        } label: {
                            Text(label)
                                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                .frame(width: 24, height: 22)
                                .background(selected ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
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

struct CycleModuleView: View {
    @Bindable var vm: PockerViewModel
    @State private var logDate: Date = Date()
    @State private var flow: FlowIntensity = .medium
    @State private var periodDays: Int = 5
    @State private var selectedSymptoms: Set<String> = []
    @State private var showLogger: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Cycle Tracker")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(showLogger ? "Close" : "+ Log Period") {
                    withAnimation(.easeOut(duration: 0.15)) {
                        showLogger.toggle()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if let s = vm.cycleSummary {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Day \(s.cycleDay)")
                            .font(.system(size: 18, weight: .semibold, design: .monospaced))
                        Text(s.phase.rawValue)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.pink)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.pink.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next Period")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(CycleAnalyzer.shortDate(s.nextPeriodDate))
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        Text("Fertile: \(CycleAnalyzer.shortDate(s.fertileStart))–\(CycleAnalyzer.shortDate(s.fertileEnd))")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                }

                Text(s.statusNote)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !showLogger {
                Text("Log your last period start date to see cycle day, predicted next period, and estimated fertile window. Stored privately on this Mac only.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
            }

            if showLogger {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        DatePicker("Start", selection: $logDate, displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(.compact)
                        Picker("Flow", selection: $flow) {
                            ForEach(FlowIntensity.allCases, id: \.self) { f in
                                Text(f.title).tag(f)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 86)
                        Stepper("\(periodDays)d", value: $periodDays, in: 1...12)
                            .font(.system(size: 10, design: .monospaced))
                    }

                    HStack(spacing: 4) {
                        ForEach(CycleAnalyzer.availableSymptoms, id: \.self) { sym in
                            let active = selectedSymptoms.contains(sym)
                            Button(sym) {
                                if active { selectedSymptoms.remove(sym) } else { selectedSymptoms.insert(sym) }
                            }
                            .font(.system(size: 9, weight: active ? .semibold : .regular))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(active ? Color.pink.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        Spacer()
                        Button("Save Entry") {
                            vm.logPeriod(
                                startDate: logDate,
                                periodLengthDays: periodDays,
                                flow: flow,
                                symptoms: Array(selectedSymptoms).sorted()
                            )
                            selectedSymptoms = []
                            showLogger = false
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            }

            if !vm.hubState.cycleLogs.isEmpty {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(vm.hubState.cycleLogs.prefix(6)) { log in
                            HStack {
                                Text(log.startDate)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                Text("· \(log.flow.title) · \(log.periodLengthDays)d")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    vm.deleteCycleLog(id: log.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(maxHeight: 120)
            }

            Text("Estimates are for cycle awareness only, not medical contraception.")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }
}
