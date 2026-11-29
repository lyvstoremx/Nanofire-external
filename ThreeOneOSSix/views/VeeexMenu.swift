//
//  VeeexMenu.swift
//  Nanofire
//
//  Puerta de key y menú de parches sobre el motor de 3106.
//

import SwiftUI
import AVFoundation
import AudioToolbox

// MARK: - Tema

enum VeeexTheme {
    static let background = Color(red: 0.02, green: 0.03, blue: 0.05)
    static let surface = Color(red: 0.06, green: 0.08, blue: 0.12)
    static let accent = Color(red: 0.13, green: 0.58, blue: 1.0)
    static let textSecondary = Color(white: 0.62)
}

enum VeeexSound {
    private static var player: AVAudioPlayer?

    static func play(_ name: String) {
        for ext in ["mp3", "m4a", "caf", "wav", "aiff"] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) {
                player = try? AVAudioPlayer(contentsOf: url)
                player?.play()
                return
            }
        }
        AudioServicesPlaySystemSound(name == "on" ? 1104 : 1105)
    }
}

// MARK: - Keys

enum VeeexKey {
    static let master = "LEVIADMIN"
    private static let pattern = #"^NANO-[A-Z0-9]{4}-[A-Z0-9]{4}$"#

    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    static func isValidFormat(_ key: String) -> Bool {
        let value = normalize(key)
        if value == master { return true }
        return value.range(of: pattern, options: .regularExpression) != nil
    }
}

// MARK: - Catálogo

enum VeeexAim: String, CaseIterable, Identifiable, Hashable {
    case cuello, head, drag, pecho
    case cuelloAntena = "cuello_antena"
    case headAntena = "head_antena"
    case dragAntena = "drag_antena"
    case pechoAntena = "pecho_antena"

    var id: String { rawValue }
    var hasAntenna: Bool { rawValue.hasSuffix("_antena") }
    var packageName: String { "aim_" + rawValue }

    var label: String {
        switch self {
        case .cuello, .cuelloAntena: return "Cuello"
        case .head, .headAntena: return "Cabeza"
        case .drag, .dragAntena: return "Arrastre"
        case .pecho, .pechoAntena: return "Pecho"
        }
    }

    static var withoutAntenna: [VeeexAim] { allCases.filter { !$0.hasAntenna } }
    static var withAntenna: [VeeexAim] { allCases.filter { $0.hasAntenna } }
}

enum VeeexHolo: String, CaseIterable, Identifiable, Hashable {
    case armas, personajes

    var id: String { rawValue }
    var packageName: String { "holo_" + rawValue }
    var label: String { self == .armas ? "Armas" : "Personajes" }
}

enum VeeexError: LocalizedError {
    case missingPackage(String)
    case nothingSelected

    var errorDescription: String? {
        switch self {
        case .missingPackage(let name):
            return "Falta el parche \(name) dentro de la app."
        case .nothingSelected:
            return "Selecciona al menos una opción."
        }
    }
}

// MARK: - Composición

enum VeeexComposer {
    static let packagePassword = "9"
    static let projectID = UUID(uuidString: "B7C1D2E3-4F50-4A61-8B72-C3D4E5F60718")!
    static let folder = "Patches"

    static func packageURL(_ name: String) throws -> URL {
        guard let url = Bundle.main.url(
            forResource: name,
            withExtension: "3106",
            subdirectory: folder
        ) else {
            throw VeeexError.missingPackage(name)
        }
        return url
    }

    static func build(aim: VeeexAim?, holos: Set<VeeexHolo>) throws -> PatchProject {
        var names: [String] = []
        if let aim { names.append(aim.packageName) }
        names.append(contentsOf: VeeexHolo.allCases
            .filter { holos.contains($0) }
            .map(\.packageName))
        guard !names.isEmpty else { throw VeeexError.nothingSelected }

        var directories: [PatchDirectory] = []
        var rules: [PatchRule] = []
        var seenTargets = Set<String>()

        for name in names {
            let data = try Data(contentsOf: try packageURL(name))
            let summary = try PatchPackageCodec.inspect(data)

            let contentKey: Data
            if let cached = try PatchKeyStore.load(for: summary) {
                contentKey = cached
            } else {
                let unlocked = try PatchPackageCodec.decode(data, password: packagePassword)
                try PatchKeyStore.store(unlocked.contentKey, for: summary)
                contentKey = unlocked.contentKey
            }

            let decoded = try PatchPackageCodec.decode(data, contentKey: contentKey)

            for directory in decoded.project.directories {
                let target = "D\0\(directory.bundleID)\0\(directory.relativePath)"
                guard seenTargets.insert(target).inserted else { continue }
                directories.append(PatchDirectory(
                    bundleID: directory.bundleID,
                    relativePath: directory.relativePath
                ))
            }

            for rule in decoded.project.rules {
                let target = "R\0\(rule.bundleID)\0\(rule.relativePath)"
                guard seenTargets.insert(target).inserted else { continue }
                rules.append(PatchRule(
                    bundleID: rule.bundleID,
                    relativePath: rule.relativePath,
                    replacementFilename: rule.replacementFilename,
                    replacementData: rule.replacementData
                ))
            }
        }

        let project = PatchProject(
            id: projectID,
            name: "Nanofire",
            author: "lyvstoremx",
            directories: directories,
            rules: rules
        )
        try PatchPackageCodec.validate(project)
        return project
    }
}

