import SwiftUI
import AppKit

struct Quota: Decodable {
    let left: Double
    let resets_at: Double?
    let reset_passed: Bool?
    var reset: String {
        if reset_passed == true { return "Check again" }
        guard let date = resets_at else { return "—" }
        let minutes = max(0, Int((date - Date().timeIntervalSince1970)/60))
        if minutes == 0 { return "Due now" }
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 1440 { return "\(minutes/60)h \(minutes%60)m" }
        return "\(minutes/1440)d \(minutes/60%24)h"
    }
}
struct AgentPlan: Decodable, Identifiable {
    struct Windows: Decodable { let session, weekly: Quota? }
    let id, provider, profile, command, login: String
    let email, expected_email, error, note, state, resume: String?
    let alias_mismatch, login_pending, signed_in, usage_stale, session_cap_absent: Bool?
    let twins: [String]?
    let windows: Windows
    var active: Bool { state == "working" }
    var fix: Bool { alias_mismatch == true }
    var needsLogin: Bool { signed_in == false }
    /// Continues this folder's latest conversation in the profile.
    var continuation: String? { fix || needsLogin ? nil : resume }
    var session: Quota? { session_cap_absent == true ? nil : windows.session }
    var depleted: [Quota] { [session,windows.weekly].compactMap{$0}.filter{$0.left < 5} }
    var sub: String {
        if fix { return "Sign in as " + (expected_email ?? profile) }
        if login_pending == true { return "Waiting for sign-in…" }
        if needsLogin { return "Not signed in" }
        if session == nil && windows.weekly == nil && (error == nil || error == "No usage yet") { return email ?? (signed_in == true ? "Signed in" : "Refresh to check sign-in") }
        if let error, !error.isEmpty { return error }
        if let q = depleted.max(by: {($0.resets_at ?? 0) < ($1.resets_at ?? 0)}) { return "Out · resets in " + q.reset }
        if let twins, !twins.isEmpty { return "Shared with " + twins.joined(separator:", ") }
        return email ?? note ?? "No usage reported"
    }
}
struct PlanSnapshot: Decodable {
    struct Advice: Decodable { let alias, tip, kind, text: String? }
    let billingOnly: Bool?
    let project: String?
    let inventory: Inventory?
    let rows: [AgentPlan]
    let menu: Advice?
    let polling, all_out: Bool
    var next: AgentPlan? {
        rows.first { $0.provider == "claude" && $0.profile == menu?.alias && !$0.fix && !$0.needsLogin && $0.depleted.isEmpty && !all_out }
    }
}
@MainActor final class PlanStore: ObservableObject {
    @Published var cloud = false
    @Published var snapshot: PlanSnapshot?
    @Published var error: String?
    @Published var copied: String?
    @Published private(set) var busy = false
    @Published private(set) var signingIn: String?
    private var login: Process?
    private var cancelled = false
    /// Runs the provider's own browser sign-in. Its CLI saves the login in the profile.
    func signIn(_ p: AgentPlan) {
        guard signingIn == nil else { return }
        let task = Portable.helper(["login",p.provider,p.profile])
        cancelled = false
        error = nil
        task.terminationHandler = { done in
            let ok = done.terminationStatus == 0 && done.terminationReason == .exit
            Task { @MainActor in self.finishSignIn(p,ok:ok) }
        }
        do { try task.run() } catch { self.error = "Cannot start sign-in"; return }
        login = task
        signingIn = p.id
        Task {
            try? await Task.sleep(for:.seconds(600))
            if login === task { cancelSignIn() }
        }
    }
    func cancelSignIn() {
        cancelled = true
        if login?.isRunning == true { login?.terminate() }
    }
    private func finishSignIn(_ p: AgentPlan, ok: Bool) {
        login = nil
        signingIn = nil
        if !ok && !cancelled { error = "Sign-in to \(p.profile) did not finish. Try again." }
        reload()
    }
    /// Reads fresh data even when a fetch is already running.
    private func reload() {
        Task {
            while busy { try? await Task.sleep(for:.milliseconds(100)) }
            fetch()
        }
    }
    func fetch(_ route: String = "data") {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            var failed = false
            if route == "refresh" {
                do { _ = try await Portable.call("refresh") } catch { failed = true }
            }
            do {
                let data = try await Portable.call("data")
                snapshot = try JSONDecoder().decode(PlanSnapshot.self,from:data)
                if route == "refresh" || error == "Cannot load profiles" {
                    error = failed ? "Refresh failed. Check CLI sign-in and access." : nil
                }
            } catch { self.error = "Cannot load profiles" }
        }
    }
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType:.string)
        copied = text
        // A continue command also shows what to do next, so it stays longer.
        let steps = snapshot?.rows.contains { $0.resume == text } == true
        Task { try? await Task.sleep(for:.seconds(steps ? 8 : 1.5)); if copied == text { copied = nil } }
    }
}

