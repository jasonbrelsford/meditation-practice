import Foundation
import Observation
import StoreKit
import SwiftUI

/// What's free and what comes with Orbit Plus.
///
/// Free for everyone: Small Circulation, Standing Root, Open Sit, all of Sleep, Pandora's voice
/// (and the phone's voice), the default sound, Watch heart rate and the breathing test.
/// Orbit Plus adds the Deepening path, the four other voices, the extra sounds, Your patterns
/// and voice commands. Nothing here depends on sharing any data.
enum Plus {
    static let monthly = "com.brelsfordsoftware.meditationpractice.plus.monthly"
    static let yearly = "com.brelsfordsoftware.meditationpractice.plus.yearly"
    static let lifetime = "com.brelsfordsoftware.meditationpractice.plus.lifetime"
    static let productIDs = [monthly, yearly, lifetime]

    /// The guide voices anyone can use. The phone's own voice is free too.
    static let freeVoices: Set<String> = ["pandora"]
    /// The background sounds anyone can use: the default mix.
    static let freeLayers: Set<SoundLayer> = SoundLayer.defaults

    static let privacyURL = URL(string: "https://github.com/jasonbrelsford/meditation-practice/blob/main/docs/PRIVACY.md")!
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    private static let key = "orbitPlusActive"

    /// Whether Orbit Plus is active, as last confirmed by the App Store on this phone.
    static var isActive: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func allows(voice id: String, plus: Bool = isActive) -> Bool {
        plus || freeVoices.contains(id)
    }

    static func allows(_ layer: SoundLayer, plus: Bool = isActive) -> Bool {
        plus || freeLayers.contains(layer)
    }

    /// The chosen sounds, less any that need Orbit Plus when it isn't active.
    static func allowedLayers(_ layers: Set<SoundLayer>, plus: Bool = isActive) -> Set<SoundLayer> {
        plus ? layers : layers.intersection(freeLayers)
    }
}

/// Buys and checks Orbit Plus through the App Store.
@MainActor
@Observable
final class OrbitStore {
    static let shared = OrbitStore()

    private(set) var products: [Product] = []
    private(set) var isPlus = Plus.isActive
    private(set) var loading = false
    private(set) var loadFailed = false
    private(set) var purchasing: String?

    @ObservationIgnored private var updates: Task<Void, Never>?

    init() {
        // Purchases made on another device, renewals, refunds and Ask to Buy approvals arrive here.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
    }

    func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let found = try await Product.products(for: Plus.productIDs)
            products = Plus.productIDs.compactMap { id in found.first { $0.id == id } }
            loadFailed = products.isEmpty
        } catch {
            loadFailed = products.isEmpty
        }
        await refresh()
    }

    /// Ask the App Store which purchases are active now.
    func refresh() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               Plus.productIDs.contains(transaction.productID),
               transaction.revocationDate == nil {
                active = true
            }
        }
        isPlus = active
        Plus.isActive = active
    }

    /// Buy a plan. Returns a message to show when it didn't go through, or nil.
    func buy(_ product: Product) async -> String? {
        purchasing = product.id
        defer { purchasing = nil }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    return "The App Store couldn't confirm that purchase, so nothing was unlocked."
                }
                await transaction.finish()
                await refresh()
                return nil
            case .pending:
                return "The purchase is waiting for approval. Orbit Plus turns on once it's approved."
            case .userCancelled:
                return nil
            @unknown default:
                return nil
            }
        } catch {
            return "The purchase didn't go through: \(error.localizedDescription)"
        }
    }

    /// Restore purchases made with this Apple ID.
    func restore() async -> String? {
        do {
            try await AppStore.sync()
        } catch {
            return "The App Store couldn't restore purchases just now: \(error.localizedDescription)"
        }
        await refresh()
        return isPlus ? nil : "No Orbit Plus purchase was found for this Apple ID."
    }
}

/// The Orbit Plus screen: what it adds, the three plans, and restore.
struct PlusView: View {
    private var store: OrbitStore { OrbitStore.shared }
    @State private var message: String?
    @State private var manage = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Orbit Plus").font(.title2.weight(.semibold))
                    Text("Everything in Orbit stays free: Small Circulation, Standing Root, Open Sit, Sleep, Pandora's voice, the default sound, Apple Watch heart rate and the breathing test. Orbit Plus adds:")
                        .foregroundStyle(.secondary)
                }
                Label("The Deepening path: seven guided sits that build on each other", systemImage: "stairs")
                Label("Four more guide voices: Athena, Pluto, Odysseus and Draco", systemImage: "person.wave.2")
                Label("More sounds: waves, rain, drops, bowls, wind, low hum and the breath pacer", systemImage: "waveform")
                Label("Your patterns: what goes with your better sits", systemImage: "chart.xyaxis.line")
                Label("Voice commands during a sit", systemImage: "mic")
            }

            if store.isPlus {
                Section {
                    Label("Orbit Plus is on. Thank you.", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.tint)
                    Button("Manage subscription") { manage = true }
                }
            } else {
                Section {
                    if store.products.isEmpty {
                        if store.loading {
                            ProgressView()
                        } else {
                            Text("Orbit Plus can't be bought just now. Check your connection and try again.")
                                .foregroundStyle(.secondary)
                            Button("Try again") { Task { await store.load() } }
                        }
                    }
                    ForEach(store.products, id: \.id) { product in
                        Button {
                            Task { message = await store.buy(product) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Self.title(for: product)).foregroundStyle(.primary)
                                    Text(Self.note(for: product)).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if store.purchasing == product.id {
                                    ProgressView()
                                } else {
                                    Text(product.displayPrice).font(.headline)
                                }
                            }
                        }
                        .disabled(store.purchasing != nil)
                    }
                } footer: {
                    Text("The monthly and yearly plans renew automatically until you cancel, and are charged to your Apple ID. Cancel at least 24 hours before the end of a period to stop the next charge, in Settings > your name > Subscriptions. The one-time purchase never renews.")
                }
            }

            Section {
                Button("Restore purchases") {
                    Task { message = await store.restore() }
                }
                Link("Terms of use", destination: Plus.termsURL)
                Link("Privacy policy", destination: Plus.privacyURL)
            }
        }
        .navigationTitle("Orbit Plus")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.load() }
        .manageSubscriptionsSheet(isPresented: $manage)
        .alert("Orbit Plus", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    static func title(for product: Product) -> String {
        switch product.id {
        case Plus.monthly: return "Monthly"
        case Plus.yearly: return "Yearly"
        default: return "Once, for good"
        }
    }

    static func note(for product: Product) -> String {
        switch product.id {
        case Plus.monthly: return "Renews every month"
        case Plus.yearly: return "Renews every year"
        default: return "Pay once, no renewals"
        }
    }
}

/// A row that opens its destination with Orbit Plus, or the Orbit Plus screen without it.
struct PlusLink<Content: View, Destination: View>: View {
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Content
    private var store: OrbitStore { OrbitStore.shared }

    var body: some View {
        NavigationLink {
            if store.isPlus { destination() } else { PlusView() }
        } label: {
            HStack {
                label()
                if !store.isPlus {
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Orbit Plus")
                }
            }
        }
    }
}
