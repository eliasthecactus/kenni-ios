import SwiftUI
import SwiftData
import UIKit
import PhotosUI

/// Everything about one person: their seal, how you know them, what they may be
/// told, and past checks.
struct PersonView: View {
    @Bindable var contact: Contact
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Query private var records: [VerificationRecord]

    @State private var showMeet = false
    @State private var showAsk = false
    @State private var showFingerprint = false
    @State private var confirmDelete = false
    @State private var editingName = false
    @State private var nicknameDraft = ""
    @State private var showPhonePicker = false
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?

    private var history: [VerificationRecord] {
        records.filter { $0.contactIdKey == contact.idKey }.sorted { $0.date > $1.date }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let previous = contact.previousName { nameChange(previous) }
                if contact.isSealComplete { completeIntro } else { unfinishedIntro }
                facts
                settings
                if !history.isEmpty { pastChecks }
                Button(L("Remove %@", contact.displayName)) { confirmDelete = true }
                    .buttonStyle(.kenniDanger)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .kenniScreen()
        .navigationDestination(isPresented: $showAsk) {
            AskView(contact: contact) { showAsk = false }
        }
        .fullScreenCover(isPresented: $showMeet) { MeetView(contact: contact) }
        .alert(L("What do you call them?"), isPresented: $editingName) {
            TextField(contact.name, text: $nicknameDraft)
            Button(L("Save")) { saveNickname() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Only you see this name. They call themselves “%@”.", contact.name))
        }
        .confirmationDialog(L("Remove %@?", contact.displayName), isPresented: $confirmDelete,
                            titleVisibility: .visible) {
            Button(L("Remove"), role: .destructive) {
                dismiss()
                ContactBook.remove(contact, in: modelContext)
            }
        } message: {
            Text(L("You'll have to exchange seals again before you can check each other."))
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self) else { return }
                contact.avatarData = Self.thumbnail(data)
                try? modelContext.save()
            }
        }
    }

    // MARK: Top

    private var header: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                BackButton()
                Spacer()
                Menu {
                    Button(L("Change name"), systemImage: "pencil") {
                        nicknameDraft = contact.displayName
                        editingName = true
                    }
                    Button(contact.avatarData == nil ? L("Add a photo") : L("Change photo"),
                           systemImage: "photo") { showPhotoPicker = true }
                    if contact.avatarData != nil {
                        Button(L("Remove photo"), systemImage: "trash", role: .destructive) {
                            contact.avatarData = nil
                            try? modelContext.save()
                        }
                    }
                } label: {
                    CircleIcon(icon: "pencil")
                }
                .accessibilityLabel(Text(L("Edit")))
            }
            SealView(key: contact.idKey, size: 230, color: contact.color.tint(scheme), line: 0.8,
                     condition: contact.sealCondition)
                .padding(.top, -34)
                .allowsHitTesting(false)
        }
    }

    private var completeIntro: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(contact.displayName).kenniHeading(38)
                ContactPhoto(contact: contact, size: 64)
            }
            if let date = contact.verifiedAt {
                Text(L("You met on %@. The seal is complete.", DateText.day(date))).kenniNote(18)
            } else {
                Text(L("The seal is complete.")).kenniNote(18)
            }
            Button(L("Check %@", contact.displayName)) { showAsk = true }
                .buttonStyle(.kenni(.filled(contact.color.base, text: .white)))
        }
    }

    private var unfinishedIntro: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(L("%@'s seal is unfinished", contact.displayName)).kenniHeading(38)
                ContactPhoto(contact: contact, size: 64)
            }
            Text(contact.method == .link
                 ? L("%@ was added by link. Until you meet, a check only proves it's whoever sent you that link.",
                     contact.displayName)
                 : L("You have %@'s code, but the phone behind it hasn't proven itself yet. That takes one short meeting.",
                     contact.displayName))
                .kenniNote(18)
            Button(L("Complete it face to face")) { showMeet = true }
                .buttonStyle(.kenni(.filled(contact.color.base, text: .white)))
            Button(L("Check %@ anyway", contact.displayName)) { showAsk = true }
                .buttonStyle(.kenniSecondary)
        }
    }

    private func nameChange(_ previous: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Their card changed from “%@” to “%@”.", previous, contact.name))
                .font(.kenni(17))
                .fixedSize(horizontal: false, vertical: true)
            Button(L("OK")) {
                contact.previousName = nil
                try? modelContext.save()
            }
            .font(.kenni(17, .heavy))
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Facts and settings

    private var facts: some View {
        VStack(spacing: 0) {
            if contact.nickname != nil, contact.nickname != contact.name {
                FactRow(L("Calls themselves"), contact.name)
            }
            FactRow(L("Added"), contact.method == .link
                    ? L("%@, by link", DateText.day(contact.addedAt)) : L("%@, by scan", DateText.day(contact.addedAt)))
            FactRow(L("Last check"), history.first.map { DateText.day($0.date) } ?? L("Never"))
            Button { showPhonePicker = true } label: {
                FactRow(label: L("Phone number")) {
                    Text(contact.phoneNumber ?? L("Choose")).underline(contact.phoneNumber == nil)
                }
            }
            .buttonStyle(.plain)
            .contextMenu {
                if contact.phoneNumber != nil {
                    Button(L("Remove number"), systemImage: "trash", role: .destructive) {
                        contact.phoneNumber = nil
                        ContactBook.save(modelContext)
                    }
                }
            }
            .background {
                PhoneNumberPicker(isPresented: $showPhonePicker) { number in
                    contact.phoneNumber = number
                    ContactBook.save(modelContext)
                }
            }
            Button { withAnimation(.snappy) { showFingerprint.toggle() } } label: {
                FactRow(label: L("Fingerprint")) {
                    Text(showFingerprint ? L("Hide") : L("Show")).underline()
                }
            }
            .buttonStyle(.plain)
            if showFingerprint {
                VStack(alignment: .leading, spacing: 8) {
                    FingerprintText(fingerprint: contact.fingerprint)
                    Text(L("The exact version of the seal. It has to match what %@ sees under Settings.", contact.displayName))
                        .kenniNote(15)
                }
                .padding(.bottom, 15)
            }
        }
    }

    private var settings: some View {
        VStack(spacing: 0) {
            Toggle(isOn: Binding(get: { contact.family },
                                 set: { contact.family = $0; ContactBook.save(modelContext) })) {
                Text(L("Family")).font(.kenni(18, .semibold))
            }
            .padding(.vertical, 12)
            Color.kenniLine.frame(height: 1)
            Toggle(isOn: Binding(get: { contact.isHelper },
                                 set: { contact.receivesFailureAlerts = $0; ContactBook.save(modelContext) })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Gets my alerts")).font(.kenni(18, .semibold))
                    Text(L("If someone pretends to be one of your people, %@ is warned too.", contact.displayName))
                        .font(.kenni(15))
                        .foregroundStyle(Color.kenniSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 12)
        }
        .tint(contact.color.base)
        .padding(.horizontal, 16)
        .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var pastChecks: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Past checks")).font(.kenni(21, .heavy)).padding(.bottom, 10)
                .accessibilityAddTraits(.isHeader)
            ForEach(history.prefix(20), id: \.persistentModelID) { record in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: icon(for: record.outcome))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(FamilyAlerts.shouldAlert(record.outcome) ? Color.kenniDanger : .kenniInk)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    Text(label(for: record))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(DateText.shortDay(record.date))
                        .foregroundStyle(Color.kenniSecondary)
                }
                .font(.kenni(17))
                .padding(.vertical, 12)
                .overlay(alignment: .top) { Color.kenniLine.frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func icon(for outcome: VerificationOutcome) -> String {
        switch outcome {
        case .passed: "checkmark"
        case .timeout: "minus"
        case .denied, .invalid, .failed: "exclamationmark.triangle.fill"
        }
    }

    private func label(for record: VerificationRecord) -> String {
        switch (record.kind, record.outcome) {
        case (.inPerson, .passed): L("Confirmed face to face")
        case (.inPerson, _): L("Face to face: wrong seal")
        case (.call, .passed): L("Confirmed")
        case (.call, .denied): L("They said it wasn't them")
        case (.call, .timeout): L("No answer")
        case (.call, _): L("The answer wasn't theirs")
        case (.offline, .passed): L("Confirmed by spoken code")
        case (.offline, _): L("Wrong spoken codes")
        }
    }

    private func saveNickname() {
        let trimmed = nicknameDraft.trimmingCharacters(in: .whitespaces)
        contact.nickname = trimmed.isEmpty || trimmed == contact.name ? nil : trimmed
        ContactBook.save(modelContext)
    }

    /// Photos live in the local store: shrink them so a full-size pick doesn't
    /// bloat the database.
    private static func thumbnail(_ data: Data, maxEdge: CGFloat = 256) -> Data {
        guard let image = UIImage(data: data) else { return data }
        let scale = min(1, maxEdge / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8) ?? data
    }
}
