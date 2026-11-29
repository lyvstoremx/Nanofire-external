//
//  VeeexMenu.swift
//  Nanofire
//
//  Puerta de key y menú de parches sobre el motor de 3106.
//

import SwiftUI
import UIKit
import ObjectiveC
import CryptoKit
import Security
import AVFoundation
import AudioToolbox

// MARK: - Tema

enum VeeexTheme {
    static let background = Color(red: 0.02, green: 0.03, blue: 0.05)
    static let surface = Color(red: 0.06, green: 0.08, blue: 0.12)
    static let accent = Color(red: 0.13, green: 0.58, blue: 1.0)
    static let textSecondary = Color(white: 0.62)
    static let good = Color(red: 0.20, green: 0.85, blue: 0.45)
    static let bad = Color(red: 1.0, green: 0.32, blue: 0.32)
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

// MARK: - Lanzador

enum VeeexLauncher {
    static let freeFireBundleID = "com.dts.freefireth"

    @discardableResult
    static func openFreeFire() -> Bool {
        if openWithWorkspace(bundleID: freeFireBundleID) { return true }
        if let url = URL(string: "freefire://") {
            UIApplication.shared.open(url)
            return true
        }
        return false
    }

    private static func openWithWorkspace(bundleID: String) -> Bool {
        guard let cls: AnyObject = NSClassFromString("LSApplicationWorkspace") else { return false }
        guard let workspace = cls.perform?(NSSelectorFromString("defaultWorkspace"))?
            .takeUnretainedValue() else { return false }
        _ = workspace.perform?(
            NSSelectorFromString("openApplicationWithBundleID:"),
            with: bundleID as NSString
        )
        return true
    }
}

// MARK: - Huella del dispositivo

enum VeeexHWID {
    private static let service = "com.lyvstoremx.nanofire.hwid"
    private static let account = "device"

    static var value: String {
        let base = storedUUID() ?? createUUID()
        let vendor = UIDevice.current.identifierForVendor?.uuidString ?? ""
        let raw = [base, vendor, AppInfo.machineName, UIDevice.current.systemVersion]
            .joined(separator: "|")
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func storedUUID() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var output: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &output) == errSecSuccess,
              let data = output as? Data,
              let value = String(data: data, encoding: .utf8) else { return nil }
        return value
    }

    private static func createUUID() -> String {
        let value = UUID().uuidString
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
        return value
    }
}

// MARK: - Servidor

enum VeeexAuth {
    static let endpoint = URL(string: "https://nanofire-keys.lyvstoremxweb.workers.dev/validate")!
    static let appSecret = "NANO-8471-KQ2M"

    struct Outcome {
        let ok: Bool
        let expiresAt: Double?
        let message: String
    }

    static func check(_ key: String) async -> Outcome {
        let normalized = VeeexKey.normalize(key)
        if normalized == VeeexKey.master {
            return Outcome(ok: true, expiresAt: 0, message: "")
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(appSecret, forHTTPHeaderField: "x-app-secret")
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: ["key": normalized, "hwid": VeeexHWID.value]
        )

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return Outcome(ok: false, expiresAt: nil, message: "Respuesta inválida")
            }
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if http.statusCode == 200, (body["ok"] as? Bool) == true {
                let expiry = ((body["expiresAt"] as? NSNumber)?.doubleValue ?? 0) / 1000
                return Outcome(ok: true, expiresAt: expiry, message: "")
            }
            return Outcome(ok: false, expiresAt: nil, message: reason(body["reason"] as? String))
        } catch {
            return Outcome(ok: false, expiresAt: nil, message: "Sin conexión")
        }
    }

    private static func reason(_ value: String?) -> String {
        switch value {
        case "unknown": return "Key inválida"
        case "expired": return "Key vencida"
        case "device_mismatch": return "Key en otro dispositivo"
        case "unauthorized": return "App no autorizada"
        default: return "No se pudo validar"
        }
    }
}

// MARK: - Soporte

enum VeeexSupport {
    static let rangeText = "iOS 17.0 a 27.2.1"
    private static let minimumMajor = 17
    private static let maximumMajor = 27
    private static let maximumMinor = 2
    private static let maximumPatch = 1

    static var isSupported: Bool {
        let v = AppInfo.versionTuple
        if v.major < minimumMajor { return false }
        if v.major > maximumMajor { return false }
        if v.major == maximumMajor {
            if v.minor > maximumMinor { return false }
            if v.minor == maximumMinor && v.patch > maximumPatch { return false }
        }
        return true
    }

