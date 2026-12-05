// CephControl for macOS - menu-bar app: cluster health (`ceph health` over SSH), every dataset the Samba gateway
// offers, Map / Un-map under /Volumes, and "On login" choices.
// Settings: ~/Library/Application Support/CephControl/settings.json (see settings.example.json).
// The SMB password lives in the login Keychain (internet password for the gateway), never in a file.
// Build: build.sh next to this file.
import SwiftUI
import AppKit

let supportDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CephControl")
let configURL = supportDir.appendingPathComponent("config.json")
struct Settings: Codable { var nasHost = "192.168.1.55"; var smbUser = "ceph"; var clusterHost = ""; var sshKey = "~/.ssh/id_ed25519"; var clusterName = "Ceph" }
let settings: Settings = {
    guard let d = try? Data(contentsOf: supportDir.appendingPathComponent("settings.json")),
          let s = try? JSONDecoder().decode(Settings.self, from: d) else { return Settings() }
    return s
}()
let nas = settings.nasHost, smbUser = settings.smbUser, clusterHost = settings.clusterHost

@discardableResult
func sh(_ cmd: String, timeout: TimeInterval = 20) -> (Int32, String) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = ["-c", cmd]
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
    do { try p.run() } catch { return (-1, "\(error)") }
    let deadline = Date().addingTimeInterval(timeout)
    while p.isRunning && Date() < deadline { usleep(50_000) }
    if p.isRunning { p.terminate(); return (-2, "timeout") }
    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return (p.terminationStatus, out.trimmingCharacters(in: .whitespacesAndNewlines))
}

struct Config: Codable { var onLogin: [String: Bool] = [:] }
func loadConfig() -> Config {
    guard let d = try? Data(contentsOf: configURL), let c = try? JSONDecoder().decode(Config.self, from: d) else { return Config(onLogin: ["LLM": true]) }
    return c
}
func saveConfig(_ c: Config) {
    try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
    try? JSONEncoder().encode(c).write(to: configURL)
}

// SMB password from the login Keychain (build.sh adds it on first run)
func smbPassword() -> String {
    let pw = sh("security find-internet-password -a \(smbUser) -s \(nas) -w 2>/dev/null").1
    return pw.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? pw
}
func listShares() -> [String] {
    let (rc, out) = sh("smbutil view '//\(smbUser):\(smbPassword())@\(nas)' 2>/dev/null", timeout: 15)
    let names = out.split(separator: "\n").compactMap { line -> String? in
        let parts = line.split(separator: " ", omittingEmptySubsequences: true)
        return parts.count >= 2 && parts[1] == "Disk" ? String(parts[0]) : nil
    }.sorted()
    if rc == 0 && !names.isEmpty { return names }
    return Array(loadConfig().onLogin.keys).sorted()
}
func mountedShares() -> [String: String] {      // share -> mount point
    var m: [String: String] = [:]
    for line in sh("mount -t smbfs").1.split(separator: "\n") {
        // //user@gateway/AUDIO on /Volumes/AUDIO (smbfs, ...)
        let s = String(line)
        guard s.contains("@\(nas)/"), let r = s.range(of: " on "), let r2 = s.range(of: " (") else { continue }
        let share = String(s[s.index(after: s.range(of: "@\(nas)/")!.upperBound.predecessor(in: s))..<r.lowerBound])
        m[share.uppercased()] = String(s[r.upperBound..<r2.lowerBound])
    }
    return m
}
extension String.Index { func predecessor(in s: String) -> String.Index { s.index(before: self) } }

func mount(_ share: String) -> String? {
    let (rc, out) = sh("osascript -e 'mount volume \"smb://\(smbUser):\(smbPassword())@\(nas)/\(share)\"'", timeout: 30)
    return rc == 0 ? nil : out
}
func unmount(_ path: String) { sh("diskutil unmount '\(path)' || umount '\(path)'") }

