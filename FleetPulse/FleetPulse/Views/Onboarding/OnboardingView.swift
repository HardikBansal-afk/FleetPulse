import SwiftUI
import SwiftData

struct OnboardingView: View {
    @Bindable var organization: Organization

    @Environment(\.modelContext) private var context
    @Query(sort: \Vehicle.registrationNumber) private var vehicles: [Vehicle]
    @Query(sort: \CrewMember.name) private var crew: [CrewMember]

    @State private var step: Step = .welcome
    @State private var showAddVehicle = false
    @State private var editingVehicle: Vehicle?
    @State private var addCrewRole: CrewRole?
    @State private var editingMember: CrewMember?

    enum Step: Int, CaseIterable {
        case welcome, vehicles, drivers, helpers, finish
    }

    private var drivers: [CrewMember] { crew.filter { $0.role == .driver } }
    private var helpers: [CrewMember] { crew.filter { $0.role == .helper } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ProgressView(value: Double(step.rawValue), total: Double(Step.allCases.count - 1))
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .accessibilityLabel("Setup progress")
                    .accessibilityValue("Step \(step.rawValue + 1) of \(Step.allCases.count)")

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch step {
                        case .welcome: welcomeStep
                        case .vehicles: vehiclesStep
                        case .drivers: crewStep(role: .driver, members: drivers)
                        case .helpers: crewStep(role: .helper, members: helpers)
                        case .finish: finishStep
                        }
                    }
                    .padding()
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }

                bottomBar
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(organization.name)
            .navigationBarTitleDisplayMode(.inline)
            .animation(.default, value: step)
            .sheet(isPresented: $showAddVehicle) { VehicleFormView() }
            .sheet(item: $editingVehicle) { vehicle in VehicleFormView(vehicle: vehicle) }
            .sheet(item: $addCrewRole) { role in CrewFormView(defaultRole: role) }
            .sheet(item: $editingMember) { member in CrewFormView(member: member) }

        }
    }

    // MARK: Steps

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeader(
                symbol: organization.businessType.symbol,
                title: "Welcome, \(organization.name)",
                subtitle: "Your account is ready. How would you like to start?"
            )

            if vehicles.isEmpty && crew.isEmpty {
                choiceCard(
                    symbol: "sparkles",
                    title: "Explore with demo data",
                    detail: "See a sample \(organization.businessType.title.lowercased()) fleet under \(organization.name): vehicles, documents, crew, trips and reports. Clear it in one tap when you're ready.",
                    isPrimary: true
                ) {
                    DemoMode.start(for: organization, in: context)
                }
            }

            choiceCard(
                symbol: "square.and.pencil",
                title: "Set up my own fleet",
                detail: "Add your vehicles with RC, insurance and PUC, then your drivers and helpers with licence, Aadhaar and photo.",
                isPrimary: false
            ) {
                move(by: 1)
            }
        }
    }

    private func choiceCard(symbol: String, title: String, detail: String, isPrimary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(isPrimary ? Color.white : Theme.accent)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(isPrimary ? Color.white : Color.primary)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(isPrimary ? Color.white.opacity(0.85) : Color.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(isPrimary ? Color.white.opacity(0.8) : Color.secondary)
                    .padding(.top, 4)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isPrimary ? Theme.accent : Theme.surface,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var vehiclesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeader(
                symbol: "truck.box.fill",
                title: "Add your vehicles",
                subtitle: "Attach the RC, insurance and pollution certificate as you add each one. They go into the vehicle's document vault."
            )

            if vehicles.isEmpty {
                emptyCard("No vehicles yet", symbol: "truck.box")
            } else {
                VStack(spacing: 0) {
                    ForEach(vehicles) { vehicle in
                        Button { editingVehicle = vehicle } label: {
                            HStack(spacing: 12) {
                                Image(systemName: vehicle.vehicleType.symbol)
                                    .foregroundStyle(.tint)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(vehicle.registrationNumber).font(.headline)
                                    Text("\(vehicle.vehicleType.rawValue) · \(vehicle.capacityDescription)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                documentStatus(missing: vehicle.missingRequiredDocuments.count, saved: vehicle.documents.count)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if vehicle.id != vehicles.last?.id { Divider() }
                    }
                }
                .cardStyle()
            }

            Button { showAddVehicle = true } label: {
                Label("Add Vehicle", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private func crewStep(role: CrewRole, members: [CrewMember]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeader(
                symbol: role.symbol,
                title: role == .driver ? "Add your drivers" : "Add helpers (optional)",
                subtitle: role == .driver
                    ? "Upload each driver's licence, Aadhaar and a photo. Drivers need a valid licence to be assigned trips."
                    : "Helpers travel with drivers. You can upload the same documents for them."
            )

            if members.isEmpty {
                emptyCard(role == .driver ? "No drivers yet" : "No helpers yet", symbol: "person.crop.circle.badge.plus")
            } else {
                VStack(spacing: 0) {
                    ForEach(members) { member in
                        Button { editingMember = member } label: {
                            HStack(spacing: 12) {
                                CrewAvatar(initials: member.initials, photoData: member.photoData, size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(member.name).font(.headline)
                                    Text(member.phone)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                documentStatus(missing: 0, saved: member.documents.count + (member.photoData == nil ? 0 : 1))
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if member.id != members.last?.id { Divider() }
                    }
                }
                .cardStyle()
            }

            Button { addCrewRole = role } label: {
                Label(role == .driver ? "Add Driver" : "Add Helper", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private var finishStep: some View {
        let missingDocs = vehicles.reduce(0) { $0 + $1.missingRequiredDocuments.count }

        return VStack(alignment: .leading, spacing: 20) {
            stepHeader(
                symbol: "checkmark.seal.fill",
                title: "You're all set",
                subtitle: "You can add or edit anything later from the Fleet and Crew tabs."
            )

            HStack(spacing: 10) {
                summaryTile("\(vehicles.count)", "Vehicles")
                summaryTile("\(drivers.count)", "Drivers")
                summaryTile("\(helpers.count)", "Helpers")
            }

            if missingDocs > 0 {
                Label("\(missingDocs) required vehicle document\(missingDocs == 1 ? " is" : "s are") still missing. You can add them from each vehicle's document vault.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.caution)
            }
            if drivers.isEmpty {
                Label("Add at least one driver before booking trips.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if step != .welcome {
            bottomButtons
        }
    }

    private var bottomButtons: some View {
        HStack {
            if step != .welcome {
                Button("Back") { move(by: -1) }
            }
            Spacer()
            primaryButton
        }
        .padding()
        .background(.bar)
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch step {
        case .welcome:
            EmptyView()
        case .vehicles:
            continueButton(hasItems: !vehicles.isEmpty)
        case .drivers:
            continueButton(hasItems: !drivers.isEmpty)
        case .helpers:
            continueButton(hasItems: !helpers.isEmpty)
        case .finish:
            Button("Go to Dashboard") {
                organization.hasCompletedOnboarding = true
                try? context.save()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private func continueButton(hasItems: Bool) -> some View {
        if hasItems {
            Button("Continue") { move(by: 1) }
                .buttonStyle(.borderedProminent)
        } else {
            Button("Skip for Now") { move(by: 1) }
                .buttonStyle(.bordered)
        }
    }

    private func move(by offset: Int) {
        if let next = Step(rawValue: step.rawValue + offset) { step = next }
    }

    // MARK: Building blocks

    private func stepHeader(symbol: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(.tint)
            Text(title)
                .font(.title2.bold())
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    private func checklistRow(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func emptyCard(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 24)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func documentStatus(missing: Int, saved: Int) -> some View {
        if missing > 0 {
            StatusBadge(text: "\(missing) missing", color: Theme.caution, symbol: "exclamationmark.triangle.fill")
        } else if saved > 0 {
            StatusBadge(text: "\(saved) file\(saved == 1 ? "" : "s")", color: Theme.good, symbol: "doc.fill")
        }
    }

    private func summaryTile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

#Preview {
    let container = SampleData.emptyPreviewContainer
    let organization = Organization(name: "Your Company", businessType: .taxi, ownerName: "Owner", email: "owner@example.com", phone: "9876543210")
    container.mainContext.insert(organization)
    return OnboardingView(organization: organization)
        .modelContainer(container)
}