    static var currentText: String {
        "iOS \(AppInfo.osVersion)"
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

    static func isActive(_ key: String, expiry: Double) -> Bool {
        guard isValidFormat(key) else { return false }
        if normalize(key) == master { return true }
        return expiry > Date().timeIntervalSince1970
    }

    static func remainingText(_ expiry: Double) -> String {
        if expiry <= 0 { return "Permanente" }
        let left = Int(expiry - Date().timeIntervalSince1970)
        if left <= 0 { return "Vencida" }
        let days = left / 86400
        let hours = (left % 86400) / 3600
        let minutes = (left % 3600) / 60
        let seconds = left % 60
        if days > 0 { return "\(days)d \(hours)h \(minutes)m" }
        return String(format: "%02dh %02dm %02ds", hours, minutes, seconds)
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
        case .drag, .dragAntena: return "Drag"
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

struct VeeexSupportBadge: View {
    var body: some View {
        let ok = VeeexSupport.isSupported
        return HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.seal.fill" : "xmark.seal.fill")
                .foregroundStyle(ok ? VeeexTheme.good : VeeexTheme.bad)
            VStack(alignment: .leading, spacing: 1) {
                Text(ok ? "Soportado" : "No soportado")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(ok ? VeeexTheme.good : VeeexTheme.bad)
                Text(ok ? "Tu \(VeeexSupport.currentText) está dentro del rango" : "Solo \(VeeexSupport.rangeText) · tienes \(VeeexSupport.currentText)")
                    .font(.system(size: 10))
                    .foregroundStyle(VeeexTheme.textSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(VeeexTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke((ok ? VeeexTheme.good : VeeexTheme.bad).opacity(0.35), lineWidth: 1)
        )
    }
}

struct VeeexCountdown: View {
    let expiry: Double
    var size: CGFloat = 11

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { _ in
            Text(VeeexKey.remainingText(expiry))
                .font(.system(size: size, weight: .bold, design: .monospaced))
                .foregroundStyle(expiry <= 0 ? VeeexTheme.good : VeeexTheme.accent)
        }
    }
}

// MARK: - Raíz

struct VeeexRootView: View {
    @AppStorage("veeex.key") private var storedKey = ""
    @AppStorage("veeex.expiry") private var expiryStamp = 0.0
    @State private var showKeyScreen = false

    private var isActive: Bool {
        VeeexKey.isActive(storedKey, expiry: expiryStamp)
    }

    var body: some View {
        ZStack {
            VeeexTheme.background.ignoresSafeArea()
            if isActive && !showKeyScreen {
                VeeexMenuView { showKeyScreen = true }
            } else {
                VeeexKeyView(
                    storedKey: storedKey,
                    expiry: expiryStamp,
                    onSave: save,
                    onDelete: delete,
                    onEnter: enter
                )
            }
        }
        .tint(VeeexTheme.accent)
        .preferredColorScheme(.dark)
        .task { await revalidate() }
    }

    private func revalidate() async {
        guard !storedKey.isEmpty else { return }
        let outcome = await VeeexAuth.check(storedKey)
        await MainActor.run {
            if outcome.ok {
                if let expiry = outcome.expiresAt { expiryStamp = expiry }
            } else if outcome.message != "Sin conexión" {
                delete()
                showKeyScreen = true
            }
        }
    }

    private func save(_ key: String, _ expiry: Double) {
        storedKey = key
        expiryStamp = expiry
        showKeyScreen = false
    }

    private func delete() {
        storedKey = ""
        expiryStamp = 0
    }

    private func enter() {
        showKeyScreen = false
    }
}

struct VeeexKeyView: View {
    var storedKey: String
    var expiry: Double
    var onSave: (String, Double) -> Void
    var onDelete: () -> Void
    var onEnter: () -> Void

    @State private var key = ""
    @State private var error: String?
    @State private var busy = false

    private var hasStored: Bool { !storedKey.isEmpty }
    private var storedActive: Bool { VeeexKey.isActive(storedKey, expiry: expiry) }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Spacer(minLength: 36)
                VeeexLogo()
                VeeexSupportBadge()

                if hasStored {
                    savedPanel
                } else {
                    editor
                }

                VeeexContacts()
                Spacer(minLength: 20)
            }
            .padding(22)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { key = storedKey }
    }

    private var savedPanel: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: storedActive ? "key.fill" : "key.slash.fill")
                    .foregroundStyle(storedActive ? VeeexTheme.good : VeeexTheme.bad)
                Text(storedKey)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.white)
                Spacer()
            }

            HStack(spacing: 6) {
                Text(storedActive ? "Vence en" : "Vencida")
                    .font(.system(size: 10))
                    .foregroundStyle(VeeexTheme.textSecondary)
                VeeexCountdown(expiry: expiry)
                Spacer()
            }

            if storedActive {
                Button(action: onEnter) {
                    Text("ENTRAR")
                        .font(.system(size: 14, weight: .bold))
                        .tracking(2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(VeeexTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(color: VeeexTheme.accent.opacity(0.45), radius: 12)
                }
                .buttonStyle(.plain)
            }

            Button(action: onDelete) {
                Text("ELIMINAR KEY")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(1.5)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(VeeexTheme.surface)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(VeeexTheme.bad.opacity(0.4), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(VeeexTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(VeeexTheme.accent.opacity(0.2), lineWidth: 1)
        )
    }

    private var editor: some View {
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
                    .foregroundStyle(VeeexTheme.bad)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button(action: save) {
                HStack(spacing: 8) {
                    if busy { ProgressView().tint(.white) }
                    Text("GUARDAR KEY")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(2)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(VeeexTheme.accent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(color: VeeexTheme.accent.opacity(0.45), radius: 14)
            }
            .buttonStyle(.plain)
            .disabled(busy)
        }
    }

    private func save() {
        let value = VeeexKey.normalize(key)
        guard VeeexKey.isValidFormat(value) else {
            error = "Key inválida"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        busy = true
        error = nil
        Task {
            let outcome = await VeeexAuth.check(value)
            await MainActor.run {
                busy = false
                if outcome.ok {
                    VeeexSound.play("on")
                    onSave(value, outcome.expiresAt ?? 0)
                } else {
                    error = outcome.message
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}

// MARK: - Menú

struct VeeexMenuView: View {
    var onExit: () -> Void

    @AppStorage("veeex.key") private var storedKey = ""
    @AppStorage("veeex.expiry") private var expiryStamp = 0.0
    @AppStorage("veeex.aim") private var aimRaw = ""
    @AppStorage("veeex.holoArmas") private var holoArmas = false
    @AppStorage("veeex.holoPersonajes") private var holoPersonajes = false

    @State private var busy = false
    @State private var status: String?
    @State private var errorText: String?
    @State private var applied = false
    @State private var showDone = false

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

                    licenseBar
                    statusBar

                    VeeexSection(title: "AIMBOT", subtitle: "solo uno a la vez") {
                        ForEach(VeeexAim.withoutAntenna) { aimRow($0) }
                    }
                    VeeexSection(title: "AIMBOT CON ANTENA", subtitle: "reemplaza al anterior") {
                        ForEach(VeeexAim.withAntenna) { aimRow($0) }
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
            .overlay {
                if showDone {
                    doneBadge
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Salir", action: onExit)
                        .font(.footnote)
                        .foregroundStyle(VeeexTheme.textSecondary)
                }
            }
            .toolbarBackground(VeeexTheme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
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

    private var doneBadge: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(VeeexTheme.good)
                .shadow(color: VeeexTheme.good.opacity(0.9), radius: 22)
            Text("LISTO")
                .font(.system(size: 32, weight: .black))
                .tracking(5)
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 38)
        .padding(.vertical, 30)
        .background(
            RoundedRectangle(cornerRadius: 26)
                .fill(VeeexTheme.surface.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26)
                .stroke(VeeexTheme.good, lineWidth: 2)
        )
        .shadow(color: VeeexTheme.good.opacity(0.55), radius: 34)
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }

    private var licenseBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .font(.system(size: 10))
                .foregroundStyle(VeeexTheme.accent)
            Text(storedKey)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(VeeexTheme.textSecondary)
                .lineLimit(1)
            Spacer()
            VeeexCountdown(expiry: expiryStamp, size: 10)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(VeeexTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private var statusBar: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(applied ? VeeexTheme.good : VeeexTheme.accent)
                .frame(width: 7, height: 7)
                .shadow(color: (applied ? VeeexTheme.good : VeeexTheme.accent).opacity(0.8), radius: 6)
            Text(applied ? "PARCHE APLICADO" : "SIN PARCHE")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(applied ? VeeexTheme.good : VeeexTheme.textSecondary)
            Spacer()
        }
        .padding(.horizontal, 2)
    }

    private func aimRow(_ option: VeeexAim) -> some View {
        Toggle(isOn: Binding(
            get: { aim == option },
            set: { isOn in
                aimRaw = isOn ? option.rawValue : ""
                UISelectionFeedbackGenerator().selectionChanged()
            }
        )) {
            HStack(spacing: 8) {
                Text(option.label)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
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
        }
        .tint(VeeexTheme.accent)
        .padding(.vertical, 5)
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

            Button {
                VeeexSound.play("on")
                VeeexLauncher.openFreeFire()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12))
                    Text("ABRIR FREE FIRE")
                        .font(.system(size: 13, weight: .bold))
                        .tracking(1.5)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(VeeexTheme.surface)
                .foregroundStyle(VeeexTheme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(VeeexTheme.accent.opacity(0.55), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .disabled(busy)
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
                    status = nil
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.7)) {
                        showDone = true
                    }
                }
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.25)) {
                        showDone = false
                    }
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
