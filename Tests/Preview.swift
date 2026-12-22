#if SCREENSHOTS
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
app.applicationIconImage=NSImage(contentsOfFile:".build/Cronos.icns")!
MainActor.assumeIsolated {
    let now = Int(Date().timeIntervalSince1970)
    var rows = [[String:Any]]()
    for (provider,name,session,week,hours) in [("claude","studio",84,78,52),("claude","work",51,61,75),("claude","sandbox",26,18,14),("codex","personal",91,89,92),("codex","research",63,47,37)] {
        rows.append(["profile":name,"id":provider+name,"provider":provider,"command":name,"login":"login","resume":provider == "claude" ? "continue "+name : NSNull(),"windows":["session":["left":session,"resets_at":now+session*121],"weekly":["left":week,"resets_at":now+hours*3600+30]]])
    }
    let machines = ["api-preview","data-worker","build-agent","staging"].enumerated().map { i,name in
        ["Name":name,"Zone": i%2==0 ? "us-east1-b":"us-east1-c","Status":i<2 ? "RUNNING":"STOPPED"]
    }
    let sample:[String:Any] = ["project":"example-studio","polling":false,"all_out":false,"rows":rows,"menu":["alias":"studio","text":"78%"],"inventory":["project":"example-studio","time":now,"machines":machines]]
    let store=PlanStore()
    store.snapshot=try! JSONDecoder().decode(PlanSnapshot.self,from:JSONSerialization.data(withJSONObject:sample))
    for cloud in [false,true] {
        store.cloud = cloud
        let view=NSHostingView(rootView:Panel(store:store).fixedSize(horizontal:false,vertical:true).environment(\.colorScheme,.dark))
        let win=NSWindow(contentRect:NSRect(origin:.zero,size:view.fittingSize),styleMask:.borderless,backing:.buffered,defer:false)
        win.appearance=NSAppearance(named:.darkAqua)
        win.contentView=view
        win.display()
        view.layoutSubtreeIfNeeded()
        let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        let name = cloud ? "cloud":"accounts"
        try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"docs/"+name+".png"))
    }
}
#endif
