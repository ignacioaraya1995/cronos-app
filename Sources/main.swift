import SwiftUI
import AppKit

struct CloudView: View {
    let data: PlanSnapshot
    var aws: Bool { data.project?.hasPrefix("aws:") == true }
    var body: some View {
        VStack(alignment:.leading, spacing:12) {
            let project = data.project ?? ""
            let info = data.inventory
            let items = info?.machines ?? []
            let count = items.filter { $0.Status == "RUNNING" }.count
            HStack {
                VStack(alignment:.leading, spacing:4) {
                    SectionLabel(icon:aws ? "aws" : "googlecloud", title:aws ? "Amazon Web Services" : "Google Cloud")
                    Text(aws ? String(project.dropFirst(4)).replacingOccurrences(of:":", with:" · ") : project)
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if let url = URL(string:aws ? "https://console.aws.amazon.com/billing/home#/bills" : "https://console.cloud.google.com/billing/linkedaccount?project=" + project) {
                    Link("Billing ↗",destination:url)
                }
            }.summaryPanel()
            if data.billingOnly == true {
                Text("Billing only").font(.headline)
                Text("Machine inventory is off. Open billing to check costs in your cloud account.")
            } else if let info, info.project == project {
                HStack {
                    SectionLabel(icon:"server.rack",title:"Machines")
                    Spacer()
                    Text("\(count) running · \(items.count) total").foregroundStyle(.secondary)
                }
                if items.isEmpty { Text("No machines here. Other services can still incur charges.") }
                VStack(spacing:0) {
                    ForEach(items.indices,id:\.self) { i in
                        let vm = items[i]
                        if i > 0 { Divider().opacity(0.5) }
                        HStack {
                            VStack(alignment:.leading,spacing:3) {
                                Text(vm.Name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                Text(vm.Zone.split(separator:"/").last.map(String.init) ?? "—").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Circle().fill(vm.Status == "RUNNING" ? Color.green : .secondary).frame(width:6,height:6)
                            Text(vm.Status.capitalized).font(.callout)
                        }.padding(.vertical,8)
                    }
                }
                Text("Checked \(Date(timeIntervalSince1970:info.time).formatted())").foregroundStyle(.secondary).font(.caption)
            } else { Text("Refresh to check for machines.").foregroundStyle(.secondary) }
            Divider()
            Button("Change cloud settings…") { Portable.setup() }.buttonStyle(.link)
        }
    }
}
struct Panel: View {
    @ObservedObject var store: PlanStore
    var cloud: Bool { store.cloud }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:9) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:28,height:28)
                if store.snapshot?.project != nil {
                    HStack(spacing:2) {
                        ForEach([false,true],id:\.self) { costs in
                            Button { store.cloud = costs } label: {
                                HStack(spacing:5) {
                                    if costs { BrandMark(name:store.snapshot?.project?.hasPrefix("aws:") == true ? "aws":"googlecloud",size:16) }
                                    else { BrandMark(name:"claudecode",size:16); BrandMark(name:"codex",size:16) }
                                    Text(costs ? "Cloud & costs" : "Accounts").font(.system(size:12,weight:.medium))
                                }.frame(maxWidth:.infinity,minHeight:28).contentShape(Rectangle())
                                .background(.primary.opacity(costs == cloud ? 0.13:0),in:RoundedRectangle(cornerRadius:7))
                            }.buttonStyle(.plain).accessibilityAddTraits(cloud == costs ? .isSelected : [])
                        }
                    }.padding(3).background(.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
                } else { Text("Cronos").font(.headline); Spacer() }
                Button { store.fetch("refresh") } label: {
                    Image(systemName:"arrow.clockwise").frame(width:20,height:20)
                }.buttonStyle(.borderless).disabled(store.busy).help("Refresh").accessibilityLabel("Refresh")
            }
            if cloud, let snapshot=store.snapshot, snapshot.project != nil {
                if let error = store.error { Text(error).foregroundStyle(.orange) }
                CloudView(data:snapshot)
            } else { AccountList(store:store) }
        }.padding(14).frame(width:360).background(Color(nsColor:.windowBackgroundColor))
    }
}
#if !SCREENSHOTS
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let store = PlanStore()
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let pop = NSPopover()
    func applicationDidFinishLaunching(_ n:Notification) {
        item.button?.title = "Cronos"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        let view = ScrollView {
            Panel(store:store).onGeometryChange(for:CGFloat.self) { $0.size.height } action: { [weak self] h in
                guard let self else {return}
                let limit=(self.item.button?.window?.screen?.visibleFrame.height ?? 830) - 60
                self.pop.contentSize = NSSize(width:360,height:min(limit,max(160,h)))
            }
        }
        let host = NSHostingController(rootView:view)
        host.sizingOptions=[]
        pop.contentViewController=host
        pop.contentSize=NSSize(width:360,height:245)
        pop.behavior = .transient
        Timer.scheduledTimer(withTimeInterval:15,repeats:true) { [weak self] _ in
            Task { @MainActor in if self?.pop.isShown == true {self?.store.fetch()} }
        }
        DispatchQueue.main.async { self.reveal() }
    }
    func reveal() {
        store.fetch()
        guard let b=item.button, !pop.isShown else {return}
        pop.show(relativeTo:b.bounds,of:b,preferredEdge:.minY)
        NSApp.activate(ignoringOtherApps:true)
    }
    @objc func setup(){Portable.setup()}
    @objc func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp, let b=item.button {
            pop.performClose(nil)
            let menu=NSMenu()
            menu.addItem(withTitle:"Setup…",action:#selector(setup),keyEquivalent:",").target=self
            menu.addItem(withTitle:"Quit Cronos",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q").target=NSApp
            menu.popUp(positioning:nil,at:NSPoint(x:0,y:-4),in:b)
        } else if pop.isShown {pop.performClose(nil)} else {reveal()}
    }
    func applicationWillTerminate(_ n:Notification) {store.cancelSignIn()}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {reveal();return true}
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { Delegate() }
app.delegate=delegate
app.setActivationPolicy(.accessory)
app.run()
#endif