@MainActor
final class Model: ObservableObject {
    @Published var health = "checking…"
    @Published var shares: [String] = []
    @Published var mounted: [String: String] = [:]
    @Published var config = loadConfig()
    @Published var busy: String? = nil
    func refresh() {
        Task.detached {
            let h = clusterHost.isEmpty ? (1, "no cluster host set") :
                sh("ssh -o BatchMode=yes -o ConnectTimeout=6 -i \(settings.sshKey) root@\(clusterHost) ceph health", timeout: 15)
            let s = listShares(); let m = mountedShares()
            await MainActor.run {
                self.health = h.0 == 0 ? h.1 : "cluster unreachable"
                self.shares = s; self.mounted = m
            }
        }
    }
    func toggle(_ share: String) {
        busy = share
        Task.detached {
            if let p = await self.mounted[share] { unmount(p) } else if let err = mount(share) { NSLog("CephControl mount \(share): \(err)") }
            let m = mountedShares()
            await MainActor.run { self.mounted = m; self.busy = nil }
        }
    }
    func setLogin(_ share: String, _ on: Bool) { config.onLogin[share] = on; saveConfig(config) }
    func mountLoginShares() {
        Task.detached {
            for _ in 0..<30 {            // network/NAS may come up after login
                let want = await self.config.onLogin.filter { $0.value }.map { $0.key }
                let m = mountedShares(); let missing = want.filter { m[$0] == nil }
                if missing.isEmpty { break }
                for s in missing { _ = mount(s) }
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
            await self.refresh()
        }
    }
}

let navy = Color(red: 0.07, green: 0.08, blue: 0.15), card = Color(red: 0.11, green: 0.125, blue: 0.22)
let cephRed = Color(red: 0.925, green: 0.23, blue: 0.24), okGreen = Color(red: 0.25, green: 0.77, blue: 0.47), amber = Color(red: 0.94, green: 0.7, blue: 0.24)

struct PanelView: View {
    @ObservedObject var m: Model
    var healthColor: Color { m.health.hasPrefix("HEALTH_OK") ? okGreen : m.health.hasPrefix("HEALTH_WARN") ? amber : cephRed }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("CephControl").font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                    Text("\(settings.clusterName) · gateway \(nas)").font(.system(size: 11)).foregroundColor(.gray)
                }
                Spacer()
                Button { m.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).foregroundColor(.gray)
            }
            Text(m.health).font(.system(size: 11, weight: .semibold)).foregroundColor(healthColor).lineLimit(2)
            VStack(spacing: 0) {
                HStack { Text("Dataset").frame(width: 110, alignment: .leading); Text("Mapping").frame(width: 90); Spacer(); Text("On login") }
                    .font(.system(size: 10)).foregroundColor(.gray).padding(.horizontal, 10).padding(.vertical, 6)
                ScrollView {
                    ForEach(m.shares, id: \.self) { s in
                        HStack {
                            Text(s).font(.system(size: 13)).foregroundColor(.white).frame(width: 110, alignment: .leading)
                            Button(m.busy == s ? "…" : (m.mounted[s] != nil ? "Un-map" : "Map")) { m.toggle(s) }
                                .buttonStyle(.bordered).tint(m.mounted[s] != nil ? okGreen : .gray).frame(width: 90)
                            Spacer()
                            Toggle("", isOn: Binding(get: { m.config.onLogin[s] ?? false }, set: { m.setLogin(s, $0) }))
                                .toggleStyle(.checkbox).labelsHidden()
                        }.padding(.horizontal, 10).padding(.vertical, 3)
                    }
                }.frame(maxHeight: 360)
            }.background(card).cornerRadius(10)
            HStack {
                Button("Open in Finder") { if let p = m.mounted.values.first { NSWorkspace.shared.open(URL(fileURLWithPath: p)) } }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundColor(.gray)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).font(.system(size: 11)).foregroundColor(.gray)
            }
        }
        .padding(14).frame(width: 340).background(navy)
        .onAppear { m.refresh() }
    }
}

@main
struct CephControlApp: App {
    @StateObject var model = Model()
    init() {
        if CommandLine.arguments.contains("--login") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Self.shared?.mountLoginShares() } }
    }
    static var shared: Model?
    var body: some Scene {
        MenuBarExtra {
            PanelView(m: model).onAppear { CephControlApp.shared = model }
        } label: {
            Image(systemName: "externaldrive.connected.to.line.below").onAppear {
                CephControlApp.shared = model
                if CommandLine.arguments.contains("--login") { model.mountLoginShares() }
                model.refresh()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