// MARK: - Ejecución

enum VeeexRunner {
    static func activeReceipt() -> PatchTransactionReceipt? {
        DevicePatchService.latestReceipt(projectID: VeeexComposer.projectID)
    }

    static func restore(_ receipt: PatchTransactionReceipt) throws {
        do {
            try DevicePatchService.restore(receipt: receipt)
        } catch PatchPackageError.restoreTargetsChanged(_) {
            try DevicePatchService.restore(receipt: receipt, allowChangedTargets: true)
        }
    }

    static func apply(aim: VeeexAim?, holos: Set<VeeexHolo>) throws {
        if let receipt = activeReceipt() { try restore(receipt) }
        let project = try VeeexComposer.build(aim: aim, holos: holos)
        _ = try DevicePatchService.apply(project: project)
    }
}

// MARK: - Piezas compartidas

struct VeeexLogo: View {
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 4 : 10) {
            Text("CREADOR LEVI")
                .font(.system(size: 8, weight: .semibold))
                .tracking(3.5)
                .foregroundStyle(VeeexTheme.textSecondary)

            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 7) {
                    Text("NANO").foregroundStyle(.white)
                    Text("FIRE").foregroundStyle(VeeexTheme.accent)
                }
                .font(.system(size: compact ? 25 : 40, weight: .black, design: .rounded))
                .italic()
                .shadow(color: VeeexTheme.accent.opacity(0.55), radius: compact ? 6 : 14)

                Text("IOS")
                    .font(.system(size: compact ? 9 : 12, weight: .heavy))
                    .tracking(1)
                    .foregroundStyle(VeeexTheme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .overlay(Capsule().stroke(VeeexTheme.accent.opacity(0.8), lineWidth: 1))
            }
        }
    }
}

struct VeeexContacts: View {
    var body: some View {
        VStack(spacing: 8) {
            contact(
                icon: "phone.fill",
                title: "WhatsApp",
                detail: "+1 809 798 0698",
                url: "https://wa.me/18097980698"
            )
            contact(
                icon: "play.rectangle.fill",
                title: "TikTok",
                detail: "@leandro_vip7",
                url: "https://www.tiktok.com/@leandro_vip7"
            )
        }
    }

