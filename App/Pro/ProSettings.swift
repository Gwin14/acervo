import AcervoDesign
import AcervoKit
import SwiftUI

/// Addresses shown in the settings, in the offer and in the store.
enum AppInfo {
    private static let site = "https://gwin14.github.io/acervo"
    private static var folder: String { Bundle.main.preferredLocalizations.first?.hasPrefix("pt") == true ? "pt" : "en" }
    static var privacy: URL { URL(string: "\(site)/\(folder)/privacy.html")! }
    static var support: URL { URL(string: "\(site)/\(folder)/support.html")! }
    static let review = URL(string: "https://apps.apple.com/app/id6853784832?action=write-review")!
}

/// The plan in the settings: what is in use while free, when it renews while Pro.
struct ProSettings: View {
    @Environment(AppModel.self) private var app
    @State private var wall: ProFeature?
    @State private var message: String?
    @State private var isRestoring = false

    var body: some View {
        Section {
            if app.pro.isActive {
                HStack(spacing: 14) {
                    DateStamp(date: app.preferences.memberSince, label: "Pro", diameter: 54)
                    VStack(alignment: .leading, spacing: 2) { Text("Acervo Pro").font(.headline); Text(status).font(.subheadline).foregroundStyle(Ink.quiet) }
                }
                .padding(.vertical, 4)
                if app.pro.membership?.period != .lifetime { Button("Gerenciar assinatura") { Task { await app.pro.manage() } } }
            } else {
                Button { wall = .library } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Conhecer o Acervo Pro").font(.headline).foregroundStyle(.primary)
                            Text("\(app.library.ownedCollectionCount) de \(Access.freeCollections) coleções e \(app.library.feeds().count) de \(Access.freeFeeds) feeds grátis em uso").font(.subheadline).foregroundStyle(Ink.quiet)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle()).padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("openPaywall")
                Button("Restaurar compras") {
                    isRestoring = true
                    Task {
                        switch await app.pro.restore() {
                        case .unlocked: message = nil; Haptic.success.play()
                        case .failed(let why): message = why
                        default: message = String(localized: "Não encontramos uma compra nesta conta da App Store.")
                        }
                        isRestoring = false
                    }
                }
                .disabled(isRestoring)
            }
        } footer: { if let message { Text(message) } }
        .paywall($wall)
    }

    private var status: String {
        guard let m = app.pro.membership else { return String(localized: "Obrigado por apoiar o Acervo") }
        guard m.period != .lifetime, let d = m.expires?.formatted(date: .long, time: .omitted) else { return String(localized: "Seu para sempre") }
        if m.isTrial { return m.renews ? String(localized: "Teste grátis até \(d)") : String(localized: "Teste até \(d), sem renovação") }
        return m.renews ? String(localized: "Renova em \(d)") : String(localized: "Vale até \(d)")
    }
}

struct AboutSettings: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Section {
            Button("Avaliar o Acervo") { app.openLink(AppInfo.review) }
            Button("Ajuda e contato") { app.openLink(AppInfo.support) }
            Button("Privacidade") { app.openLink(AppInfo.privacy) }
            Button("Termos de uso") { app.openLink(Pro.terms) }
        }
    }
}
