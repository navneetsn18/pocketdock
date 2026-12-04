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
    @State private var intervalMins: Int = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Medicine & Water")
                .font(.system(size: 12, weight: .semibold))

            HStack(spacing: 6) {
                Picker("", selection: $newKind) {
                    ForEach(WellnessKind.allCases, id: \.self) { k in
                        Text(k.title).tag(k)
                    }
                }
                .labelsHidden()
                .frame(width: 88)

                TextField("e.g. Vitamin D, Water", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))

                Button("Add") {
                    vm.addWellness(kind: newKind, title: newTitle, intervalMinutes: intervalMins, dailyGoal: newKind == .water ? 8 : 2)
                    newTitle = ""
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(vm.hubState.wellness) { item in
                        HStack(spacing: 10) {
                            Image(systemName: item.kind.iconName)
                                .font(.system(size: 13))
                                .foregroundStyle(item.kind == .water ? .cyan : .green)
                                .frame(width: 24, height: 24)
                                .background((item.kind == .water ? Color.cyan : Color.green).opacity(0.15), in: RoundedRectangle(cornerRadius: 7))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 12, weight: .semibold))
                                Text("\(item.completedToday)/\(item.dailyGoal) today · every \(item.intervalMinutes)m")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button("+1 Done") {
                                vm.logWellness(id: item.id)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button {
                                vm.deleteWellness(id: item.id)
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
            .frame(minHeight: 180, maxHeight: 280)
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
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