    private func contact(icon: String, title: String, detail: String, url: String) -> some View {
        Button {
            if let target = URL(string: url) {
                UIApplication.shared.open(target)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(VeeexTheme.accent)
                Text(title)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                Spacer()
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(VeeexTheme.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(VeeexTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(VeeexTheme.accent.opacity(0.22), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct VeeexSection<Content: View>: View {
    let title: String
    let subtitle: String?
    let content: Content

    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(.white)
                Spacer()
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(VeeexTheme.textSecondary)
                }
            }
            VStack(alignment: .leading, spacing: 2) { content }
                .padding(14)
                .background(VeeexTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(VeeexTheme.accent.opacity(0.18), lineWidth: 1)
                )
        }
    }
}

// MARK: - Puerta

struct VeeexRootView: View {
    @AppStorage("veeex.key") private var storedKey = ""

    var body: some View {
        ZStack {
            VeeexTheme.background.ignoresSafeArea()
            if VeeexKey.isValidFormat(storedKey) {
                VeeexMenuView { storedKey = "" }
            } else {
                VeeexKeyView { storedKey = $0 }
            }
        }
        .tint(VeeexTheme.accent)
        .preferredColorScheme(.dark)
    }
}

struct VeeexKeyView: View {
    var onActivate: (String) -> Void

    @State private var key = ""
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                Spacer(minLength: 44)
                VeeexLogo()

                VStack(spacing: 10) {
                    TextField("NANO-XXXX-XXXX", text: $key)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(14)
                        .background(VeeexTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(VeeexTheme.accent.opacity(0.4), lineWidth: 1)
                        )
                        .onChange(of: key) { newValue in
                            let normalized = VeeexKey.normalize(newValue)
                            if normalized != newValue { key = normalized }
                            error = nil
                        }

                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button(action: activate) {
                        Text("ACTIVAR")
                            .font(.system(size: 15, weight: .bold))
                            .tracking(2)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(VeeexTheme.accent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .shadow(color: VeeexTheme.accent.opacity(0.45), radius: 14)
                    }
                    .buttonStyle(.plain)
                }

                VeeexContacts()
                Spacer(minLength: 24)
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func activate() {
        let value = VeeexKey.normalize(key)
        guard VeeexKey.isValidFormat(value) else {
            error = "Key inválida"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        VeeexSound.play("on")
        onActivate(value)
    }
}

// MARK: - Menú

struct VeeexMenuView: View {
    var onExit: () -> Void

    @AppStorage("veeex.aim") private var aimRaw = ""
    @AppStorage("veeex.holoArmas") private var holoArmas = false
    @AppStorage("veeex.holoPersonajes") private var holoPersonajes = false

    @State private var busy = false
    @State private var status: String?
    @State private var errorText: String?
    @State private var applied = false
    @State private var showTools = false

    private var aim: VeeexAim? { VeeexAim(rawValue: aimRaw) }

    private var holos: Set<VeeexHolo> {
        var set = Set<VeeexHolo>()
        if holoArmas { set.insert(.armas) }
        if holoPersonajes { set.insert(.personajes) }
        return set
    }

    private var hasSelection: Bool { aim != nil || !holos.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VeeexLogo(compact: true)
                        .frame(maxWidth: .infinity)

                    statusBar

                    VeeexSection(title: "AIMBOT", subtitle: "solo uno a la vez") {
                        ForEach(VeeexAim.withoutAntenna) { row(for: $0) }
                    }
                    VeeexSection(title: "AIMBOT CON ANTENA", subtitle: "reemplaza al anterior") {
                        ForEach(VeeexAim.withAntenna) { row(for: $0) }
                    }
                    VeeexSection(title: "HOLOGRAMAS", subtitle: "se pueden mezclar") {
                        holoRow("Armas", isOn: $holoArmas)
                        holoRow("Personajes", isOn: $holoPersonajes)
                    }

                    actions

                    if let status {
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(VeeexTheme.textSecondary)
                    }

                    VeeexContacts()
                        .padding(.top, 4)

                    Text("Cierra Free Fire antes de aplicar o restaurar.")
                        .font(.system(size: 10))
                        .foregroundStyle(VeeexTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(20)
            }
            .background(VeeexTheme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Salir", action: onExit)
                        .font(.footnote)
                        .foregroundStyle(VeeexTheme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showTools = true } label: {
                        Image(systemName: "wrench.and.screwdriver")
                            .foregroundStyle(VeeexTheme.accent)
                    }
                }
            }
            .toolbarBackground(VeeexTheme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .fullScreenCover(isPresented: $showTools) { ContentView() }
            .onAppear { applied = VeeexRunner.activeReceipt() != nil }
            .alert("Error", isPresented: Binding(
                get: { errorText != nil },
                set: { if !$0 { errorText = nil } }
            )) {
                Button("Cerrar", role: .cancel) { errorText = nil }
            } message: {
                Text(errorText ?? "")
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(applied ? Color.green : VeeexTheme.accent)
                .frame(width: 7, height: 7)
                .shadow(color: (applied ? Color.green : VeeexTheme.accent).opacity(0.8), radius: 6)
            Text(applied ? "PARCHE APLICADO" : "SIN PARCHE")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(applied ? Color.green : VeeexTheme.textSecondary)
            Spacer()
        }
        .padding(.horizontal, 2)
    }

    private func row(for option: VeeexAim) -> some View {
        Button {
            aimRaw = (aim == option) ? "" : option.rawValue
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: aim == option ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(aim == option ? VeeexTheme.accent : VeeexTheme.textSecondary)
                Text(option.label)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                Spacer()
                if option.hasAntenna {
                    Text("ANTENA")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(VeeexTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .overlay(Capsule().stroke(VeeexTheme.accent.opacity(0.5), lineWidth: 1))
                }
            }
            .contentShape(Rectangle())
            .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
    }

    private func holoRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
        }
        .tint(VeeexTheme.accent)
        .padding(.vertical, 5)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button(action: runApply) {
                HStack(spacing: 8) {
                    if busy { ProgressView().tint(.white) }
                    Text("APLICAR")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(2)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(hasSelection && !busy ? VeeexTheme.accent : Color(white: 0.28))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(
                    color: hasSelection && !busy ? VeeexTheme.accent.opacity(0.45) : .clear,
                    radius: 14
                )
            }
            .buttonStyle(.plain)
            .disabled(!hasSelection || busy)

            Button(action: runRestore) {
                Text("RESTAURAR ORIGINALES")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(1.5)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(VeeexTheme.surface)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(VeeexTheme.accent.opacity(0.3), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(busy || !applied)
        }
    }

    private func runApply() {
        let aimValue = aim
        let holoValue = holos
        run("Aplicando…") {
            try VeeexRunner.apply(aim: aimValue, holos: holoValue)
            VeeexSound.play("on")
        }
    }

    private func runRestore() {
        run("Restaurando…") {
            guard let receipt = VeeexRunner.activeReceipt() else { return }
            try VeeexRunner.restore(receipt)
            VeeexSound.play("off")
        }
    }

    private func run(_ label: String, _ work: @escaping () throws -> Void) {
        busy = true
        errorText = nil
        status = label
        Task.detached(priority: .userInitiated) {
            do {
                try work()
                let active = await MainActor.run { VeeexRunner.activeReceipt() != nil }
                await MainActor.run {
                    busy = false
                    applied = active
                    status = "Listo"
                }
            } catch {
                await MainActor.run {
                    busy = false
                    status = nil
                    errorText = error.localizedDescription
                }
            }
        }
    }
}