struct BrandMark: View {
    let name: String
    var size: CGFloat = 20
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource:name,withExtension:"png"), let logo = NSImage(contentsOf:url) {
                Image(nsImage:logo).resizable().scaledToFit()
            } else { Image(systemName:"circle") }
        }.frame(width:size,height:size).background(name == "aws" ? Color.white : Color.clear,in:RoundedRectangle(cornerRadius:4)).accessibilityHidden(true)
    }
}

struct SectionLabel: View {
    let icon: String
    let title: String
    var body: some View {
        HStack(spacing:6) {
            if icon == "server.rack" { Image(systemName:icon).font(.system(size:16)).foregroundStyle(.blue).frame(width:20,height:20) }
            else { BrandMark(name:icon) }
            Text(title).font(.system(size:13,weight:.semibold)).lineLimit(1)
        }.accessibilityAddTraits(.isHeader)
    }
}
extension View {
    func summaryPanel() -> some View {
        padding(.horizontal,11).frame(maxWidth:.infinity,minHeight:54)
            .background(.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
    }
}
struct AccountList: View {
    @ObservedObject var store: PlanStore
    func meter(_ q: Quota?, stale: Bool) -> some View {
        VStack(alignment:.leading,spacing:4) {
            if let q {
                HStack(spacing:2) {
                    Text((stale ? "~" : "") + "\(Int(q.left.rounded()))%")
                        .font(.system(size:11,weight:.semibold))
                    Spacer(minLength:0)
                    Text(q.reset).font(.system(size:10)).foregroundStyle(.secondary)
                }.lineLimit(1).minimumScaleFactor(0.8)
                GeometryReader { geo in
                    Capsule().fill(.secondary.opacity(0.15))
                    Capsule().fill(q.left < 5 ? Color.red : q.left < 30 ? .orange : .teal)
                        .frame(width:geo.size.width * min(1,max(0,q.left/100)))
                }.frame(height:3)
            } else { Text("—").foregroundStyle(.tertiary).accessibilityLabel("Unavailable") }
        }.monospacedDigit().frame(width:80,alignment:.leading)
    }
    func row(_ p: AgentPlan) -> some View {
        let cmd = p.fix ? p.login : p.command
        let continuing = p.continuation != nil && store.copied == p.continuation
        return HStack(spacing:10) {
            Button { store.copy(cmd) } label: {
                VStack(alignment:.leading,spacing:1) {
                    HStack(spacing:5) {
                        Text(continuing ? "/exit, then paste" : store.copied == cmd ? "Copied" : p.profile)
                            .font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.85)
                        if p.active { Circle().fill(.green).frame(width:6,height:6).accessibilityLabel("In use") }
                    }
                    if p.fix || p.needsLogin || p.login_pending == true || p.error?.isEmpty == false {
                        Text(p.sub).font(.caption2).foregroundStyle(p.needsLogin || p.error == "No usage yet" ? Color.secondary : .orange)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(p.sub + "\nCopy " + cmd)
            if store.signingIn == p.id {
                HStack(spacing:6) {
                    ProgressView().controlSize(.small)
                    Text("In browser…").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength:0)
                    Button("Cancel") { store.cancelSignIn() }.controlSize(.small)
                }.frame(width:170)
            } else if p.needsLogin {
                Button("Sign in…") { store.signIn(p) }.controlSize(.small).disabled(store.signingIn != nil)
                    .accessibilityLabel("Sign in to " + p.profile).frame(width:170,alignment:.trailing)
            } else {
                meter(p.fix ? nil : p.session,stale:p.usage_stale == true)
                meter(p.fix ? nil : p.windows.weekly,stale:p.usage_stale == true)
            }
            Menu {
                if let email = p.email { Text(email); Divider() }
                if let go = p.continuation { Button("Continue conversation here") { store.copy(go) } }
                Button(p.needsLogin ? "Sign in…" : "Sign in again…") { store.signIn(p) }.disabled(store.signingIn != nil)
                Button("Copy launch command") { store.copy(cmd) }
                if !p.fix { Button("Copy login command") { store.copy(p.login) } }
            } label: { Image(systemName:"ellipsis").foregroundStyle(.secondary) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width:16).accessibilityLabel("Actions for " + p.profile)
        }.padding(.vertical,7).opacity(p.depleted.isEmpty ? 1 : 0.76)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            if let error = store.error { Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.orange) }
            if let d = store.snapshot {
                if d.rows.isEmpty {
                    HStack {
                        BrandMark(name:"claudecode",size:26)
                        BrandMark(name:"codex",size:26)
                    }.padding(.top,10)
                    Text("Add your first profile").font(.title2.weight(.semibold))
                    Text("Choose Claude Code or Codex and sign in with its CLI. You can skip cloud setup.").foregroundStyle(.secondary)
                    Button("Get started…") { Portable.setup() }.buttonStyle(.borderedProminent)
                }
                if let p = d.next {
                    VStack(spacing:9) {
                        HStack {
                            VStack(alignment:.leading,spacing:3) {
                                Text(d.menu?.kind == "urgent" ? "Resets soon" : "Use next").font(.headline)
                                Text((d.menu?.text ?? "") + " available · Claude Code").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { store.copy(p.command) } label: {
                                Label(store.copied == p.command ? "Copied" : p.profile,systemImage:"doc.on.doc")
                            }.buttonStyle(.bordered).controlSize(.regular)
                        }
                        if let go = p.continuation {
                            Button { store.copy(go) } label: {
                                Label(store.copied == go ? "Copied. Type /exit in your chat, then paste" : "Continue conversation",
                                      systemImage:store.copied == go ? "checkmark" : "arrow.turn.down.right")
                                    .lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth:.infinity)
                            }.buttonStyle(.bordered).controlSize(.regular)
                                .help("Copies a command. Exit your current chat with /exit and paste it in the same terminal to go on in \(p.profile).")
                        }
                    }.padding(.vertical,p.continuation == nil ? 0 : 10).summaryPanel()
                } else if d.all_out { Text("Claude plans exhausted").foregroundStyle(.orange) }
                ForEach(["claude","codex"],id:\.self) { provider in
                    let plans = d.rows.filter{$0.provider == provider}.sorted{ ($0.windows.weekly?.left ?? -1) > ($1.windows.weekly?.left ?? -1) }
                    if !plans.isEmpty {
                        HStack(spacing:10) {
                            SectionLabel(icon: provider == "claude" ? "claudecode" : "codex", title:provider == "claude" ? "Claude Code" : "Codex")
                            Spacer()
                            Text("5h left").foregroundStyle(.secondary).frame(width:80,alignment:.leading)
                            Text("Week left").foregroundStyle(.secondary).frame(width:80,alignment:.leading)
                            Color.clear.frame(width:16,height:1)
                        }.font(.caption).padding(.top,4)
                        VStack(spacing:0) {
                            ForEach(plans) { plan in
                                if plan.id != plans.first?.id { Divider().opacity(0.42) }
                                row(plan)
                            }
                        }
                    }
                }
                HStack {
                    if !d.rows.isEmpty {
                        Text("Click a name to copy" + (d.rows.contains{ $0.usage_stale == true && $0.error == nil } ? " · ~ last known" : ""))
                        Spacer()
                        Button("Add profile…") { Portable.setup() }
                    }
                }.font(.caption).foregroundStyle(.secondary)
            } else if store.error == nil { ProgressView().frame(maxWidth:.infinity) }
        }
    }
}
