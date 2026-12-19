import SwiftUI
import SwiftData

/// A crew member's profile, read-only like the vehicle and trip pages. Editing is in the "…" menu.
struct CrewDetailView: View {
    let member: CrewMember

    @Environment(\.modelContext) private var context
    @State private var showEdit = false
    @State private var showLog = false
    @State private var previewFile: PickedFile?

    private var allTrips: [Trip] {
        (member.trips + member.helperTrips).sorted { $0.startDate > $1.startDate }
    }

    var body: some View {
        let open = allTrips.filter { $0.status != .completed }
        let completed = allTrips.filter { $0.status == .completed }

        List {
            profileCard
            detailsSection
            if member.role == .driver {
                DriverAccessSection(member: member)
            }
            documentsSection
            tripsSection(open: open, completed: completed)
        }
        .navigationTitle(member.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit Profile", systemImage: "pencil") { showEdit = true }
                    ViewLogButton { showLog = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Crew actions")
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            CrewFormView(member: member)
        }
        .sheet(isPresented: $showLog) {
            ActivityLogView(scope: .crew(member))
        }
        .documentPreview($previewFile)
    }

    // MARK: Profile card

    private var profileCard: some View {
        Section {
            HStack(spacing: Theme.Space.l) {
                CrewAvatar(initials: member.initials, photoData: member.photoData, size: 64)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(member.name)
                        .font(Theme.Font.title)
                    Label(member.role.title, systemImage: member.role.symbol)
                        .font(Theme.Font.detail)
                        .foregroundStyle(.secondary)
                    StatusBadge(
                        text: member.isAvailable ? "Available" : (member.activeTrip != nil ? "On a trip" : "Booked"),
                        color: member.isAvailable ? Theme.good : Theme.caution,
                        symbol: member.isAvailable ? "checkmark.circle.fill" : "clock.fill"
                    )
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Theme.Space.xs)

            if !member.phone.isEmpty, let url = URL(string: "tel:\(member.phone.filter(\.isNumber))") {
                Link(destination: url) {
                    Label(member.phone, systemImage: "phone.fill")
                }
            }
        }
    }

    // MARK: Details

    private var detailsSection: some View {
        Section("Details") {
            LabeledContent("Age", value: "\(member.age) years")
            LabeledContent("Experience", value: "\(member.experienceYears) years")
            if member.dailyAllowanceRate > 0 {
                LabeledContent("Daily allowance", value: member.dailyAllowanceRate.inr)
            }
            if member.role == .driver {
                if let number = member.licenseNumber, !number.isEmpty {
                    LabeledContent("Licence", value: [number, member.licenseClass?.rawValue].compactMap { $0 }.joined(separator: " · "))
                }
                if let expiry = member.licenseExpiry {
                    ExpiryRow(title: "Licence valid till", date: expiry)
                } else {
                    Label("Licence missing", systemImage: "xmark.octagon.fill")
                        .foregroundStyle(Theme.alert)
                }
            }
            if let last4 = member.aadhaarLast4 {
                LabeledContent("Aadhaar", value: "•••• \(last4)")
            }
        }
    }

    // MARK: Documents

    @ViewBuilder
    private var documentsSection: some View {
        Section {
            if member.documents.isEmpty {
                Text("No documents yet").foregroundStyle(.secondary)
            }
            ForEach(member.documents.sorted { $0.addedAt > $1.addedAt }) { document in
                Button {
                    previewFile = document.file
                } label: {
                    VaultDocumentRow(document: document)
                }
                .buttonStyle(.plain)
            }
        } header: {
            InfoHeader(title: "Documents", info: "Tap a document to view, share or save it. To add or replace documents, choose Edit Profile from the … menu.")
        }
    }

    // MARK: Trips

    @ViewBuilder
    private func tripsSection(open: [Trip], completed: [Trip]) -> some View {
        Section("Current & Upcoming Trips") {
            if open.isEmpty {
                Text("Not assigned to any trip").foregroundStyle(.secondary)
            }
            ForEach(open) { trip in
                tripLink(trip)
            }
        }
        if !completed.isEmpty {
            Section {
                ForEach(completed.prefix(5)) { trip in
                    tripLink(trip)
                }
            } header: {
                InfoHeader(title: "Recent Trips", info: "\(completed.count) completed trip\(completed.count == 1 ? "" : "s") in total. The full history is in View Log.")
            }
        }
    }

    private func tripLink(_ trip: Trip) -> some View {
        NavigationLink {
            TripDetailView(trip: trip)
        } label: {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: trip.status == .completed ? "flag.checkered" : (trip.status == .ongoing ? "location.fill" : "calendar"))
                    .foregroundStyle(trip.status.color)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(trip.routeTitle)
                        .font(Theme.Font.rowTitle)
                        .lineLimit(1)
                    Text("\(trip.tripCode) · \(trip.startDate.shortDate)" + (trip.assignedVehicle.map { " · \($0.registrationNumber)" } ?? ""))
                        .font(Theme.Font.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
