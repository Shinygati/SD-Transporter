import SwiftUI
import AVFoundation

@main struct WalkerApp: App {
    @AppStorage("companionLanguage") private var companionLanguage = "en"
    @StateObject private var model = WalkerModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            WalkerHome().environmentObject(model).preferredColorScheme(.dark)
                .environment(\.locale, Locale(identifier: companionLanguage))
                .onChange(of: phase) { model.setForeground($0 == .active) }
                .onAppear { model.setForeground(phase == .active) }
        }
    }
}

enum WalkerTheme {
    static let ink = Color(red: 0.91, green: 0.96, blue: 0.94)
    static let mint = Color(red: 0.27, green: 0.87, blue: 0.70)
    static let gold = Color(red: 0.99, green: 0.79, blue: 0.40)
    static let panel = Color(red: 0.09, green: 0.19, blue: 0.23)
    static let background = Color(red: 0.04, green: 0.10, blue: 0.16)
}
private struct WalkerMenuPreference: PreferenceKey {
    static var defaultValue: Int = 0
    static func reduce(value: inout Int, nextValue: () -> Int) { value = nextValue() }
}
struct WalkerMenuLabel: View {
    let title: String
    let icon: Int
    var body: some View { Text(title).preference(key:WalkerMenuPreference.self,value:icon) }
}
struct PixelMenuIcon: View {
    let kind: Int
    private var rows: [UInt16] { var rows=[UInt16](repeating:0,count:16);walkerMenuIcon(UInt32(clamping:kind),&rows);return rows }
    var body: some View {
        Canvas { context,size in
            context.fill(Path(roundedRect:CGRect(origin:.zero,size:size),cornerRadius:6),with:.color(Color(red:0.14,green:0.29,blue:0.27)))
            let rows=rows,unit=min(size.width,size.height)/20,x=(size.width-16*unit)/2,y=(size.height-16*unit)/2
            for py in 0..<16 { for px in 0..<16 where rows[py]&(1<<px) != 0 { context.fill(Path(CGRect(x:x+CGFloat(px)*unit,y:y+CGFloat(py)*unit,width:unit,height:unit)),with:.color(WalkerTheme.mint)) } }
        }.accessibilityHidden(true)
    }
}
private struct WalkerButtonContent<Label: View>: View {
    let label: Label
    let pressed: Bool
    @State private var icon = 0
    var body: some View {
        HStack(spacing:12) { PixelMenuIcon(kind:icon).frame(width:32,height:32);label.frame(maxWidth:.infinity,alignment:.leading) }
            .frame(minHeight:44).padding(10).foregroundStyle(WalkerTheme.ink)
            .background(WalkerTheme.panel.opacity(pressed ? 0.6 : 1)).clipShape(RoundedRectangle(cornerRadius:13))
            .onPreferenceChange(WalkerMenuPreference.self) { icon=$0 }
    }
}
struct WalkerButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { WalkerButtonContent(label:configuration.label,pressed:configuration.isPressed) }
}
extension NavigationLink where Label == WalkerMenuLabel {
    init(_ title: String, icon: Int, @ViewBuilder destination: () -> Destination) { self.init(destination:destination,label:{WalkerMenuLabel(title:title,icon:icon)}) }
}
extension Button where Label == WalkerMenuLabel {
    init(_ title: String, icon: Int, action: @escaping () -> Void) { self.init(action:action,label:{WalkerMenuLabel(title:title,icon:icon)}) }
}
struct WalkerHome: View {
    @AppStorage("companionLanguage") private var companionLanguage = "en"
    @EnvironmentObject var model: WalkerModel
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    @State private var ticks = 0
    @State private var classicPresented = false
    @State private var startClassicOnly = true
    @State private var classicFirstButton: Int32 = -1
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L("iPhone Pokewalker")).font(.largeTitle.bold())
                    WalkerPicture(data: model.state.returnPending || model.state.revoked ? nil : model.state.data).frame(height: 300)
                        .contentShape(Rectangle()).onTapGesture { if model.usable { openClassic() } }
                        .accessibilityAddTraits(.isButton).accessibilityLabel(L("Pokewalker. Open original-style controls"))
                    HStack {
                        ForEach(0..<3) { key in
                            Button(key==0 ? "◀":key==1 ? "●":"▶") {
                                openClassic(button: Int32(key))
                            }.disabled(!model.usable)
                        }
                    }
                    if model.state.returnPending {
                        Text(L("Return awaiting confirmation")).font(.title2.bold())
                        Text(L("Phone copy locked. Retry from the console sync screen."))
                    } else if model.state.data != nil {
                        Text(model.info[1] != 0 ? "\(WalkerCore.species(model.info[6])) · Lv \(model.info[7])" : L("No partner · send a Pokémon from HGSS")).font(.title2.bold())
                        Text(L("{0} steps · {1} watts", String(model.info[3]), String(model.info[5]))).font(.title3).foregroundStyle(WalkerTheme.mint)
                        Text(model.state.revoked ? L("Session revoked") : model.state.returnPending ? L("Return pending — activities paused") : model.state.mode == 2 ? L("iPhone pedometer") : model.state.mode == 1 ? L("Time-based walking") : L("Walking paused"))
                    } else { Text(L("Sync with a 3DS or NDS console over local Wi-Fi")).font(.title3) }
                    if !model.message.isEmpty { Text(model.message).foregroundStyle(WalkerTheme.gold).textSelection(.enabled) }
                    if model.storageBlocked { Button(L("Reopen saved state"), action: model.retryStorage) }
                    WalkerDetailsView()
                    NavigationLink(L("Walker profiles · {0}", String(describing: model.profileName)), icon:6) { ProfilesView() }.disabled(model.busy)
                    if (model.state.battleRewardChoice ?? -1)>=0 { NavigationLink(L("Claim battle reward"),icon:3) { BattleRewardView() }.disabled(!model.usable) }
                    NavigationLink(L("Settings"), icon:5) { SettingsView() }
                    NavigationLink(L("Console Wi-Fi sync"), icon:8) { SyncView() }
                    if model.busy { ProgressView(L("Keep both devices connected…")) }
                }.padding()
            }.background(WalkerTheme.background).buttonStyle(WalkerButton()).tint(WalkerTheme.mint)
        }
        .sheet(isPresented: $classicPresented) {
            ClassicWalkerView(initiallyClassic: startClassicOnly, initialButton: classicFirstButton)
                .environmentObject(model)
        }
        .onReceive(clock) { _ in model.tick(); ticks += 1; if ticks % 30 == 0 { model.refreshMotion() } }
    }
    private func openClassic(button: Int32 = -1) {
        classicFirstButton = button
        startClassicOnly = button < 0
        classicPresented = true
    }
}

struct WalkerPicture: View {
    let data: Data?
    var compact = false
    var battle: [Int32]? = nil
    var action = -1
    var animationStart = Date.distantPast
    var animating = false
    var previousHP: [Int32] = [4,4]
    var body: some View {
        TimelineView(.periodic(from: .now, by: battle == nil ? 0.4 : 0.08)) { timeline in
            Canvas { context, size in
                var context=context
                let frame = Int(timeline.date.timeIntervalSince1970 / 0.4) & 1
                let box = CGRect(x: 0, y: 0, width: size.width, height: size.height)
                context.fill(Path(roundedRect: box, cornerRadius: 24), with: .color(WalkerTheme.panel))
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width * 0.45, size.height * 0.46)
                let body=CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2)
                context.draw(context.resolve(Image("WalkerShell")),in:body)
                let lcd=CGRect(x:body.minX+body.width*230/1005,y:body.minY+body.height*261/1003,width:body.width*553/1005,height:body.height*383/1003)
                context.clip(to:Path(roundedRect:lcd,cornerRadius:radius*0.035))
                context.fill(Path(lcd),with:.color(WalkerLCDShell.palette(1)[0]))
                guard let data, data.count == 65536 else { return }
                let palette = WalkerLCDShell.palette(1)
                if let battle, battle.count == 7 {
                    let elapsed = max(0, timeline.date.timeIntervalSince(animationStart))
                    let t = min(1, elapsed / (action == 2 ? 1.8 : 1.2))
                    let unit = max(1, floor(min(lcd.width / 96, lcd.height / 64)))
                    let ax = lcd.midX - 48 * unit, ay = lcd.midY - 32 * unit
                    let pose = Int(elapsed / 0.16) & 1
                    var player: CGFloat = 56, wild: CGFloat = 8
                    var showPlayer = true, showWild = true
                    if action < 0 { wild -= CGFloat(max(0, 1 - elapsed / 0.45)) * 40 }
                    else if animating && action == 0 {
                        if t < 0.45 { player -= CGFloat(sin(t / 0.45 * .pi)) * 16 }
                        else { wild += CGFloat(sin((t - 0.45) / 0.55 * .pi)) * 16 }
                        if t > 0.3 && t < 0.48 { showWild = pose == 0 }
                        if t > 0.7 && t < 0.86 { showPlayer = pose == 0 }
                    } else if animating && action == 1 {
                        wild += CGFloat(sin(min(1, t * 2) * .pi)) * 16
                        player += CGFloat(min(8, t * 20))
                        if battle[6] == 7 && t > 0.5 { player = 56 - CGFloat(sin((t - 0.5) * 2 * .pi)) * 16 }
                        if battle[6] == 4 { wild -= CGFloat(t) * 42 }
                    }
                    let throwing = animating && action == 2
                    if throwing && t > 0.28 { showWild = false }
                    func sprite(_ offset: Int, _ x: CGFloat, _ flip: Bool) {
                        for py in 0..<24 { for px in 0..<32 {
                            let at = offset + ((py / 8) * 32 + px) * 2
                            let shift: Int = py & 7
                            let highBit: Int = (Int(data[at]) >> shift) & 1
                            let lowBit: Int = (Int(data[at + 1]) >> shift) & 1
                            let color: Int = highBit * 2 + lowBit
                            if color != 0 { context.fill(Path(CGRect(x: ax + (x + CGFloat(flip ? 31-px:px)) * unit, y: ay + CGFloat(22 + py) * unit, width: unit, height: unit)), with: .color(palette[color])) }
                        } }
                    }
                    if showWild { sprite(0x9a7e + Int(battle[5]) * 384 + pose * 192, wild, (data[0x8f52+Int(battle[5])*16+14]&1)==0) }
                    if showPlayer { sprite(0x91be + pose * 192, player, false) }
                    if throwing {
                        let q = min(1, t / 0.3)
                        var bx = ax + CGFloat(70 - 46 * q) * unit
                        var by = ay + CGFloat(34 - 15 * sin(q * .pi)) * unit
                        if t > 0.3 { bx = ax + CGFloat(24 + (t < 0.8 ? sin(t * 40) * 2 : 0)) * unit; by = ay + 38 * unit }
                        context.fill(Path(ellipseIn: CGRect(x: bx - 5 * unit, y: by - 5 * unit, width: 10 * unit, height: 10 * unit)), with: .color(palette[3]))
                        context.fill(Path(ellipseIn: CGRect(x: bx - 3 * unit, y: by - 3 * unit, width: 6 * unit, height: 6 * unit)), with: .color(palette[0]))
                        context.fill(Path(CGRect(x: bx - 4 * unit, y: by - unit / 2, width: 8 * unit, height: unit)), with: .color(palette[3]))
                        if t > 0.8 && battle[4] != 0 {
                            for n in -1...1 { let sx = bx + CGFloat(n) * 9 * unit, sy = by - CGFloat(n == 0 ? 13 : 8) * unit
                                context.fill(Path(CGRect(x: sx - unit, y: sy - 3 * unit, width: 2 * unit, height: 6 * unit)), with: .color(palette[3]))
                                context.fill(Path(CGRect(x: sx - 3 * unit, y: sy - unit, width: 6 * unit, height: 2 * unit)), with: .color(palette[3]))
                            }
                        }
                    }
                    let playerHP = animating && t < 0.8 ? previousHP[0] : battle[0]
                    let wildHP = animating && t < 0.4 ? previousHP[1] : battle[1]
                    for n in 0..<4 {
                        context.fill(Path(CGRect(x: ax + CGFloat(8 + n * 6) * unit, y: ay + 54 * unit, width: 4 * unit, height: 3 * unit)), with: .color(palette[n < Int(wildHP) ? 3 : 1]))
                        context.fill(Path(CGRect(x: ax + CGFloat(56 + n * 6) * unit, y: ay + 54 * unit, width: 4 * unit, height: 3 * unit)), with: .color(palette[n < Int(playerHP) ? 3 : 1]))
                    }
                    return
                }
                let pixels=WalkerCore.homeFrame(data,ms:UInt32(truncatingIfNeeded:UInt64(timeline.date.timeIntervalSince1970*1000)))
                let scale=min(lcd.width/96,lcd.height/64),x0=lcd.midX-48*scale,y0=lcd.midY-32*scale
                for y in 0..<64 { for x in 0..<96 {
                    context.fill(Path(CGRect(x:(x0+CGFloat(x)*scale).rounded(),y:(y0+CGFloat(y)*scale).rounded(),width:(x0+CGFloat(x+1)*scale).rounded()-(x0+CGFloat(x)*scale).rounded(),height:(y0+CGFloat(y+1)*scale).rounded()-(y0+CGFloat(y)*scale).rounded())),with:.color(palette[Int(pixels[y*96+x]&3)]))
                } }
            }
        }.accessibilityLabel(L("Original walker display"))
    }
}

struct SettingsView: View {
    @AppStorage("companionLanguage") private var companionLanguage = "en"
    @AppStorage("menuHoldMilliseconds") private var menuHoldMilliseconds = 1000
    @EnvironmentObject var model: WalkerModel
    @State private var deleteCopy: URL?
    @State private var confirmCopy = false
    @State private var confirmActive = false
    @State private var confirmExpanded = false

    var body: some View {
        Form {
            Picker(L("Language"), selection: $companionLanguage) {
                ForEach(CompanionLanguage.codes.indices, id: \.self) { index in
                    Text(CompanionLanguage.names[index]).tag(CompanionLanguage.codes[index])
                }
            }
            Section(L("Controls")) {
                Picker(L("Menu button hold"),selection:$menuHoldMilliseconds) {
                    Text(L("0.25 seconds")).tag(250)
                    Text(L("0.5 seconds")).tag(500)
                    Text(L("1 second")).tag(1000)
                    Text(L("1.5 seconds")).tag(1500)
                    Text(L("2 seconds")).tag(2000)
                    Text(L("3 seconds")).tag(3000)
                }
                Text(L("Hold the centre button for this long to return to the main LCD while browsing. Applies to every profile."))
            }
            Section(L("Walking")) {
                Picker(L("Step source"), selection: Binding(get: { model.state.mode }, set: model.setMode)) {
                    Text(L("Paused")).tag(0); Text(L("Time-based")).tag(1); Text(L("iPhone pedometer")).tag(2)
                }.disabled(model.busy || model.state.returnPending || model.storageBlocked)
                Picker(L("Seconds per step"), selection: Binding(get: { model.state.rate }, set: model.setRate)) {
                    ForEach([1, 2, 5, 10, 30, 60, 300, 3600, 86400], id: \.self) { Text("\($0) " + L("seconds")).tag($0) }
                }.disabled(model.busy || model.state.returnPending || model.storageBlocked)
                Text(L("Physical steps are the default. Motion permission is requested when a walker is active. iOS can provide up to seven days of physical step history. Time-based steps count only while this app is active; iOS does not keep a simulated timer running in the background."))
            }
            Section(L("Dowsing rewards")) {
                Toggle(L("Expanded items"), isOn: Binding(get: { model.state.expandedItems == true }, set: { if $0 { confirmExpanded = true } else { model.setExpandedItems(false) } })).disabled(model.busy || model.state.returnPending || model.storageBlocked)
                Text(L("Adds Master Ball, PP items, TMs, vitamins, Rare Candy, EV-training items, evolution items, held items and Heart Scales. 92% of Dowsing finds still use the course. Off by default. Battle rewards expand only when both phones enable this option."))
            }
            Section(L("Recovery copies")) {
                Text(L("Exported snapshots preserve earlier walkers. They do not reactivate an old phone session or merge progress."))
                ForEach(model.histories, id: \.self) { url in
                    Text(model.historyTrainer(url)).font(.callout)
                    ShareLink(L("Export {0}", String(describing: url.lastPathComponent)), item: url).font(.callout)
                    Button(L("Delete this recovery copy"), role: .destructive) { deleteCopy = url; confirmCopy = true }.disabled(model.busy)
                }
                if model.histories.isEmpty { Text(L("No recovery copies yet.")) }
                if model.state.data != nil { Button(L("Delete active walker"), role: .destructive) { confirmActive = true }.disabled(model.busy) }
            }
            Section(L("About")) {
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    LabeledContent(L("Version"), value: version)
                }
                NavigationLink(L("Privacy policy"), icon:14) { PolicyView(name: "privacy") }
                NavigationLink(L("Credits"), icon:15) { PolicyView(name: "credits") }
                NavigationLink(L("GNU GPL licence"), icon:15) { PolicyView(name: "licence") }

            }
        }.navigationTitle(L("Settings"))
            .confirmationDialog(L("Opt in to the expanded Dowsing item pool?"), isPresented: $confirmExpanded, titleVisibility: .visible) {
                Button(L("Opt in"), icon:0) { model.setExpandedItems(true) }
            }
            .confirmationDialog(L("Permanently delete this recovery snapshot? Active data and session records are kept."), isPresented: $confirmCopy, titleVisibility: .visible) {
                Button(L("Delete recovery copy"), role: .destructive) { if let deleteCopy { model.deleteHistory(deleteCopy) } }
            }
            .confirmationDialog(L("Delete the active walker from this iPhone? A recovery copy is preserved first. If the console is still locked, use Recover there. Deleting locally does not notify it."), isPresented: $confirmActive, titleVisibility: .visible) {
                Button(L("Delete active walker"), role: .destructive, action: model.deleteActive)
            }
    }
}

struct SyncView: View {
    @EnvironmentObject var model: WalkerModel
    @State private var host = ""
    @State private var name = L("My console")
    @State private var replacing = false
    @State private var recoveringReturn = false
    var body: some View {
        Form {
            Section(L("Console Wi-Fi sync")) {
                Text(L("Open Settings → Phone sync on the console and keep it open on the same local Wi-Fi."))
                TextField(L("Console IP, e.g. 192.168.1.20"), text: $host).keyboardType(.decimalPad).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField(L("Console name"), text: $name)
                Button(L("Save this console"), icon:8) { model.saveConsole(name, host: host) }
                ForEach(model.state.consoles) { console in Button("\(console.name) · \(console.host)", icon:8) { host = console.host } }
                    .onDelete { offsets in let ids = offsets.map { model.state.consoles[$0].id }; for id in ids { model.removeConsole(id) } }
            }
            Section(L("Local transfer disclosure")) {
                Text(L("Walker data includes trainer information, Pokémon and step totals. It is sent directly to the console IP you enter over an unencrypted local connection. Use a trusted network. No developer server receives it."))
                if !model.state.syncConsent { Button(L("I understand — enable local sync"), action: model.consent) }
                Text(L("One device owns a walker at a time. Console recovery restores its earlier snapshot and revokes the old phone session; it cannot recover progress stored only on a lost phone."))
            }
            Section {
                Button(L("Receive Pokémon from console"), icon:8) {
                    if model.state.data != nil { replacing = true } else { Task { await model.sync(returning: false, host: host) } }
                }.disabled(model.active || !model.state.syncConsent)
                Button(L("Return Pokémon"), icon:16) { if model.state.revoked { recoveringReturn = true } else { Task { await model.sync(returning: true, host: host) } } }.disabled((!model.active && !(model.state.revoked && model.state.data != nil)) || !model.state.syncConsent)
                if model.busy { ProgressView("Syncing…") }
                if !model.message.isEmpty { Text(model.message).textSelection(.enabled) }
                if !model.state.pendingToken.isEmpty { Text(L("An unfinished receive retries the same session. Use the same console.")) }
            }
        }.navigationTitle(L("Wi-Fi sync")).disabled(model.busy || model.storageBlocked)
            .confirmationDialog(L("On the console press Y from the walker list, select the HGSS destination and confirm Receive phone copy. Only a missing target can be restored."), isPresented: $recoveringReturn, titleVisibility: .visible) {
                Button(L("Return phone copy"), icon:16) { Task { await model.sync(returning: true, host: host, recovery: true) } }
            }
            .onAppear { host = model.state.host }
            .confirmationDialog(L("Keep a recovery copy and receive a new Pokémon? Progress will not be merged."), isPresented: $replacing, titleVisibility: .visible) {
                Button(L("Preserve and receive"), icon:8) { Task { await model.sync(returning: false, host: host) } }
            }
    }
}

struct PackView: View {
    @EnvironmentObject var model: WalkerModel
    var body: some View {
        List {
            Section(L("Pokémon")) { ForEach(0..<3) { n in Text(pokemon(n)) } }
            Section(L("Friend gifts")) { ForEach(0..<10) { n in Text(model.friendItem(n)) } }
            Section(L("Items")) { ForEach(0..<3) { n in let id = model.packID(item: true, slot: n); Text(L("Slot {0}: {1}", String(describing: n + 1), String(describing: WalkerCore.item(Int64(id))))) } }
        }.navigationTitle(L("Your pack"))
    }
    private func pokemon(_ n: Int) -> String {
        let id = model.packID(item: false, slot: n)
        return L("Slot {0}: {1}", String(describing: n + 1), String(describing: id > 0 && id < 494 ? WalkerCore.species(Int64(id)) : L("Empty")))
    }
}
struct TrainerView: View {
    @EnvironmentObject var model: WalkerModel
    var body: some View {
        List {
            LabeledContent(L("Trainer"), value: model.text(0)); LabeledContent(L("Route"), value: model.text(2))
            LabeledContent(L("Friendship"), value: "\(model.info[8]) / 255")
            LabeledContent(L("Today"), value: "\(model.info[4]) steps")
            LabeledContent(L("Lifetime"), value: "\(model.info[2]) steps")
            Text(L("Return earned watts to HGSS to contribute toward unlocking routes. The current route's encounter and item tables come from your walker."))
        }.navigationTitle(L("Trainer card"))
    }
}

struct ProfilesView: View {
    @EnvironmentObject var model: WalkerModel
    @State private var name = ""
    @State private var naming = false
    @State private var creating = false
    var body: some View {
        Form {
            Section {
                Text(L("All active profiles earn steps. Each profile keeps its own Pokémon, progress, trainer pairing and recovery copies."))
                if !model.message.isEmpty { Text(model.message).foregroundStyle(WalkerTheme.gold) }
                ForEach(model.profiles) { profile in
                    Button {
                        model.selectProfile(profile.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Text((profile.id == model.selectedProfileID ? L("Selected · ") : "") + profile.name)
                            Text(model.profileSummary(profile.id)).font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(model.busy)
                }
            }
            Section {
                Button(L("Add walker profile"), icon:6) { name = ""; creating = true; naming = true }.disabled(model.busy)
                Button(L("Rename selected profile"), icon:6) { name = model.profileName; creating = false; naming = true }.disabled(model.busy)
                Text(L("To remove a Pokémon, select its profile and use Settings > Delete active walker. Recovery snapshots remain separate."))
            }
        }.navigationTitle(L("Walker profiles"))
            .alert(creating ? L("Add walker profile") : L("Rename profile"), isPresented: $naming) {
                TextField(L("Profile name"), text: $name)
                Button(L("Save"), icon:17) { if creating { model.createProfile(name) } else { model.renameProfile(name) } }
                Button(L("Cancel"), role: .cancel) { }
            }
    }
}


@MainActor final class ClassicAudio: ObservableObject {
    private var player: AVAudioPlayer?
    func play(_ data: Data, volume: Int) {
        stop(); guard !data.isEmpty, volume > 0 else { return }
        do { try AVAudioSession.sharedInstance().setCategory(.ambient); player = try AVAudioPlayer(data: data); player?.volume = volume == 1 ? 0.25 : 0.5; player?.play() } catch { player = nil }
    }
    func stop() { player?.stop(); player = nil }
}
struct WalkerVisitDisplay: View {
    @EnvironmentObject var model: WalkerModel
    @StateObject private var audio = ClassicAudio()
    let playback: WalkerVisitPlayback

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.12)) { _ in
            if let pixels = playback.frame() {
                WalkerLCDShell(pixels: pixels, contrast: model.state.classicContrast ?? 1)
                    .frame(height: 340)
                    .accessibilityLabel(L("Pokéwalker visit display"))
            }
        }
        .task(id: playback.id) {
            do {
                try await Task.sleep(for: .seconds(4))
                audio.play(model.classicSound(9), volume: model.state.classicVolume ?? 2)
                try await Task.sleep(for: .seconds(4))
                audio.play(model.classicSound(6), volume: model.state.classicVolume ?? 2)
            } catch { audio.stop() }
        }
        .onDisappear { audio.stop() }
    }
}
struct ProfileVisitView: View {
    @EnvironmentObject var model: WalkerModel
    @State private var target: String?
    @State private var playback: WalkerVisitPlayback?
    var body: some View {
        List {
            if let playback { WalkerVisitDisplay(playback: playback) }
            Text(L("The Pokémon play together and each Pokewalker receives a gift. The same two devices can meet once per day. Partners remain in their own profiles."))
            ForEach(model.profiles.filter { $0.id != model.selectedProfileID }) { profile in
                Button(profile.name) { target = profile.id }.disabled(!model.usable)
            }
            if !model.message.isEmpty { Text(model.message) }
        }.navigationTitle(L("Connect another Pokewalker"))
            .confirmationDialog(L("Connect these two profiles? Both gifts are saved together before success."), isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }), titleVisibility: .visible) {
                Button(L("Connect"), icon:18) { if let target { playback = model.visit(target) }; target = nil }
            }
    }
}
struct ClassicWalkerView: View {
    @AppStorage("menuHoldMilliseconds") private var menuHoldMilliseconds = 1000
    private var menuHoldSeconds: Double { Double([250,500,1000,1500,2000,3000].contains(menuHoldMilliseconds) ? menuHoldMilliseconds:1000)/1000 }
    var initiallyClassic = true
    var initialButton: Int32 = -1
    @State private var classicOnly = true
    @EnvironmentObject var model: WalkerModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var audio = ClassicAudio()
    @State private var values = [Int32](repeating: 0, count: 40)
    @State private var pixels = [UInt8](repeating: 0, count: 6144)
    @State private var initialized = false
    @State private var showPeers = false
    @State private var showConsole = false
    @State private var profile = ""
    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private var milliseconds: UInt32 { UInt32(truncatingIfNeeded: UInt64(ProcessInfo.processInfo.systemUptime * 1000)) }
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                WalkerLCDShell(pixels:pixels,contrast:Int(values[20]),onPress:{ press(Int32($0)) },onCentreHold:{ press(3) }).frame(height:340)
                Toggle(L("Classic mode"),isOn:$classicOnly).tint(WalkerTheme.mint)
                if !classicOnly {
                    HStack {
                        Button("◀") { press(0) }
                        Button("●") { press(1) }
                            .highPriorityGesture(LongPressGesture(minimumDuration:menuHoldSeconds).exclusively(before:TapGesture()).onEnded { action in
                                switch action { case .first(true): press(3);case .second: press(1);default: break }
                            })
                        Button("▶") { press(2) }
                    }
                    WalkerDetailsView()
                    if !model.message.isEmpty { Text(model.message).font(.callout) }
                    Button(L("Back to app")) { dismiss() }
                }
            }.padding().toolbar(.hidden,for:.navigationBar)
                .sheet(isPresented:$showPeers) { NavigationStack { ConnectionChoiceView() }.environmentObject(model) }
                .sheet(isPresented:$showConsole) { NavigationStack { SyncView() }.environmentObject(model) }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            classicOnly = initiallyClassic
            profile = model.selectedProfileID
            values[19] = Int32(model.state.classicVolume ?? 2)
            values[20] = Int32(model.state.classicContrast ?? 1)
            press(initialButton)
        }
        .onReceive(clock) { _ in if !showPeers && !showConsole { press(-1) } }
        .onDisappear { audio.stop() }
    }
    private func press(_ button:Int32) {
        guard initialized, profile==model.selectedProfileID, model.usable else { audio.stop();return }
        model.classicInput(button,values:&values,milliseconds:milliseconds)
        guard model.usable else { audio.stop();return }
        if values[10]>0 { let score=Int(values[10]-1);values[10]=0;audio.play(model.classicSound(score),volume:Int(values[19])) }
        pixels=model.classicFrame(values,milliseconds:milliseconds)
        if values[0]==10 { values[0]=0;showPeers=true;audio.stop() }
        else if values[0]==8 && values[2]==1 { values[2]=0;showConsole=true;audio.stop() }
    }
}

private enum CompanionLanguage {
    static let codes = ["en", "es", "fr", "de", "it", "ja", "ko"]
    static let names = ["English", "Español", "Français", "Deutsch", "Italiano", "日本語", "한국어"]
}

func companionLanguageIndex() -> Int32 {
    let code = UserDefaults.standard.string(forKey: "companionLanguage") ?? "en"
    return Int32(CompanionLanguage.codes.firstIndex(of: code) ?? 0)
}

func L(_ key: String, _ values: String...) -> String {
    let index = Int(companionLanguageIndex())
    let text = index > 0 ? (companionTranslations[key]?[index - 1] ?? key) : key
    if values.isEmpty { return text }
    let parts = text.components(separatedBy: "{")
    return parts.dropFirst().reduce(parts[0]) { result, part in
        guard let end = part.firstIndex(of: "}"), let item = Int(part[..<end]),
              values.indices.contains(item) else { return result + "{" + part }
        return result + values[item] + part[part.index(after: end)...]
    }
}

private let companionTranslations: [String: [String]] = [
    "Connect": ["Conectar", "Connexion", "Verbinden", "Connetti", "接続", "연결"],
    "Disconnect": ["Desconectar", "Déconnecter", "Trennen", "Disconnetti", "切断", "연결 해제"],
    "Pokémon": ["Pokémon", "Pokémon", "Pokémon", "Pokémon", "ポケモン", "포켓몬"],
    "Time-based": ["Por tiempo", "Par minuterie", "Zeitgesteuert", "A tempo", "タイマー", "타이머"],
    "{0} steps · {1} watts": ["{0} pasos · {1} vatios", "{0} pas · {1} watts", "{0} Schritte · {1} Watt", "{0} passi · {1} watt", "{0}歩 · {1}ワット", "{0}걸음 · {1}와트"],
    " · On phone": [" · Por teléfono", " · Au téléphone", " · Am Telefon", " · Al telefono", " ・電話時", " · 전화"],
    " · Return pending": [" · Retorno pendiente", " · Retour en attente", " · Rückkehr noch ausstehend", " · Ritorno in sospeso", " · リターン ペンディング", " · 반환 pending"],
    " · Revoked": [" · Revoque", " · Révisée", " · widerrufen", " · Voto", " · 退会", " · 개정"],
    ", and the": [", y", ", et le", ", und die", ", e", "と、", ", 그리고"],
    "0.25 seconds": ["0,25 segundos", "0,25 seconde", "0,25 Sekunden", "0,25 secondi", "0.25秒", "0.25초"],
    "0.5 seconds": ["0,5 segundos", "0,5 seconde", "0,5 Sekunden", "0,5 secondi", "0.5秒", "0.5초"],
    "1 second": ["1 segundo", "1 seconde", "1 Sekunde", "1 secondo", "1秒", "1초"],
    "1.5 seconds": ["1,5 segundos", "1,5 seconde", "1,5 Sekunden", "1,5 secondi", "1.5秒", "1.5초"],
    "2 seconds": ["2 segundos", "2 secondes", "2 Sekunden", "2 secondi", "2秒", "2초"],
    "3 seconds": ["3 segundos", "3 secondes", "3 Sekunden", "3 secondi", "3秒", "3초"],
    "A 16-byte phone session token is required.": ["Se requiere una sesión telefónica de 16 bytes.", "Un jeton téléphonique de 16 octets est nécessaire.", "Ein 16-Byte-Telefonsitzungstoken ist erforderlich.", "È necessario un token di sessione di telefono di 16 byte.", "16バイトの電話セッショントークンが必要です。", "16 바이트 전화 세션 토큰이 필요합니다."],
    "A companion for the virtual Pokéwalker in SD Transporter. Developed by Shinygati.": ["Un compañero para el virtual Pokéwalker en SD Transporter. Desarrollado por Shinygati.", "Un compagnon pour le virtuel Pokéwalker dans SD Transporter. Développé par Shinygati.", "Ein Begleiter für die virtuelle Pokéwalker SD Transporter, entwickelt von Shinygati.", "Un compagno per il virtuale Pokéwalker in SD Transporter. Sviluppato da Shinygati.", "仮想のための仲間 Pokéwalker SDトランスポーター。Shinygatiによって開発される。", "가상의 동반자 Pokéwalker SD 운송업자. Shinygati에 의해 개발."],
    "A retired session record is damaged. It remains blocked.": ["Se daña un registro de sesión retirado y se mantiene bloqueado.", "Un record de session à la retraite est endommagé. Il reste bloqué.", "Ein Sitzungsprotokoll aus dem Ruhestand ist beschädigt und bleibt blockiert.", "Un record di sessione in pensione è danneggiato, rimane bloccato.", "退職したセッション記録が破損しています。ブロックされたままです。", "은퇴 세션 레코드가 손상되어 있습니다. 차단됩니다."],
    "A return must contain exactly 65536 bytes.": ["Un retorno debe contener exactamente 65536 bytes.", "Un retour doit contenir exactement 65536 octets.", "Eine Rückgabe muss genau 65536 Bytes enthalten.", "Un ritorno deve contenere esattamente 65536 byte.", "リターンは正確に65536バイトを含む必要があります。", "반환은 정확히 65536 바이트를 포함해야합니다."],
    "About": ["Acerca de", "À propos", "Über die App", "Informazioni", "アプリ情報", "앱 정보"],
    "About Pokewalker": ["Acerca de Pokewalker", "À propos Pokewalker", "Über die App Pokewalker", "Informazioni Pokewalker", "アプリ情報 Pokewalker", "앱 정보 Pokewalker"],
    "Accept · 30 watts": ["Aceptar · 30 vatios", "Accepter · 30 watts", "Akzeptieren · 30 Watt", "Accettare · 30 watt", "受け入れ・30ワット", "수용 · 30 와트"],
    "Activity permissions support physical steps. Android notification and foreground-service permissions support walking while the screen is off. Bluetooth permissions support nearby-phone visits and battles. On older Android versions, Bluetooth discovery also requires location permission; the app does not request or store your geographic location.": ["Los permisos de actividad admiten pasos físicos. La notificación de Android y los permisos de servicio subterráneo soportan caminar mientras la pantalla está apagada. Bluetooth permisos admiten visitas telefónicas cercanas y batallas. En versiones anteriores de Android, Bluetooth El descubrimiento también requiere permiso de ubicación; la aplicación no solicita ni almacena su ubicación geográfica.", "Les permissions d'activité supportent les étapes physiques. Notification Android et les permissions de premier plan supportent la marche pendant que l'écran est éteint. Bluetooth les permissions supportent les visites et les batailles téléphoniques à proximité. Bluetooth découverte nécessite également la permission de l'emplacement; l'application ne demande ni ne stocke votre emplacement géographique.", "Aktivitätsberechtigungen unterstützen physische Schritte. Android-Benachrichtigung und Vordergrund-Service-Berechtigungen unterstützen das Gehen, während der Bildschirm ausgeschaltet ist. Bluetooth Berechtigungen unterstützen Telefonbesuche und Gefechte in der Nähe. Bluetooth Discovery erfordert auch die standorterlaubnis; die app fordert oder speichert ihren geografischen standort nicht an.", "Le autorizzazioni di attività supportano i passaggi fisici. La notifica di Android e le autorizzazioni di primo piano-servizio supportano a piedi mentre lo schermo è spento. Bluetooth le autorizzazioni supportano le visite telefoniche nelle vicinanze e le battaglie. Bluetooth scoperta richiede anche il permesso di posizione; l'app non richiede o memorizza la tua posizione geografica.", "活動許可は、物理的なステップをサポートしています。 画面が消えている間、Androidの通知とフォアグラウンドサービスの許可は、ウォーキングをサポートしています。 Bluetooth 許可は、近くの電話訪問と戦いをサポートしています。 古いAndroidバージョンでは、 Bluetooth 発見はまた、位置の許可を必要としています。アプリは、あなたの地理的な位置を要求または保存しません。", "활동 허가는 물리적 단계를 지원합니다. Android 알림 및 전경 서비스 권한은 화면이 꺼져있는 동안 걷습니다. Bluetooth 근처의 폰 방문 및 전투를 지원합니다. 이전 Android 버전에서 Bluetooth 또한 발견은 위치 권한이 필요합니다. 앱은 요청하거나 지리적 위치를 저장하지 않습니다."],
    "Add walker profile": ["Añadir perfil de walker", "Ajouter un profil marcheur", "Walker-Profil hinzufügen", "Aggiungi il profilo di walker", "ウォーカープロファイルの追加", "Walker 프로필 추가"],
    "Adds Master Ball, PP items, TMs, vitamins, Rare Candy, EV-training items, evolution items, held items and Heart Scales. 92% of Dowsing finds still use the course. Off by default. Battle rewards expand only when both phones enable this option.": ["Añade Master Ball, elementos de PP, TMs, vitaminas, Rare Candy, elementos de formación EV, elementos de evolución, artículos mantenidos y escalas cardíacas. 92% de Dowsing encuentra todavía utilizar el curso. De forma predeterminada. Las recompensas de batalla se expanden sólo cuando ambos teléfonos permiten esta opción.", "Ajoute Master Ball, PP items, TMs, vitamines, Rare Candy, EV-training items, evolution items, holding items et Heart Scales. 92% de Dowsing trouve toujours utiliser le cours. Off par défaut. Les récompenses de bataille augmentent seulement lorsque les deux téléphones activent cette option.", "Fügt Master Ball, PP-Artikel, TMs, Vitamine, seltene Süßigkeiten, EV-Trainingsartikel, Evolutionsartikel, gehaltene Gegenstände und Herzwaagen hinzu. 92% Dowsing findet immer noch den Kurs. Off standardmäßig. Kampfbelohnungen werden nur erweitert, wenn beide Telefone diese Option aktivieren.", "Aggiunge Master Ball, articoli PP, TMs, vitamine, Rare Candy, elementi di formazione EV, elementi di evoluzione, oggetti tenuti e scale di cuore. 92% di Dowsing trova ancora utilizzare il corso. Off per impostazione predefinita. I premi di battaglia si espandono solo quando entrambi i telefoni abilitano questa opzione.", "マスターボール、PPアイテム、TM、ビタミン、レアキャンデー、EVトレインアイテム、進化アイテム、保持アイテム、ハートスケールを追加します。 92% Dowsing では、コースをまだ使用しています。デフォルトではオフです。両方の携帯電話がこのオプションを有効にすると、バトルリワードが拡大します。", "마스터 볼, PP 항목, TM, 비타민, 희귀 캔디, EV 트레인 아이템, 진화 항목, 개최 된 항목 및 심장 규모를 추가합니다. 92% Dowsing은 여전히 코스를 사용합니다. 기본적으로 떨어져. 배틀 보상은이 옵션을 사용할 때만 확장됩니다."],
    "After a confirmed return, the active Pokémon is removed from this phone. An unconfirmed return remains locked for retry. Deleting an active profile's Pokémon preserves a recovery copy first and releases the profile's trainer pairing. Completed and deleted transfer records remain in private storage to prevent an older file from reactivating the same session.": ["Después de un retorno confirmado, el Pokémon activo se retira de este teléfono. Un retorno no confirmado permanece bloqueado para la reingresación. Eliminar el Pokémon de un perfil activo preserva una copia de recuperación primero y libera el emparejamiento del entrenador del perfil. Los registros de transferencia completados y eliminados permanecen en almacenamiento privado para evitar que un archivo mayor reactivara la misma sesión.", "Après un retour confirmé, le Pokémon actif est retiré de ce téléphone. Un retour non confirmé reste verrouillé pour réessayer. Suppression d'un profil actif Le Pokémon conserve une copie de récupération en premier et libère l'appariement du formateur du profil. Les enregistrements de transfert complétés et supprimés restent dans un stockage privé pour empêcher un fichier plus ancien de réactiver la même session.", "Nach einer bestätigten Rückgabe wird das aktive Pokémon von diesem Telefon entfernt. Eine unbestätigte Rückgabe bleibt für die Wiederholung gesperrt. Das Löschen eines aktiven Profils behält eine Wiederherstellungskopie vor und gibt die Trainerpaarung des Profils frei. Abgeschlossene und gelöschte Transferdatensätze bleiben im privaten Speicher, um zu verhindern, dass eine ältere Datei die gleiche Sitzung wieder aktiviert.", "Dopo un ritorno confermato, il Pokémon attivo viene rimosso da questo telefono. Un ritorno non confermato rimane bloccato per la riprovazione. Eliminando un profilo attivo Pokémon conserva prima una copia di recupero e rilascia l'accoppiamento del formatore del profilo. I record di trasferimento completi e cancellati rimangono in archiviazione privata per impedire a un file più vecchio di riattivare la stessa sessione.", "確認されたリターンの後、アクティブなポケモンは、この携帯電話から削除されます。 未確認のリターンは、再試行のためにロックされます。 アクティブなプロファイルのポケモンを削除すると、プロファイルのトレーナーのペアリングが最初に回復コピーを保存し、リリースされます。 完了および削除された転送レコードは、同じセッションを再活性化することを防ぐため、プライベートストレージに残ります。", "확인된 후, 활성 Pokémon은 이 전화에서 제거됩니다. 통일되지 않은 반품은 재발을 위해 잠겨 있습니다. 활성 프로파일의 Pokémon을 삭제하면 복구 사본을 먼저 보존하고 프로필 트레이너 페어링을 해제합니다. 완료 및 삭제 된 전송 레코드는 동일한 세션을 활성화하여 이전 파일을 방지하기 위해 개인 저장소에 남아 있습니다."],
    "All active profiles earn steps. Each profile keeps its own Pokémon, progress, trainer pairing and recovery copies.": ["Todos los perfiles activos ganan pasos. Cada perfil mantiene su propio Pokémon, progreso, emparejamiento de entrenadores y copias de recuperación.", "Tous les profils actifs gagnent des étapes. Chaque profil conserve ses propres Pokémon, Progress, coach appariage et copies de récupération.", "Alle aktiven Profile erhalten Schritte. Jedes Profil behält seine eigenen Pokémon-, Fortschritts-, Trainerpaarungs- und Wiederherstellungskopien.", "Ogni profilo mantiene il proprio Pokémon, il progresso, l'accoppiamento dei formatori e le copie di recupero.", "すべてのアクティブなプロファイルは、ステップを獲得します。各プロファイルは、独自のポケモン、進行状況、トレーナーのペアリングと回復コピーを保持します。", "모든 활성 프로필은 단계가 적립됩니다. 각 프로필은 자신의 Pokémon, progress, trainer pairing and recovery copy를 유지합니다."],
    "An unfinished receive retries the same session. Use the same console.": ["Una inacabada recibe la misma sesión. Usa la misma consola.", "Un reçu inachevé récupère la même session. Utilisez la même console.", "Ein unfertiger Empfang wiederholt dieselbe Sitzung. Verwenden Sie dieselbe Konsole.", "Un incompiuto riceve ripetizioni della stessa sessione.", "未完成の受信は、同じセッションを受信します。同じコンソールを使用します。", "unfinished는 동일한 세션을 수신합니다. 동일한 콘솔을 사용하십시오."],
    "Another profile": ["Otro perfil", "Autre profil", "Weiteres Profil", "Un altro profilo", "別のプロフィール", "다른 프로필"],
    "Back to app": ["Volver a la aplicación", "Retour à l'application", "Zurück zur App", "Torna all'app", "アプリのバックアップ", "앱으로 가기"],
    "Back to main LCD": ["Volver al LCD principal", "Retour à l'écran LCD principal", "Zurück zum Haupt-LCD", "Ritorno al LCD principale", "主LCDに戻る", "메인 LCD로 돌아가기"],
    "Battle acknowledgement does not match.": ["El reconocimiento de batalla no coincide.", "La reconnaissance de la bataille ne correspond pas.", "Battle Acknowledgement stimmt nicht überein.", "Il riconoscimento della battaglia non corrisponde.", "戦いの承認は一致しません。", "배틀 승인은 일치하지 않습니다."],
    "Battle complete. Better luck next time.": ["Batalla completa, mejor suerte la próxima vez.", "La prochaine fois, tu auras plus de chance.", "Battle complete. Mehr Glück beim nächsten Mal.", "Meglio la prossima volta.", "戦いは完了します。 次回は運が良くなります。", "전투 완료. 더 나은 행운 다음 시간."],
    "Battle entry was not saved.": ["La entrada de batalla no fue salvada.", "L'entrée de la bataille n'a pas été sauvée.", "Der Kampfeintritt wurde nicht gerettet.", "L'entrata della battaglia non è stata salvata.", "バトルエントリーは保存できませんでした。", "배틀 엔트리는 저장되지 않았습니다."],
    "Battle result failed verification.": ["El resultado de la batalla falló la verificación.", "La vérification du résultat de la bataille a échoué.", "Die Bestätigung des Schlachtergebnisses ist fehlgeschlagen.", "Il risultato della battaglia ha fallito la verifica.", "バトル結果が検証に失敗しました。", "전투 결과가 검증되지 않았습니다."],
    "Battle reward": ["Batalla recompensa", "Récompense de bataille", "Kampfbelohnung", "Ricompenso di battaglia", "バトルリワード", "배틀 보상"],
    "Battle reward could not be stored.": ["La recompensa de batalla no puede ser almacenada.", "La récompense de la bataille ne pouvait pas être stockée.", "Die Kampfbelohnung konnte nicht gespeichert werden.", "La ricompensa di battaglia non poteva essere memorizzata.", "バトルリワードは保存できません。", "배틀 보상은 저장되지 않을 수 있습니다."],
    "Battle reward saved.": ["Recompensa de batalla salvada.", "Récompense de bataille sauvée.", "Battle reward gerettet.", "Ricompenso di battaglia salvato.", "バトルリワードが保存されました。", "저장되는 배틀 보상."],
    "Battle state does not match.": ["El estado de batalla no coincide.", "L'état de bataille ne correspond pas.", "Battle State passt nicht zusammen.", "Lo stato di battaglia non corrisponde.", "バトル状態が一致しません。", "전투 상태는 일치하지 않습니다."],
    "Battles use retained moves, power, accuracy and PP. Status moves brace against the next attack. Type matchups and other special effects are not simulated.": ["Las batallas utilizan movimientos retenidos, potencia, precisión y PP. El estado se mueve contra el siguiente ataque. Las coincidencias tipo y otros efectos especiales no se simulan.", "Les batailles utilisent les mouvements retenus, la puissance, la précision et PP. Les mouvements d'état se mettent en avant contre la prochaine attaque.", "Gefechte verwenden behaltene Züge, Kraft, Genauigkeit und PP. Status bewegt sich gegen den nächsten Angriff. Typ-Matchups und andere Spezialeffekte werden nicht simuliert.", "Le battaglie usano le mosse, la potenza, l'accuratezza e il PP. Status muove il freno contro il prossimo attacco.", "バトルは、保持された動き、力、精度、PPを使用します。 ステータスは、次の攻撃に対して括弧を動かします。 種類別れやその他の特殊効果はシミュレートされません。", "Battles use keeped moves, power, Accuracy and PP. Status moves brace against the next attack. 유형 matchups 및 기타 특수 효과는 시뮬레이션되지 않습니다."],
    "Bluetooth characteristics are unavailable.": ["Bluetooth las características no están disponibles.", "Bluetooth les caractéristiques ne sont pas disponibles.", "Bluetooth Eigenschaften sind nicht verfügbar.", "Bluetooth caratteristiche non sono disponibili.", "Bluetooth 特性は利用できません。", "Bluetooth 특성은 사용할 수 없습니다."],
    "Bluetooth connection failed.": ["Bluetooth La conexión falló.", "Bluetooth La connexion a échoué.", "Bluetooth Verbindung fehlgeschlagen.", "Bluetooth la connessione è fallita.", "Bluetooth 接続が失敗しました。", "Bluetooth 연결 실패."],
    "Bluetooth connection timed out.": ["Bluetooth Conexion cedida.", "Bluetooth connexion programmée.", "Bluetooth Die verbindung wurde ausgeschaltet.", "Bluetooth la connessione è scaduta.", "Bluetooth 接続タイムアウト。", "Bluetooth 연결 시간."],
    "Bluetooth disconnected. Your Pokémon remains on this phone.": ["Bluetooth Tu Pokémon permanece en este teléfono.", "Bluetooth Votre Pokémon reste sur ce téléphone.", "Bluetooth Ihr Pokémon bleibt auf diesem Telefon.", "Bluetooth Il tuo Pokémon rimane su questo telefono.", "Bluetooth お持ちのポケモンは、この携帯電話に残っています。", "Bluetooth 분리. 당신의 Pokémon은이 전화에 남아 있습니다."],
    "Bluetooth fragment is out of order.": ["Bluetooth El fragmento está fuera de orden.", "Bluetooth fragment est hors de règle.", "Bluetooth Das Fragment ist nicht in Ordnung.", "Bluetooth Il frammento e' fuori uso.", "Bluetooth 断片は注文から出ます。", "Bluetooth 파편은 순서에서 입니다."],
    "Bluetooth is not connected.": ["Bluetooth no está conectado.", "Bluetooth n'est pas connecté.", "Bluetooth nicht verbunden ist.", "Bluetooth non è collegato.", "Bluetooth 接続されていません。", "Bluetooth 연결되지 않습니다."],
    "Bluetooth is used only when you open nearby-phone visits or battles. Connected phones exchange the trainer, Pokémon, move, sprite and step information needed for that activity. Visits and friendly battles do not transfer ownership of either Pokémon. Bluetooth discovery stops when you leave the connection screen.": ["Bluetooth solo se utiliza cuando se abren visitas telefónicas cercanas o batallas. Los teléfonos conectados intercambian el entrenador, Pokémon, mueven, sprite y el paso de la información necesaria para esa actividad. Visitas y batallas amistosas no transfieren la propiedad de ni Pokémon. Bluetooth El descubrimiento se detiene cuando usted deja la pantalla de conexión.", "Bluetooth Les téléphones connectés échangent l'entraîneur, Pokémon, bougent, spritent et avancent les informations nécessaires à cette activité. Les visites et les batailles amicales ne transfèrent pas la propriété de Pokémon. Bluetooth La découverte s'arrête lorsque vous quittez l'écran de connexion.", "Bluetooth Vernetzte Telefone tauschen den Trainer, Pokémon, Move, Sprite und Schrittinformationen aus, die für diese Aktivität benötigt werden. Besuche und Freundschaftskämpfe übertragen nicht das Eigentum an den beiden Pokémon. Bluetooth Discovery stoppt, wenn Sie den Verbindungsbildschirm verlassen.", "Bluetooth I telefoni collegati scambiano il formatore, Pokémon, spostano, sprite e passo informazioni necessarie per tale attività. Visite e battaglie amichevoli non trasferiscono la proprietà di Pokémon. Bluetooth la scoperta si ferma quando si lascia la schermata di connessione.", "Bluetooth 近隣の電話の訪問や戦闘を開いたときにのみ使用されます。 接続された電話は、トレーナー、ポケモン、移動、スプライト、およびその活動に必要なステップ情報を交換します。 訪問とフレンドリーな戦いは、どちらかのポケモンの所有権を譲渡しません。 Bluetooth 接続画面を離れると発見が止まります。", "Bluetooth 가까운 전화 방문이나 전투를 열 때만 사용됩니다. 연결 전화 교환 트레이너, Pokémon, 이동, 스프라이트 및 그 활동에 필요한 단계 정보. Visits and friendly battles do not transfer 소유권 of one Pokémon. Bluetooth 연결 화면을 떠날 때 발견 중지."],
    "Bluetooth message changed during transfer.": ["Bluetooth mensaje cambiado durante la transferencia.", "Bluetooth message changé pendant le transfert.", "Bluetooth Die Nachricht wurde während der Übertragung geändert.", "Bluetooth il messaggio è cambiato durante il trasferimento.", "Bluetooth 転送中にメッセージが変更されました。", "Bluetooth 메시지가 전송 중 변경됩니다."],
    "Bluetooth message checksum failed.": ["Bluetooth El chequeo de mensaje falló.", "Bluetooth La somme de contrôle du message a échoué.", "Bluetooth Message Checksum ist fehlgeschlagen.", "Bluetooth il checksum del messaggio non è riuscito.", "Bluetooth メッセージチェックサムが失敗しました。", "Bluetooth 메시지 체크섬은 실패했습니다."],
    "Bluetooth message is too large.": ["Bluetooth El mensaje es demasiado grande.", "Bluetooth Le message est trop grand.", "Bluetooth Die Botschaft ist zu groß.", "Bluetooth il messaggio è troppo grande.", "Bluetooth メッセージが大きすぎる。", "Bluetooth 메시지가 너무 크다."],
    "Bluetooth message starts in the middle.": ["Bluetooth El mensaje comienza en el medio.", "Bluetooth le message commence au milieu.", "Bluetooth Die Nachricht beginnt in der Mitte.", "Bluetooth il messaggio inizia nel mezzo.", "Bluetooth 途中でメッセージが始まります。", "Bluetooth 메시지는 중간에 시작합니다."],
    "Bluetooth notification setup failed.": ["Bluetooth La configuración de notificación falló.", "Bluetooth La configuration de la notification a échoué.", "Bluetooth Benachrichtigungsaufbau fehlgeschlagen.", "Bluetooth l'impostazione di notifica è fallita.", "Bluetooth 通知設定が失敗しました。", "Bluetooth 알림 설정 실패."],
    "Bluetooth read failed.": ["Bluetooth leer falló.", "Bluetooth lire a échoué.", "Bluetooth lesen fehlgeschlagen.", "Bluetooth leggere fallita.", "Bluetooth 失敗しました。", "Bluetooth 실패를 읽으십시오."],
    "Bluetooth retry differs.": ["Bluetooth la retry difiere.", "Bluetooth Retry diffère.", "Bluetooth Retry unterscheidet sich.", "Bluetooth retry differisce.", "Bluetooth 再試行は異なります。", "Bluetooth retry는 다릅니다."],
    "Bluetooth service could not be published.": ["Bluetooth el servicio no puede ser publicado.", "Bluetooth n'a pas pu être publié.", "Bluetooth Der Dienst konnte nicht veröffentlicht werden.", "Bluetooth il servizio non poteva essere pubblicato.", "Bluetooth サービスは公開できませんでした。", "Bluetooth 서비스는 간행할 수 없습니다."],
    "Bluetooth session does not match.": ["Bluetooth la sesión no coincide.", "Bluetooth la session ne correspond pas.", "Bluetooth Session passt nicht zusammen.", "Bluetooth la sessione non corrisponde.", "Bluetooth セッションは一致しません。", "Bluetooth 세션은 일치하지 않습니다."],
    "Bluetooth write failed.": ["Bluetooth escribir falló.", "Bluetooth écrire a échoué.", "Bluetooth Schreiben fehlgeschlagen.", "Bluetooth scrivere fallita.", "Bluetooth 失敗しました。", "Bluetooth 쓰기 실패."],
    "Both Pokemon must be active on this phone and not syncing.": ["Ambos Pokemon deben estar activos en este teléfono y no sincronizarse.", "Les deux Pokemon doivent être actifs sur ce téléphone et ne pas synchroniser.", "Beide Pokémon müssen auf diesem Telefon aktiv sein und nicht synchronisieren.", "Entrambi i Pokemon devono essere attivi su questo telefono e non sincronizzazione.", "ポケモンは、この携帯電話でアクティブにし、同期してはならない。", "Pokemon 모두는이 휴대 전화에서 활성화하고 동기화하지 않아야합니다."],
    "Both phones must choose the same activity.": ["Ambos teléfonos deben elegir la misma actividad.", "Les deux téléphones doivent choisir la même activité.", "Beide Telefone müssen die gleiche Aktivität wählen.", "Entrambi i telefoni devono scegliere la stessa attività.", "どちらの携帯電話も同じ活動を選択する必要があります。", "두 전화는 동일한 활동을 선택해야합니다."],
    "Both players must accept the 30-watt entry cost. ": ["Ambos jugadores deben aceptar el costo de entrada de 30 vatios. ", "Les deux joueurs doivent accepter le coût d'entrée de 30 watts. ", "Beide Spieler müssen die 30-Watt-Eintrittskosten akzeptieren. ", "Entrambi i giocatori devono accettare il costo di ingresso di 30 watt. ", "両プレイヤーは30ワットのエントリー費用を承諾しなければなりません。 ", "두 선수는 30 와트 입력 비용을 받아야 합니다. "],
    "Both players pay 30 watts after accepting. Winner receives a rare item reward. Expanded items must be enabled on both phones; otherwise rewards use course items.": ["Ambos jugadores pagan 30 vatios después de aceptar. Ganador recibe una rara recompensa de artículo. Los artículos ampliados deben ser habilitados en ambos teléfonos; de lo contrario, las recompensas utilizan los elementos del curso.", "Les deux joueurs paient 30 watts après avoir accepté. Le gagnant reçoit une récompense d'article rare. Les articles élargis doivent être activés sur les deux téléphones; sinon les récompenses utilisent des éléments de cours.", "Beide Spieler zahlen 30 Watt nach dem Akzeptieren. Der Gewinner erhält eine Belohnung für seltene Gegenstände. Erweiterte Gegenstände müssen auf beiden Telefonen aktiviert sein; ansonsten verwenden Belohnungen Kursgegenstände.", "Entrambi i giocatori pagano 30 watt dopo l'accettazione. Vincitore riceve una rara ricompensa dell'elemento. Gli articoli espansi devono essere abilitati su entrambi i telefoni; altrimenti i premi usano gli elementi del corso.", "プレイヤーは、受諾後30ワットの支払いをします。 受賞者は、まれなアイテム報酬を受け取ります。 拡大されたアイテムは、両方の携帯電話で有効にする必要があります。 それ以外の場合は、コースアイテムを使用する報酬。", "두 플레이어는 수락 후 30 와트를 지불합니다. 수상자는 희귀 한 아이템 보상을받습니다. 확장 된 항목은 전화 모두에서 활성화해야합니다. 그렇지 않으면 보상 사용 과정 항목."],
    "Cancel": ["Cancelar", "Annuler", "Abbrechen", "Annulla", "キャンセル", "취소"],
    "Caught: {0}": ["Atrapado: {0}", "Pris: {0}", "gefangen: {0}", "Caught: {0}", "キャッチ: {0}", "태그: {0}"],
    "Choose two different Pokéwalkers.": ["Elija dos diferentes Pokéwalkers.", "Choisissez deux différentes Pokéwalkers.", "Wählen Sie zwei verschiedene Pokéwalkers.", "Scegli due diversi Pokéwalkers.", "2つの異なる選択 Pokéwalkers.", "두 가지 다른 선택 Pokéwalkers."],
    "Claim battle reward": ["Reclamación de la recompensa de batalla", "Réclamation de la récompense de bataille", "Claim Battle Reward", "Rimborso di battaglia", "クレームバトル報酬", "Claim 배틀 보상"],
    "Claim or leave your battle reward before returning.": ["Reclame o deje su recompensa de batalla antes de regresar.", "Réclamez ou laissez votre récompense de combat avant de revenir.", "Beanspruchen oder verlassen Sie Ihre Kampfbelohnung, bevor Sie zurückkehren.", "Rivendica o lascia la tua ricompensa di battaglia prima di tornare.", "戻り前に戦いの報酬を主張するか、残します。", "클레임 또는 반환하기 전에 전투 보상을 남길."],
    "Claim or leave your previous battle reward first.": ["Reclame o deje su recompensa de batalla anterior primero.", "Réclamez ou laissez d'abord votre précédente récompense de combat.", "Beanspruche oder lass deine vorherige Kampfbelohnung zuerst.", "Rivendica o lascia prima il tuo precedente premio di battaglia.", "前の戦い報酬を最初に主張するか、または残します。", "클레임 또는 이전의 전투 보상을 먼저 떠나십시오."],
    "Classic mode": ["Modo clásico", "Mode classique", "Klassischer Modus", "Modalità classica", "クラシックモード", "클래식 모드"],
    "Connect another Pokewalker": ["Conecte otro Pokewalker", "Connecter un autre Pokewalker", "Verbinden Sie einen anderen Pokewalker", "Collegare un altro Pokewalker", "別のコネクト Pokewalker", "다른 연결 Pokewalker"],
    "Connect the 3DS to Wi-Fi first.": ["Conectar el 3DS Wi-Fi primero.", "Connectez le 3DS à Wi-Fi D'abord.", "Verbinden Sie den 3DS mit Wi-Fi zuerst.", "Collegare il 3DS a Wi-Fi Prima.", "3DS を接続して Wi-Fi まずは。", "3DS를 연결합니다. Wi-Fi 처음."],
    "Connect these two profiles? Both gifts are saved together before success.": ["¿Conectar estos dos perfiles? Ambos regalos se guardan juntos antes del éxito.", "Connecter ces deux profils ? Les deux cadeaux sont sauvegardés ensemble avant le succès.", "Verbinden Sie diese beiden Profile? Beide Geschenke werden zusammen vor dem Erfolg gespeichert.", "Collegare questi due profili? Entrambi i regali vengono salvati insieme prima del successo.", "これらの2つのプロファイルを接続しますか? どちらの贈り物も成功する前に一緒に保存されます。", "이 두 프로필을 연결? 두 선물은 성공하기 전에 함께 저장됩니다."],
    "Connecting": ["Conexión", "Connexion", "Verbindung", "Collegamento", "コネクティング", "연결하기"],
    "Connecting using saved Nintendo WFC settings.": ["Conectando con los ajustes guardados de Nintendo WFC.", "Connexion en utilisant les paramètres enregistrés de Nintendo WFC.", "Verbinden mit gespeicherten Nintendo WFC-Einstellungen.", "Collegamento tramite le impostazioni salvate di Nintendo WFC.", "保存されたニンテンドーWFC設定を使用して接続します。", "닌텐도 WFC 설정을 사용하여 연결."],
    "Connecting using saved Wi-Fi settings.": ["Conexión mediante ahorro Wi-Fi Ajustes.", "Connexion à l'aide de l'enregistrement Wi-Fi les paramètres.", "Verbinden mit Saved Wi-Fi Einstellungen.", "Collegamento tramite salvato Wi-Fi impostazioni.", "保存して接続する Wi-Fi 設定。", "자주 묻는 질문 Wi-Fi 설정."],
    "Connecting...": ["Conectando...", "Connexion...", "Anschluss...", "Collegamento...", "コネクティング", "연결 ..."],
    "Connection journal checksum failed.": ["El chequeo de la revista de conexión falló.", "Le compte de contrôle de la connexion a échoué.", "Verbindungsjournal-Prüfsumme fehlgeschlagen.", "Il checksum del diario di connessione non e' riuscito.", "接続ジャーナルチェックサムが失敗しました。", "연결 저널 체크섬 실패."],
    "Connection journal is too large.": ["La revista de conexión es demasiado grande.", "Le journal de connexion est trop grand.", "Der Verbindungszapfen ist zu groß.", "La rivista di connessione è troppo grande.", "接続ジャーナルが大きすぎます。", "연결 저널은 너무 크다."],
    "Connection profile is unavailable.": ["El perfil de conexión no está disponible.", "Le profil de connexion n'est pas disponible.", "Das Verbindungsprofil ist nicht verfügbar.", "Il profilo di connessione non è disponibile.", "接続プロファイルは使用できません。", "연결 프로파일은 사용할 수 없습니다."],
    "Connection save could not be verified.": ["El ahorro de conexión no se pudo verificar.", "L'enregistrement de connexion n'a pas pu être vérifié.", "Connection Save konnte nicht verifiziert werden.", "Il salvataggio della connessione non poteva essere verificato.", "接続保存は検証できませんでした。", "연결 득점방해는 확인될 수 있었습니다."],
    "Console IP, e.g. 192.168.1.20": ["Consola IP, por ejemplo 192.168.1.20", "Console IP, p.ex. 192.168.1.20", "Konsolen-IP, z. B. 192.168.1.20", "Console IP, ad esempio 192.168.1.20", "コンソールIP、例えば192.168.1.20", "콘솔 IP, 예. 192.168.1.20"],
    "Console Wi-Fi sync": ["Sincronizar con la consola por Wi-Fi", "Synchro console par Wi-Fi", "Konsole per WLAN synchronisieren", "Sincronizza la console via Wi-Fi", "本体とWi-Fi同期", "본체와 Wi-Fi 동기화"],
    "Console name": ["Nombre de consola", "Nom de la console", "Konsolenname", "Nome della console", "コンソール名", "콘솔 이름"],
    "Console refused sync.": ["Console rechazó la sincronización.", "Console a refusé la synchronisation.", "Die Konsole weigerte sich, die Synchronisierung durchzuführen.", "Console ha rifiutato la sincronizzazione.", "コンソールは同期を拒否しました。", "콘솔은 동기화를 거부합니다."],
    "Console save failed. Resolve the save error first.": ["Resuelva el error de ahorro primero.", "Console save a échoué. Résoudre l'erreur de sauvegarde d'abord.", "Speichern der Konsole ist fehlgeschlagen. Beheben Sie zuerst den Speicherfehler.", "Console salvare fallito. Risolvere l'errore di salvataggio prima.", "コンソールは失敗しました。 保存エラーを最初に解決します。", "콘솔은 실패합니다. 저장 오류를 먼저 해결합니다."],
    "Console transfers": ["Transferencias de consolas", "Transferts de consoles", "Konsolenübertragungen", "Trasferimenti di console", "コンソール転送", "콘솔 전송"],
    "Continue · 30 watts": ["Continuar · 30 vatios", "Continuer · 30 watts", "Weiter · 30 Watt", "Continua · 30 watt", "続き・30ワット", "계속 · 30 와트"],
    "Controls": ["Controles", "Commandes", "Steuerung", "Comandi", "操作", "조작"],
    "Could not listen on the sync port.": ["No podía escuchar en el puerto de sincronización.", "Impossible d'écouter sur le port de synchronisation.", "Konnte nicht auf den sync-port hören.", "Non poteva ascoltare la porta di sincronizzazione.", "同期ポートを聴くことはできません。", "동기화 포트를 듣지 못했습니다."],
    "Could not preserve retired session.": ["No podía preservar el período de sesiones retirado.", "Impossible de préserver la session à la retraite.", "Konnte die pensionierte Sitzung nicht beibehalten.", "Non poteva conservare la sessione in pensione.", "退会したセッションは保存できません。", "은퇴 세션을 보존할 수 없습니다."],
    "Could not reserve the entry cost.": ["No podía reservar el costo de entrada.", "Impossible de réserver le coût d'entrée.", "Konnte die Eintrittskosten nicht reservieren.", "Non si può riservare il costo di entrata.", "エントリー費用は予約できません。", "참가비를 예약할 수 없습니다."],
    "Could not start sync listener.": ["No podía empezar a escuchar sincronización.", "Impossible de démarrer l'écouteur synchronisé.", "Konnte den Sync Listener nicht starten.", "Non è possibile avviare l'ascoltatore di sincronizzazione.", "リスナーを同期させることはできません。", "sync 리스너를 시작할 수 없습니다."],
    "Could not verify retired session.": ["No podía verificar la sesión retirada.", "Impossible de vérifier la séance à la retraite.", "Konnte die pensionierte Sitzung nicht überprüfen.", "Non poteva verificare la sessione in pensione.", "退職したセッションを検証できません。", "은퇴 세션을 확인할 수 없습니다."],
    "Course items only.": ["Por supuesto sólo artículos.", "Des articles de cours seulement.", "Nur Kurspunkte.", "Solo gli articoli del corso.", "コースアイテムのみ。", "코스 아이템 만."],
    "Course: {0}": ["Por supuesto: {0}", "Cours : {0}", "Kurs: {0}", "Corso: {0}", "コース: {0}", "코스: {0}"],
    "Credits": ["Créditos", "Crédits", "Mitwirkende", "Crediti", "クレジット", "제작진"],
    "Delete active walker": ["Eliminar Pokéwalker activo", "Supprimer le Pokéwalker actif", "Aktiven Pokéwalker löschen", "Elimina Pokéwalker attivo", "使用中のポケウォーカーを削除", "사용 중인 포켓워커 삭제"],
    "Delete recovery copy": ["Eliminar copia de respaldo", "Supprimer la copie de secours", "Sicherungskopie löschen", "Elimina copia di sicurezza", "バックアップを削除", "백업 사본 삭제"],
    "Delete the active walker from this iPhone? A recovery copy is preserved first. If the console is still locked, use Recover there. Deleting locally does not notify it.": ["Eliminar el caminante activo de este iPhone? Una copia de recuperación se conserva primero. Si la consola todavía está bloqueada, use Recuperar allí. Eliminar localmente no lo notifica.", "Supprimer le marcheur actif de cet iPhone? Une copie de récupération est conservée en premier. Si la console est toujours verrouillée, utilisez Recover là. Suppression locale ne l'avise pas.", "Eine Wiederherstellungskopie wird zuerst aufbewahrt. Wenn die Konsole noch gesperrt ist, verwenden Sie dort Wiederherstellen. Durch das lokale Löschen wird sie nicht benachrichtigt.", "Eliminare il walker attivo da questo iPhone? Una copia di recupero viene preservata prima. Se la console è ancora bloccata, utilizzare Recover lì. Deleting locally non lo avvisa.", "このiPhoneからアクティブなウォーカーを削除しますか? 回復コピーは最初に保存されます。 コンソールがロックされている場合は、そこに回復してください。 ローカルを削除しても通知しません。", "이 iPhone에서 활성 워커를 삭제? 복구 복사는 먼저 보존됩니다. 콘솔이 여전히 잠겨있는 경우, 거기 복구를 사용하십시오. 로컬로 삭제하지 않습니다."],
    "Delete this recovery copy": ["Eliminar esta copia", "Supprimer cette copie", "Diese Kopie löschen", "Elimina questa copia", "このバックアップを削除", "이 백업 사본 삭제"],
    "Developed by Shinygati. Source, documentation and updates are available in the": ["Desarrollado por Shinygati. Fuente, documentación y actualizaciones están disponibles en el", "Développé par Shinygati. Source, documentation et mises à jour sont disponibles dans le", "Entwickelt von Shinygati. Quelle, Dokumentation und Updates sind in der", "Sviluppato da Shinygati. Fonte, documentazione e aggiornamenti sono disponibili nel", "Shinygatiが開発した。ソース、ドキュメント、アップデートなどは、", "Shinygati에 의해 개발. 소스, 문서 및 업데이트는 사용할 수"],
    "Development assistance: OpenAI Codex and Anthropic Claude.": ["Asistencia para el desarrollo: OpenAI Codex and Anthropic Claude.", "Aide au développement: OpenAI Codex et Anthropic Claude.", "Entwicklungshilfe: OpenAI Codex und Anthropic Claude.", "Assistenza allo sviluppo: OpenAI Codex e Antropic Claude.", "開発支援:OpenAI CodexとAnthropic Claude。", "개발 지원 : OpenAI Codex 및 Anthropic Claude."],
    "Dmitry Grinberg": ["Dmitry Grinberg", "Dmitri Grinberg", "Dmitri Grinberg", "Dmitry Grinberg", "ドミトリー・グリンバーグ", "Dmitry Grinberg, 오스트리아"],
    "Dowsing rewards": ["Premios del Zahorí", "Récompenses du Radar à objets", "Itemradar-Funde", "Premi del Ricerca Strumenti", "ダウジングの報酬", "다우징 보상"],
    "Each Pokémon stays with its owner. Console transfers use Wi-Fi.": ["Cada Pokémon se queda con su propietario. Wi-Fi.", "Chaque Pokémon reste avec son propriétaire. Wi-Fi.", "Jedes Pokémon bleibt bei seinem Besitzer. Wi-Fi.", "Ogni Pokémon rimane con il suo proprietario. Console trasferimenti uso Wi-Fi.", "各ポケモンは、その所有者に滞在します。 コンソールは使用を転送します Wi-Fi.", "각 포켓몬은 소유자와 함께 유지됩니다. 콘솔 전송 Wi-Fi."],
    "Each Pokéwalker receives its usual daily visit gift. The same pair can meet once per day.": ["Cada uno Pokéwalker recibe su regalo habitual de visita diaria. El mismo par puede reunirse una vez al día.", "Chaque Pokéwalker La même paire peut se rencontrer une fois par jour.", "jeweils Pokéwalker Das gleiche Paar kann sich einmal am Tag treffen.", "Ciascuno Pokéwalker riceve il suo solito regalo di visita quotidiana. La stessa coppia può incontrarsi una volta al giorno.", "詳しくはこちら Pokéwalker 日替わりのギフトをプレゼントします。1日1回、同じペアが会うことができます。", "각 각 각 Pokéwalker 일상적인 방문 선물을받습니다. 같은 쌍은 하루에 한 번 만날 수 있습니다."],
    "Empty": ["Vacío", "Vide", "Leer", "Vuoto", "空き", "비어 있음"],
    "Enter a profile name (1-100 characters).": ["Introduzca un nombre de perfil (1-100 caracteres).", "Entrez un nom de profil (1-100 caractères).", "Geben Sie einen Profilnamen ein (1-100 Zeichen).", "Inserisci un nome di profilo (1-100 caratteri).", "プロフィール名(1～100文字)を入力してください。", "프로필 이름 입력 (1-100 문자)."],
    "Enter a valid console IPv4 address.": ["Introduzca una dirección IPv4 de consola válida.", "Saisissez une adresse IPv4 de console valide.", "Geben Sie eine gültige Konsole IPv4-Adresse ein.", "Inserisci un indirizzo IPv4 valido della console.", "有効なコンソールIPv4アドレスを入力してください。", "유효한 콘솔 IPv4 주소를 입력하십시오."],
    "Enter the console IP and accept the local-sync disclosure.": ["Introduzca la consola IP y acepte la divulgación local-sinc.", "Saisissez l'IP de la console et acceptez la divulgation locale-sync.", "Geben Sie die Konsolen-IP ein und akzeptieren Sie die Offenlegung der lokalen Synchronisierung.", "Inserire la console IP e accettare la divulgazione locale-sync.", "コンソールIPを入力し、ローカル同期開示を受け入れる。", "콘솔 IP를 입력하고 로컬 동기화 알림을받습니다."],
    "Enter the console's IPv4 address, without a port.": ["Introduzca la dirección IPv4 de la consola, sin un puerto.", "Saisissez l'adresse IPv4 de la console, sans port.", "Geben Sie die IPv4-Adresse der Konsole ohne Port ein.", "Inserire l'indirizzo IPv4 della console senza una porta.", "ポートなしで、コンソールのIPv4アドレスを入力します。", "포트없이 콘솔의 IPv4 주소를 입력하십시오."],
    "Exchanging Pokémon details": ["Intercambio de detalles Pokémon", "Échange de détails Pokémon", "Austausch von Pokémon Details", "Scambio di dettagli Pokémon", "ポケモン詳細の変更", "Exchanging Pokémon 상세 정보"],
    "Expanded items": ["Objetos ampliados", "Objets supplémentaires", "Zusätzliche Items", "Strumenti aggiuntivi", "追加のどうぐ", "추가 도구"],
    "Expanded rewards enabled on both phones.": ["Recompensas ampliadas activadas en ambos teléfonos.", "Récompenses élargies activées sur les deux téléphones.", "Erweiterte Belohnungen auf beiden Telefonen aktiviert.", "Ricompense espanse abilitate su entrambi i telefoni.", "両方の携帯電話で有効な報酬を拡大しました。", "휴대폰 모두에서 사용할 수 있는 확장된 보상."],
    "Export {0}": ["Exportación {0}", "Exportations {0}", "Ausfuhren {0}", "Esportazione {0}", "輸出入 {0}", "수출입 {0}"],
    "Exported snapshots preserve earlier walkers. They do not reactivate an old phone session or merge progress.": ["Las instantáneas exportadas preservan los caminantes anteriores. No reactivan una antigua sesión de teléfono o fusionan el progreso.", "Les snapshots exportés préservent les marcheurs précédents. Ils ne réactivent pas une vieille session de téléphone ou fusionnent les progrès.", "Exportierte Snapshots bewahren frühere Walker. Sie reaktivieren keine alte Telefonsitzung oder verschmelzen den Fortschritt.", "Le istantanee esportate conservano i primi walker, non riattivano una vecchia sessione di telefono o uniscono i progressi.", "以前のウォーカーを保存したスナップショットをエクスポートしました。 古い電話セッションを再活性化したり、進行をマージしたりしません。", "수출된 스냅샷은 이전의 워커를 보존합니다. 그들은 오래된 전화 세션을 재 활성화하거나 진행 상황을 병합하지 않습니다."],
    "Finish syncing before using activities.": ["Finalizar la sincronización antes de usar actividades.", "Terminer la synchronisation avant d'utiliser les activités.", "Beenden Sie die Synchronisierung, bevor Sie Aktivitäten verwenden.", "Finire la sincronizzazione prima di utilizzare le attività.", "アクティビティを使用する前に同期を完了します。", "활동의 앞에 syncing 끝."],
    "Friend gifts": ["Regalos de amigos", "Cadeaux d'amis", "Freundesgeschenke", "Regali dell'amico", "友人の贈り物", "친구 선물"],
    "Friendly battle": ["Una batalla amistosa", "Bataille amicale", "Freundlicher Kampf", "Battaglia amichevole", "フレンドリーな戦い", "친절한 전투"],
    "Friendly battle · 30 watts": ["Amistosa batalla · 30 vatios", "Bataille amicale · 30 watts", "Freundlicher Kampf · 30 Watt", "Battaglia amichevole · 30 watt", "フレンドリーな戦い・30ワット", "친절한 전투 · 30 와트"],
    "Friendly battles need 30 watts.": ["Las batallas amistosas necesitan 30 vatios.", "Des batailles amicales ont besoin de 30 watts.", "Freundliche Kämpfe brauchen 30 Watt.", "Le battaglie amichevoli hanno bisogno di 30 watt.", "フレンドリーな戦いは30ワットが必要です。", "친절한 전투는 30 와트를 필요로 합니다."],
    "Friendly battles need 30 watts. Claim any previous reward first.": ["Las batallas amistosas necesitan 30 vatios. Reclamen cualquier recompensa anterior primero.", "Les batailles amicales ont besoin de 30 watts.", "Freundliche Kämpfe brauchen 30 Watt. Beanspruchen Sie zuerst eine vorherige Belohnung.", "Le battaglie amichevoli hanno bisogno di 30 watt. Pretendiamo prima qualsiasi ricompensa precedente.", "フレンドリーな戦いは30ワットが必要です。 最初は、任意の以前の報酬を主張します。", "친절한 전투는 30 와트를 필요로 합니다. 이전 보상을 첫째로 주장하십시오."],
    "Friendship": ["Amistad", "L'amitié", "Freundschaft", "Amicizia", "社会招聘", "ᄋᄋᄋ"],
    "GET /walker HTTP/1.": ["GET /walker HTTP/1.", "GET /walker HTTP/1.", "GET / Walker HTTP/1.", "GET /walker HTTP/1.", "GET /walker HTTP/1.", "가져오기 /워커 HTTP/1."],
    "GNU GPL licence": ["Licencia GNU GPL", "Licence GNU GPL", "GNU-GPL-Lizenz", "Licenza GNU GPL", "GNU GPLライセンス", "GNU GPL 라이선스"],
    "Game-format references and factual species, item and move mappings:": ["Referencias de formato de juego y especies de hecho, elemento y mapas de movimiento:", "Références au format de jeu et données factuelles sur les espèces, les éléments et les déplacements :", "Referenzen im Spielformat und faktische Arten, Item- und Move-Mappings:", "Riferimenti di formato di gioco e specie di fatto, elemento e mappe di movimento:", "ゲーム形式の参照と実際の種、アイテム、およびマッピングの移動:", "게임 정보 참조 및 사실 종, 항목 및 맵핑 이동 :"],
    "Headers are too large.": ["Los encabezados son demasiado grandes.", "Les en-têtes sont trop grands.", "Header sind zu groß.", "Le intestazioni sono troppo grandi.", "ヘッダーは大きすぎます。", "머리는 너무 크다."],
    "Hold the centre button for this long to return to the main LCD while browsing. Applies to every profile.": ["Mantén pulsado el botón central durante este tiempo para volver a la pantalla principal. Se aplica a todos los perfiles.", "Maintenez le bouton central pendant cette durée pour revenir à l’écran principal. Ce réglage vaut pour tous les profils.", "Halte die mittlere Taste so lange gedrückt, um zum Hauptbildschirm zurückzukehren. Gilt für alle Profile.", "Tieni premuto il pulsante centrale per questo tempo per tornare alla schermata principale. Vale per tutti i profili.", "中央ボタンをこの時間だけ長押しすると、メイン画面に戻ります。すべてのプロフィールに適用されます。", "가운데 버튼을 이 시간만큼 길게 누르면 기본 화면으로 돌아갑니다. 모든 프로필에 적용됩니다."],
    "Host a connection": ["Anfitriona de una conexión", "Hôte d'une connexion", "Hosten einer Verbindung", "Hosting una connessione", "接続をホスト", "연결하기"],
    "I understand — enable local sync": ["Entiendo - permitir la sincronización local", "Je comprends — activer la synchronisation locale", "Ich verstehe - lokale Synchronisierung aktivieren", "Capisco - abilitare la sincronizzazione locale", "ローカルの同期を有効にします。", "I understand — 로컬 동기화 활성화"],
    "Incomplete Bluetooth message.": ["Incompleto Bluetooth Mensaje.", "Incomplète Bluetooth Message.", "Unvollständig Bluetooth Nachricht.", "Incompleto Bluetooth messaggio.", "インコンプリート Bluetooth メッセージ。", "불완전한 Bluetooth 이름 *"],
    "Incomplete sync response.": ["Respuesta de sincronización incompleta.", "Réponse de synchronisation incomplète.", "Unvollständige Synchronisierungsantwort.", "Risposta di sincronizzazione incompleta.", "不完全な同期応答。", "불완전한 sync 응답."],
    "Invalid Bluetooth fragment size.": ["Inválidos Bluetooth tamaño de fragmento.", "Invalide Bluetooth Taille du fragment.", "Invalid Bluetooth Bruchstückgröße.", "Non valido Bluetooth dimensione del frammento.", "無効な Bluetooth 片面サイズ。", "오류가 없습니다. Bluetooth 파편 크기."],
    "Invalid Bluetooth fragment.": ["Inválidos Bluetooth fragmento.", "Invalide Bluetooth fragmentaire.", "Invalid Bluetooth Fragment.", "Non valido Bluetooth Un frammento.", "無効な Bluetooth フラグメント。", "오류가 없습니다. Bluetooth 파편."],
    "Invalid Bluetooth partner data.": ["Inválidos Bluetooth datos de socios.", "Invalide Bluetooth données sur les partenaires.", "Invalid Bluetooth Partnerdaten.", "Non valido Bluetooth dati dei partner.", "無効な Bluetooth パートナーデータ。", "오류가 없습니다. Bluetooth 파트너 데이터."],
    "Invalid Pokémon details.": ["Detalles inválidos de Pokémon.", "Détails de Pokémon non valides.", "Ungültige Pokémon Details.", "Invalid Pokémon dettagli.", "無効なポケモンの詳細。", "잘못된 포켓몬 세부 사항."],
    "Invalid battle state.": ["Estado de batalla inválido.", "État de bataille non valide.", "Ungültiger Kampfzustand.", "Stato di battaglia non valido.", "無効な戦闘状態。", "잘못된 전투 상태."],
    "Invalid battle values.": ["Valores de batalla inválidos.", "Des valeurs de combat non valides.", "Ungültige Schlachtwerte.", "Valori di battaglia non validi.", "無効な戦闘値。", "잘못된 전투 값."],
    "Invalid connection targets.": ["Objetivos de conexión inválidos.", "Cibles de connexion non valides.", "Ungültige Verbindungsziele.", "Obiettivi di collegamento non validi.", "無効な接続ターゲット。", "잘못된 연결 대상."],
    "Invalid handoff session.": ["Sesión de entrega inválida.", "Séance de remise non valide.", "Ungültige Übergabesitzung.", "Sessione di consegna non valida.", "無効なハンドオフセッション。", "잘못된 handoff 세션."],
    "Invalid partner data.": ["Datos de socios inválidos.", "Données sur les partenaires non valides.", "Ungültige Partnerdaten.", "Dati dei partner non validi.", "無効なパートナーデータ。", "잘못된 파트너 데이터."],
    "Invalid profile catalogue. Existing files were kept.": ["Catálogo de perfil inválido. Se guardaron los archivos existentes.", "Catalogue de profils non valides. Les fichiers existants ont été conservés.", "Ungültiger Profilkatalog; vorhandene Dateien wurden aufbewahrt.", "Catalogo del profilo non valido. I file esistenti sono stati conservati.", "無効なプロファイルカタログ。 既存のファイルが保存されました。", "잘못된 프로파일 카탈로그. Existing 파일은 보관되었습니다."],
    "Invalid profile identifier.": ["Identificador de perfil inválido.", "Identifiant de profil non valide.", "Ungültiger Profilbezeichner.", "Identificatore di profilo non valido.", "無効なプロファイル識別子。", "잘못된 프로파일 식별자."],
    "Invalid recovery size.": ["Tamaño de recuperación inválido.", "Taille de récupération non valide.", "Ungültige Wiederfindungsgröße.", "Dimensioni di recupero non valide.", "無効な回復サイズ。", "잘못된 복구 크기."],
    "Invalid saved walker. Existing files were kept.": ["Camioneta salvada inválida. Los archivos existentes fueron guardados.", "Les fichiers existants ont été conservés.", "Ungültiger gespeicherter Walker. Vorhandene Akten wurden aufbewahrt.", "Invalid salvato walker. I file esistenti sono stati conservati.", "無効に保存されたウォーカー。 既存のファイルは保存されました。", "잘못된 저장된 walker. Existing 파일은 보관되었습니다."],
    "Items": ["Objetos", "Objets", "Items", "Strumenti", "どうぐ", "도구"],
    "Items: {0}": ["Temas: {0}", "Points : {0}", "Positionen: {0}", "Articoli: {0}", "アイテム: {0}", "이름: {0}"],
    "Keep a recovery copy and receive a new Pokémon? Progress will not be merged.": ["Mantener una copia de recuperación y recibir un nuevo Pokémon? El progreso no se fusionará.", "Garder une copie de récupération et recevoir un nouveau Pokémon? Progress ne sera pas fusionné.", "Behalten Sie eine Wiederherstellungskopie und erhalten Sie ein neues Pokémon? Progress wird nicht zusammengeführt.", "Mantenere una copia di recupero e ricevere un nuovo Pokémon? Il progresso non sarà fuso.", "回復コピーを保ち、新しいポケモンを受け取るか? 進捗はマージされません。", "복구 사본을 유지하고 새로운 Pokémon을받을 수 있습니까? 진행은 합병되지 않습니다."],
    "Keep both devices connected…": ["Mantenga ambos dispositivos conectados...", "Gardez les deux appareils connectés...", "Halten Sie beide Geräte verbunden...", "Tenere entrambi i dispositivi collegati...", "両方のデバイスが接続されていることを確認してください...", "연결된 장치 모두 유지 ..."],
    "Language": ["Idioma", "Langue", "Sprache", "Lingua", "言語", "언어"],
    "Leave reward": ["Deja la recompensa", "Récompense de congé", "Urlaubsprämie", "Lascia la ricompensa", "報酬を残す", "자주 묻는 질문"],
    "Leave this reward? It cannot be claimed again.": ["No se puede reclamar de nuevo.", "Laissez cette récompense ? Elle ne peut plus être réclamée.", "Lassen Sie diese Belohnung? Es kann nicht wieder beansprucht werden.", "Lasciare questa ricompensa? Non può essere rivendicato di nuovo.", "この報酬を残すか? 再び請求することはできません。", "이 보상을 남겨두시겠습니까? 그것은 다시 주장 할 수 없습니다."],
    "Lifetime": ["La vida", "Durée de vie", "Lebenszeit", "Tempo di vita", "ライフタイム", "이름 *"],
    "Local transfer disclosure": ["Publicación de la información sobre transferencias locales", "Informations sur les transferts locaux", "Angaben zu lokalen Transfers", "Informazioni sul trasferimento locale", "地方自治体の移転開示", "로컬 전송 disclosure"],
    "Local walker deleted. Recovery copy kept. Use Recover on the console if it is still locked.": ["Caminador local borrado. Copia de recuperación guardado. Uso Recuperar en la consola si todavía está bloqueado.", "Déplacement local supprimé. Copie de récupération conservée. Utilisez Récupérer sur la console si elle est toujours verrouillée.", "Lokaler Walker gelöscht. Wiederherstellungskopie behalten. Verwenden Sie Wiederherstellen auf der Konsole, wenn sie noch gesperrt ist.", "Pulsante locale cancellato. Copia di recupero conservata. Utilizzare Recover sulla console se è ancora bloccato.", "ローカルウォーカーが削除されました。 復元コピーは保存されます。 それでもロックされている場合は、コンソールでRecoverを使用してください。", "로컬 워커가 삭제되었습니다. 복구 복사가 유지되었습니다. 여전히 잠겨있는 경우 콘솔에서 복구를 사용하십시오."],
    "Menu button hold": ["Duración de pulsación del menú", "Durée d’appui du bouton de menu", "Haltezeit der Menütaste", "Durata pressione tasto menu", "メニューボタンの長押し時間", "메뉴 버튼 길게 누르기 시간"],
    "Motion history changed. No steps were subtracted; pause and restart this profile's step source.": ["La historia del movimiento cambió. No se restaron pasos; pausa y reiniciar la fuente de este perfil.", "L'historique du mouvement a changé. Aucune étape n'a été soustraite; pause et redémarrage de la source de l'étape de ce profil.", "Bewegungshistorie änderte sich. Keine Schritte wurden subtrahiert; pausieren und starten Sie die Schrittquelle dieses Profils neu.", "La storia del movimento è cambiata. Non sono stati sottratti i passaggi; soffermarsi e riavviare la sorgente di passo di questo profilo.", "モーション履歴が変更されました。ステップが減りませんでした。このプロファイルのステップソースを一時停止して再起動します。", "모션 기록이 변경되었습니다. 단계가 빼지 않았습니다. 일시 중지 및이 프로필의 단계 소스를 다시 시작합니다."],
    "Move belongs to another turn.": ["Mover pertenece a otro turno.", "Le déménagement appartient à un autre tour.", "Umzug gehört zu einer anderen Wende.", "Muoversi appartiene ad un'altra svolta.", "別のターンに所属する移動。", "다른 차례로 이동하십시오."],
    "My console": ["Mi consola", "Ma console", "Meine Konsole", "La mia console", "私のコンソール", "내 콘솔"],
    "Nearby phone": ["Teléfonos cercanos", "Téléphone à proximité", "Telefon in der Nähe", "Telefono vicino", "近隣の電話", "주변 전화"],
    "Nearby phones": ["Teléfonos cercanos", "Téléphones à proximité", "Nahe gelegene Telefone", "Telefoni vicini", "近隣の携帯電話", "주변 전화"],
    "Nearby visit": ["Visita cercana", "Visite à proximité", "Nahe gelegener Besuch", "Visita nelle vicinanze", "周辺観光", "오시는 길"],
    "Next move": ["Siguiente movimiento", "Suivant", "Nächster Schritt", "Prossima mossa", "次へ移動", "다음 이동"],
    "No Pokémon is available to return.": ["No hay Pokémon disponible para regresar.", "Aucun Pokémon n'est disponible pour le retour.", "Es stehen keine Pokémon zur Rückkehr zur Verfügung.", "Nessun Pokémon è disponibile per il ritorno.", "ポケモンは返却できません。", "포켓몬은 반환되지 않습니다."],
    "No active Pokémon": ["No activo Pokémon", "Pas de Pokémon actif", "Keine aktiven Pokémon", "Nessun Pokémon attivo", "アクティブポケモンなし", "Pokémon 없음"],
    "No matching paid battle is available to restore.": ["No hay batalla pagada igualable disponible para restaurar.", "Aucune bataille rémunérée correspondante n'est disponible pour la restauration.", "Kein passender bezahlter Kampf ist verfügbar, um wiederhergestellt zu werden.", "Nessuna battaglia pagata corrispondente è disponibile per ripristinare.", "復元には、有償の戦闘はできません。", "일치하는 유료 전투는 복원 할 수 없습니다."],
    "No partner · send a Pokémon from HGSS": ["No partner · enviar un Pokémon desde HGSS", "Aucun partenaire · envoyer un Pokémon de HGSS", "Kein Partner · Senden Sie ein Pokémon von HGSS", "Nessun partner · inviare un Pokémon da HGSS", "パートナーなし・Pokémonを送ろう HGSS", "파트너 없음 · Pokémon을 HGSS"],
    "No recovery copies yet.": ["Todavía no hay copias de respaldo.", "Aucune copie de secours pour le moment.", "Noch keine Sicherungskopien.", "Nessuna copia di sicurezza disponibile.", "バックアップはまだありません。", "백업 사본이 아직 없습니다."],
    "No saved compatible network. Open Wi-Fi setup in Settings.": ["No guarda red compatible. Abierto Wi-Fi Configuración en Configuración.", "Pas de réseau compatible enregistré. Ouvrir Wi-Fi configuration dans les paramètres.", "Kein gesichertes kompatibles Netzwerk. Öffnen Wi-Fi Setup in Settings.", "Nessuna rete compatibile salvata. Apri Wi-Fi installazione in Impostazioni.", "保存可能なネットワークは使用できません。 Wi-Fi 設定で設定します。", "저장된 호환 네트워크 없음. Open Wi-Fi 설정에서 설정."],
    "No valid reward data is available.": ["No hay datos de recompensa válidos disponibles.", "Aucune donnée de récompense valide n'est disponible.", "Es sind keine gültigen Belohnungsdaten verfügbar.", "Non sono disponibili dati di ricompensa validi.", "有効なリワードデータは利用できません。", "유효한 보상 자료는 없습니다."],
    "On the console press Y from the walker list, select the HGSS destination and confirm Receive phone copy. Only a missing target can be restored.": ["En la consola de prensa Y de la lista de caminantes, seleccione la HGSS destino y confirmar Recibir copia de teléfono. Sólo un objetivo perdido puede ser restaurado.", "Sur la console appuyez sur Y dans la liste des marcheurs, sélectionnez le HGSS destination et confirmer Recevoir copie de téléphone. Seule une cible manquante peut être restaurée.", "Auf der Konsole Y aus der Walker-Liste, wählen Sie die HGSS Ziel und Bestätigung Telefonkopie empfangen. Nur ein fehlendes Ziel kann wiederhergestellt werden.", "Sulla console premere Y dall'elenco del walker, selezionare il HGSS destinazione e conferma Ricevi copia del telefono. Solo un obiettivo mancante può essere ripristinato.", "コンソールでウォーカーリストから Y を押します。 HGSS 宛先と受信電話のコピーを確認します。 欠落したターゲットのみ復元できます。", "콘솔에서 Y를 워커 목록에서, 선택 HGSS 대상을 확인하고 수신 전화 사본을 확인합니다. 누락 된 대상 만 복원 할 수 있습니다."],
    "One device owns a walker at a time. Console recovery restores its earlier snapshot and revokes the old phone session; it cannot recover progress stored only on a lost phone.": ["Un dispositivo posee un caminador a la vez. La recuperación de consola restaura su instantánea anterior y revoca la antigua sesión de teléfono; no puede recuperar el progreso almacenado sólo en un teléfono perdido.", "Un appareil possède un marcheur à la fois. Console récupération restaure son instantané antérieur et révoque l'ancienne session de téléphone; il ne peut pas récupérer les progrès stockés uniquement sur un téléphone perdu.", "Die Konsolenwiederherstellung stellt ihren früheren Snapshot wieder her und widerruft die alte Telefonsitzung; sie kann den Fortschritt nicht wiederherstellen, der nur auf einem verlorenen Telefon gespeichert ist.", "Un dispositivo possiede un walker alla volta. Console ripristino ripristina la sua prima snapshot e revoca la vecchia sessione del telefono; non può recuperare i progressi memorizzati solo su un telefono perso.", "1つのデバイスは、一度にウォーカーを所有しています。コンソールの回復は、以前のスナップショットを復元し、古い携帯電話のセッションを呼び出します。それは失われた携帯電話に保存された進捗を回復することはできません。", "한 장치는 한 번에 워커를 소유합니다. 콘솔 복구는 이전 스냅 샷을 복원하고 오래된 전화 세션을 수정합니다. 분실 된 전화에서만 저장 된 진행 상황을 복구 할 수 없습니다."],
    "One phone has Expanded Dowsing items disabled. This battle will use only original course items, with rarer finds weighted more heavily. Each player still pays 30 watts.": ["Un teléfono ha ampliado los elementos Dowsing deshabilitados. Esta batalla utilizará sólo los elementos originales del curso, con más raros hallazgos ponderados más pesadamente. Cada jugador todavía paga 30 vatios.", "Un téléphone a élargi Dowsing items désactivé. Cette bataille n'utilisera que des éléments de cours originaux, avec des trouvailles plus rares pondérés plus fortement. Chaque joueur paie toujours 30 watts.", "Ein Telefon hat Expanded Dowsing-Gegenstände deaktiviert. Dieser Kampf wird nur Original-Kursgegenstände verwenden, mit selteneren Funden, die stärker gewichtet sind. Jeder Spieler zahlt immer noch 30 Watt.", "Un telefono ha Expanded Dowsing oggetti disabilitati. Questa battaglia utilizzerà solo gli elementi originali del corso, con più rari ritrovamenti ponderati più pesantemente. Ogni giocatore paga ancora 30 watt.", "1つの携帯電話は、ドージングアイテムを無効化しました。この戦いは、より重大な重量を重んじて発見し、元のコースアイテムだけを使用します。各プレイヤーは30ワットを支払う。", "하나의 전화가 확장 된 도우징 항목이 비활성화되었습니다. 이 전투는 희소한 발견과 함께 원래의 코스 아이템 만 사용합니다. 각 플레이어는 여전히 30 와트를 지불합니다."],
    "Only recovery snapshots can be deleted here.": ["Sólo se pueden eliminar instantáneas de recuperación aquí.", "Seuls les instantanés de récupération peuvent être supprimés ici.", "Nur Recovery Snapshots können hier gelöscht werden.", "Solo le istantanee di recupero possono essere eliminate qui.", "リカバリスナップショットのみ削除できます。", "복구 스냅샷은 여기에서 삭제할 수 있습니다."],
    "Open Settings → Phone sync on the console and keep it open on the same local Wi-Fi.": ["Abrir configuración → Sincronización de teléfono en la consola y mantenerlo abierto en el mismo local Wi-Fi.", "Ouvrir les paramètres → Synchroniser le téléphone sur la console et le garder ouvert sur le même local Wi-Fi.", "Einstellungen öffnen → Telefon synchronisieren auf der Konsole und halten Sie es auf dem gleichen lokalen geöffnet Wi-Fi.", "Impostazioni aperte → Sincronia telefonica sulla console e tenerla aperta sullo stesso locale Wi-Fi.", "設定を開く → コンソール上で電話が同期し、同じローカルで開く Wi-Fi.", "Settings → Phone sync on the console and keep it open on the same local. 설정 → 전화 동기화 Wi-Fi."],
    "Opt in": ["Activar", "Activer", "Aktivieren", "Attiva", "有効にする", "활성화"],
    "Opt in to the expanded Dowsing item pool?": ["¿Activar los premios ampliados del Zahorí?", "Activer les récompenses étendues du Radar à objets ?", "Erweiterte Itemradar-Funde aktivieren?", "Attivare i premi ampliati del Ricerca Strumenti?", "ダウジングで見つかるどうぐの種類を増やしますか？", "다우징으로 찾을 수 있는 도구 종류를 늘릴까요?"],
    "Original walker display": ["Pantalla de caminante original", "Affichage d'origine du marcheur", "Original Walker Display", "Esposizione originale del walker", "元のウォーカーの表示", "본래 walker 전시"],
    "Other player is ready": ["Otro jugador está listo", "Un autre joueur est prêt", "Anderer Spieler ist bereit", "Altro giocatore è pronto", "他のプレーヤーは準備が整います", "다른 선수는 준비되어 있습니다"],
    "Other player selected a move": ["Otro jugador seleccionó un movimiento", "Un autre joueur a sélectionné un mouvement", "Ein anderer Spieler wählte einen Zug", "Un altro giocatore ha selezionato una mossa", "他のプレイヤーが移動を選択", "다른 플레이어가 이동을 선택했습니다."],
    "POST /walker HTTP/1.": ["POST /walker HTTP/1.", "POST /walker HTTP/1.", "POST/Walker HTTP/1.", "POST /walker HTTP/1.", "POST /walker HTTP/1 を出力します。", "POST /워커 HTTP/1."],
    "Partner details are incomplete.": ["Los detalles del socio son incompletos.", "Les détails des partenaires sont incomplets.", "Die Details der Partner sind unvollständig.", "I dettagli dei partner sono incompleti.", "パートナーの詳細が不完全です。", "파트너 세부사항은 불완전합니다."],
    "Paused": ["En pausa", "En pause", "Pausiert", "In pausa", "一時停止", "일시정지"],
    "Permanently delete this recovery snapshot? Active data and session records are kept.": ["Eliminar permanentemente esta instantánea de recuperación? Se mantienen datos activos y registros de sesión.", "Supprimer définitivement ce instantané de récupération? Les données actives et les enregistrements de session sont conservés.", "Löschen Sie diesen Wiederherstellungs-Snapshot dauerhaft? Aktive Daten und Sitzungsaufzeichnungen werden gespeichert.", "Eliminare permanentemente questa snapshot di recupero? I dati attivi e i record di sessione sono conservati.", "この回復スナップショットを永久に削除しますか? アクティブデータとセッションレコードが保存されます。", "영구적으로 이 복구 스냅 샷을 삭제? 활성 데이터 및 세션 레코드가 유지됩니다."],
    "Phone copy locked. Retry from the console sync screen.": ["Copia de teléfono bloqueada. Retrocede de la pantalla de la consola.", "Copie de téléphone verrouillée. Réessayez à partir de l'écran de synchronisation de console.", "Telefonkopie gesperrt. Wiederholen vom Konsolen-Synchronisierungsbildschirm.", "Copia del telefono bloccata. Ripristina dalla schermata di sincronizzazione della console.", "電話コピーロック。コンソール同期画面から再試行します。", "전화 복사가 잠겨 있습니다. 콘솔 동기화 화면에서 복원."],
    "Phone recovery accepts returns only. Use Return Pokemon on the phone.": ["La recuperación del teléfono solo acepta devoluciones. Utilice el Pokemon devoluciones por teléfono.", "Récupération de téléphone accepte uniquement les retours. Utilisez Retour Pokemon sur le téléphone.", "Telefon-Wiederherstellung akzeptiert nur Rückgaben. Verwenden Sie Return Pokemon auf dem Telefon.", "Il recupero del telefono accetta solo i ritorni. Usa Pokemon di ritorno sul telefono.", "電話の回復は、唯一のリターンを受け入れます。電話のリターンポケモンを使用してください。", "전화 복구는 반환 만 받아들입니다. 전화에서 반환 Pokemon을 사용합니다."],
    "Phone trainer binding differs from its returned data.": ["La unión del entrenador de teléfono difiere de sus datos devueltos.", "La fixation du formateur téléphonique diffère de ses données retournées.", "Telefon Trainer Bindung unterscheidet sich von seinen zurückgegebenen Daten.", "Il legame del formatore del telefono differisce dai suoi dati restituiti.", "電話トレーナーのバインディングは、返されたデータと異なる。", "전화 트레이너 바인딩은 반환된 데이터와 다릅니다."],
    "Physical step counting uses the phone's activity sensor. All active profiles can earn progress from those steps. Android may run an ongoing notification while counting; iPhone uses the motion history provided by iOS. Time-based counting is optional and is disabled by default. You can pause either source in Settings.": ["El recuento de pasos físicos utiliza el sensor de actividad del teléfono. Todos los perfiles activos pueden ganar progreso desde esos pasos. Android puede ejecutar una notificación continua mientras cuenta; iPhone utiliza la historia de movimiento proporcionada por iOS. El recuento basado en el tiempo es opcional y está deshabilitado por defecto. Puedes pausar cualquier fuente en Ajustes.", "Le comptage physique des étapes utilise le capteur d'activité du téléphone. Tous les profils actifs peuvent gagner des progrès à partir de ces étapes. Android peut exécuter une notification continue pendant le comptage; iPhone utilise l'historique de mouvement fourni par iOS. Le comptage basé sur le temps est optionnel et est désactivé par défaut.", "Die physische Schrittzählung verwendet den Aktivitätssensor des Telefons. Alle aktiven Profile können Fortschritte aus diesen Schritten erzielen. Android kann während der Zählung eine laufende Benachrichtigung ausführen. iPhone verwendet den von iOS bereitgestellten Bewegungsverlauf. Zeitbasierte Zählung ist optional und ist standardmäßig deaktiviert. Sie können beide Quellen in den Einstellungen anhalten.", "Tutti i profili attivi possono guadagnare i progressi da tali passaggi. Android può eseguire una notifica in corso durante il conteggio; iPhone utilizza la cronologia del movimento fornito da iOS. Il conteggio basato sul tempo è facoltativo ed è disabilitato per impostazione predefinita. È possibile mettere in pausa o fonte in Impostazioni.", "物理的なステップカウントは、携帯電話のアクティビティセンサーを使用します。すべてのアクティブなプロファイルは、それらのステップから進捗を得ることができます。Androidは、カウント中に継続的な通知を実行することができます。iPhoneはiOSによって提供されるモーション履歴を使用します。タイムベースカウントはオプションであり、デフォルトでは無効です。設定のソースを一時停止することができます。", "물리적 단계 계산은 전화의 활동 센서를 사용합니다. 모든 활성 프로파일은 그 단계에서 진행 상황을 얻을 수 있습니다. 안드로이드는 계산 동안 지속적인 알림을 실행할 수 있습니다. 아이폰은 iOS에서 제공하는 모션 기록을 사용합니다. 타임 기반 계산은 옵션이며 기본적으로 비활성화됩니다. 설정에서 소스를 일시 중지 할 수 있습니다."],
    "Physical steps are the default. Motion permission is requested when a walker is active. iOS can provide up to seven days of physical step history. Time-based steps count only while this app is active; iOS does not keep a simulated timer running in the background.": ["Los pasos físicos son el predeterminado. El permiso de movimiento se solicita cuando un caminante está activo. iOS puede proporcionar hasta siete días de historia del paso físico. Los pasos basados en el tiempo cuentan sólo mientras que esta aplicación está activa; iOS no mantiene un temporizador simulado funcionando en el fondo.", "Les étapes physiques sont par défaut. L'autorisation de mouvement est demandée lorsqu'un marcheur est actif. iOS peut fournir jusqu'à sept jours d'historique des étapes physiques. Les étapes temporelles ne comptent que lorsque cette application est active; iOS ne maintient pas un minuteur simulé en arrière-plan.", "Physische Schritte sind die Standardeinstellung. Bewegungsberechtigung wird angefordert, wenn ein Walker aktiv ist. iOS kann bis zu sieben Tage physikalischen Schrittverlauf liefern. Zeitbasierte Schritte zählen nur, während diese App aktiv ist; iOS lässt einen simulierten Timer nicht im Hintergrund laufen.", "I passaggi fisici sono di default. Il permesso di movimento è richiesto quando un walker è attivo. iOS può fornire fino a sette giorni di storia del passo fisico. I passaggi basati sul tempo contano solo mentre questa applicazione è attiva; iOS non mantiene un timer simulato in esecuzione in background.", "物理的なステップはデフォルトです。 ウォーカーがアクティブであるとき、モーションパーミッションが要求されます。 iOSは7日間まで物理的なステップ履歴を提供できます。 このアプリがアクティブである間だけ時間ベースのステップはカウントされます。 iOSはバックグラウンドで実行されるシミュレートされたタイマーを維持しません。", "물리적 단계는 기본입니다. 운동 허가는 워커가 활성화되면 요청됩니다. iOS는 물리적 단계 역사의 7 일까지 제공 할 수 있습니다. 이 응용 프로그램은 활성화 된 동안 시간 기반 단계 수만; iOS는 배경에서 실행되는 가장 오래된 타이머를 유지하지 않습니다."],
    "Pokewalker stores your profiles and progress on your device. It has no advertising, analytics, developer accounts or cloud service.": ["Pokewalker almacena tus perfiles y progreso en tu dispositivo. No tiene publicidad, análisis, cuentas de desarrolladores o servicio en la nube.", "Pokewalker Il n'a pas de publicité, d'analyse, de comptes de développeurs ou de service cloud.", "Pokewalker Speichern Sie Ihre Profile und Fortschritte auf Ihrem Gerät. Es gibt keine Werbung, Analysen, Entwicklerkonten oder Cloud-Dienste.", "Pokewalker memorizza i tuoi profili e i progressi sul tuo dispositivo. Non ha pubblicità, analisi, account di sviluppo o servizio cloud.", "Pokewalker プロファイルを保存し、デバイス上で進行します。 広告、分析、開発者アカウント、クラウドサービスはありません。", "Pokewalker 귀하의 프로필을 저장하고 장치를 진행하십시오. 광고, 분석, 개발자 계정 또는 클라우드 서비스가 없습니다."],
    "Pokewalker. Open original-style controls": ["Pokewalker. Controles de estilo original abiertos", "Pokewalker. Ouvrez les commandes de style original", "Pokewalker. Offene Steuerung im Originalstil", "Pokewalker. Aprire i controlli in stile originale", "Pokewalker. 元の様式制御を開けて下さい", "Pokewalker. 본래 작풍 통제를 여십시오"],
    "Pokémon is on your phone. Console access is locked.": ["Pokémon está en tu teléfono. El acceso a la consola está bloqueado.", "Pokémon est sur votre téléphone. L'accès à la console est verrouillé.", "Pokémon ist auf Ihrem Telefon. Der Zugriff auf die Konsole ist gesperrt.", "Pokémon è sul tuo telefono. L'accesso alla console è bloccato.", "ポケモンは携帯電話にいます。コンソールアクセスはロックされます。", "Pokémon은 휴대폰에 있습니다. 콘솔 액세스가 잠겨 있습니다."],
    "Pokémon returned. Console copy unlocked.": ["Pokémon regresó, copia de consola desbloqueada.", "Pokémon est revenu. Copie de la console déverrouillée.", "Pokémon kehrt zurück. Konsolenkopie freigeschaltet.", "Pokémon è tornato. Console copia sbloccata.", "ポケモンが返された。コンソールコピーがロック解除されました。", "Pokémon이 돌아왔습니다. 콘솔 복사가 잠금 해제되었습니다."],
    "Pokéwalker battle display": ["Pokéwalker pantalla de batalla", "Pokéwalker affichage de bataille", "Pokéwalker Schlachtfeldanzeige", "Pokéwalker mostra di battaglia", "Pokéwalker バトルディスプレイ", "Pokéwalker 배틀 디스플레이"],
    "Pokéwalker format and protocol research:": ["Pokéwalker investigación de formato y protocolo:", "Pokéwalker recherche sur le format et le protocole :", "Pokéwalker Format- und Protokollrecherche:", "Pokéwalker formato e ricerca di protocollo:", "Pokéwalker フォーマットおよび議定書の研究:", "Pokéwalker 체재와 의정서 연구:"],
    "Pokéwalker visit display": ["Pokéwalker visita pantalla", "Pokéwalker affichage de visite", "Pokéwalker Besuchsanzeige", "Pokéwalker visualizzazione visita", "Pokéwalker 訪問の表示", "Pokéwalker 관련 상품"],
    "Preserve and receive": ["Preserve y receive", "Préserver et recevoir", "Bewahren und Empfangen", "Conservare e ricevere", "保存・受取", "예약 및 수신"],
    "Previous battle result restored": ["Resultado de batalla anterior restaurado", "Résultat de bataille précédent restauré", "Vorheriges Schlachtergebnis wiederhergestellt", "Precedente risultato di battaglia ripristinato", "前回の戦闘結果が復元されました", "이전 전투 결과 복원"],
    "Previous move": ["Movimiento anterior", "Déplacement précédent", "Vorherige Bewegung", "Mossa precedente", "前の移動", "이전 이동"],
    "Privacy": ["Privacidad", "Vie privée", "Datenschutz", "Privacy", "スタッフ紹介", "(주)디지날"],
    "Privacy policy": ["Política de privacidad", "Politique de confidentialité", "Datenschutz", "Informativa sulla privacy", "プライバシーポリシー", "개인정보 처리방침"],
    "Profile catalogue failed verification.": ["El catálogo de perfiles falló en la verificación.", "Le catalogue de profils a échoué.", "Profilkatalog fehlgeschlagen Verifizierung.", "Il catalogo dei profili ha fallito la verifica.", "プロフィールのカタログは確認を失敗しました。", "Profile 카탈로그가 인증되지 않았습니다."],
    "Profile catalogue was not saved.": ["El catálogo del perfil no fue guardado.", "Le catalogue de profils n'a pas été enregistré.", "Profilkatalog wurde nicht gespeichert.", "Il catalogo dei profili non è stato salvato.", "プロフィールのカタログは保存されませんでした。", "Profile 카탈로그가 저장되지 않았습니다."],
    "Profile changed during an interrupted connection. All copies were preserved.": ["El perfil cambió durante una conexión interrumpida. Se conservaron todas las copias.", "Profil modifié lors d'une connexion interrompue. Toutes les copies ont été conservées.", "Bei unterbrochener Verbindung änderte sich das Profil, alle Kopien wurden erhalten.", "Il profilo è cambiato durante una connessione interrotta, tutte le copie sono conservate.", "中断された接続中にプロファイルが変更されました。すべてのコピーが保存されました。", "중단된 연결 중에 단면도가 바뀌었습니다. 모든 사본은 보존되었습니다."],
    "Profile created. Receive a Pokémon from your console.": ["Perfil creado. Reciba un Pokémon de su consola.", "Profil créé. Recevez un Pokémon de votre console.", "Profil erstellt: Erhalten Sie ein Pokémon von Ihrer Konsole.", "Profilo creato. Ricevi un Pokémon dalla tua console.", "作成したプロファイル。 コンソールからポケモンを受け取ります。", "생성된 프로필. 콘솔에서 Pokémon을 수신합니다."],
    "Profile limit reached.": ["Límite de perfil alcanzado.", "La limite de profil a été atteinte.", "Profilgrenze erreicht.", "Limite di profilo raggiunto.", "プロフィールの限界に達しました。", "프로파일 제한 도달."],
    "Profile name": ["Nombre del perfil", "Nom du profil", "Profilbezeichnung", "Nome del profilo", "プロフィール名", "프로필 이름"],
    "Profile name is too long.": ["El nombre del perfil es demasiado largo.", "Le nom du profil est trop long.", "Der Profilname ist zu lang.", "Il nome del profilo è troppo lungo.", "プロフィール名は長すぎます。", "프로필 이름은 너무 길다."],
    "Profiles contain Pokémon and trainer information, course data, steps, watts and rewards. The app also saves your settings, console addresses, recovery copies and the records used to prevent conflicting transfers or repeated rewards.": ["Los perfiles contienen información de Pokémon y entrenador, datos de curso, pasos, watts y recompensas. La aplicación también guarda sus ajustes, direcciones de consola, copias de recuperación y los registros utilizados para prevenir transferencias conflictivas o recompensas repetidas.", "Les profils contiennent des informations Pokémon et formateur, des données de cours, des étapes, des watts et des récompenses. L'application enregistre également vos paramètres, adresses de console, copies de récupération et les enregistrements utilisés pour empêcher des transferts contradictoires ou des récompenses répétées.", "Profile enthalten Pokémon- und Trainerinformationen, Kursdaten, Schritte, Watt und Belohnungen. Die App speichert auch Ihre Einstellungen, Konsolenadressen, Wiederherstellungskopien und die Aufzeichnungen, die verwendet werden, um widersprüchliche Übertragungen oder wiederholte Belohnungen zu verhindern.", "I profili contengono informazioni Pokémon e Trainer, dati del corso, passi, watt e premi. L'applicazione salva anche le impostazioni, gli indirizzi delle console, le copie di recupero e i record utilizzati per prevenire trasferimenti in conflitto o ricompense ripetute.", "プロフィールには、ポケモンやトレーナー情報、コースデータ、ステップ、ワット数、報酬が含まれます。このアプリは、あなたの設定、コンソールアドレス、回復コピー、競合の転送や繰り返し報酬を防ぐために使用されるレコードを保存します。", "프로필에는 Pokémon 및 트레이너 정보, 코스 데이터, 단계, 와트 및 보상이 포함되어 있습니다. 이 앱은 또한 충돌 전송 또는 반복 보상을 방지하기 위해 사용되는 설정, 콘솔 주소, 복구 복사 및 레코드를 저장할 수 있습니다."],
    "Read the licence": ["Lea la licencia", "Lire la licence", "Lesen Sie die Lizenz", "Leggi la licenza", "ライセンスを読む", "licence 읽기"],
    "Ready for a nearby phone": ["Listo para un teléfono cercano", "Prêt pour un téléphone à proximité", "Bereit für ein nahe gelegenes Telefon", "Pronto per un telefono vicino", "近くの電話のための準備ができた", "가까운 전화 준비"],
    "Ready for a visit": ["Listo para una visita", "Prêt pour une visite", "Bereit für einen Besuch", "Pronti per una visita", "訪問のための準備", "자주 묻는 질문"],
    "Ready for phone. Keep this app open.": ["Listo para el teléfono, mantén esta aplicación abierta.", "Prêt pour le téléphone. Gardez cette application ouverte.", "Bereit fürs Telefon. Halten Sie diese App offen.", "Pronto per telefono, tieni aperta questa app.", "電話の準備。このアプリを開いたままにします。", "휴대 전화에 대한 준비. 이 응용 프로그램을 엽니 다."],
    "Receive Pokémon from console": ["Recibe Pokémon de la consola", "Recevez Pokémon depuis la console", "Erhalte Pokémon von der Konsole", "Ricevi Pokémon dalla console", "コンソールからポケモンを受け取る", "콘솔에서 Pokémon 받기"],
    "Received walker failed verification.": ["Recibido walker falló la verificación.", "La vérification du marcheur reçu a échoué.", "Der erhaltene Walker hat die Verifizierung nicht bestanden.", "Il walker ricevuto ha fallito la verifica.", "ウォーカーが失敗した検証を受けました。", "수신된 walker는 검증을 실패했습니다."],
    "Received. Console copy is locked.": ["Recibido. La copia de la consola está cerrada.", "Reçu. La copie de la console est verrouillée.", "Empfangen. Konsolenkopie ist gesperrt.", "Ricevuto, la copia della console e' bloccata.", "受信。コンソールコピーはロックされます。", "수신. 콘솔 복사가 잠겨 있습니다."],
    "Receiving Pokémon…": ["Recibiendo Pokémon...", "Recevoir Pokémon...", "Erhalt von Pokémon...", "Ricevere Pokémon...", "ポケモンをプレゼント!", "포켓몬을..."],
    "Recovery and deletion": ["Recuperación y eliminación", "Récupération et suppression", "Einziehung und Löschung", "Recupero e cancellazione", "回復と削除", "복구 및 삭제"],
    "Recovery copies": ["Copias de respaldo", "Copies de secours", "Sicherungskopien", "Copie di sicurezza", "バックアップ", "백업 사본"],
    "Recovery copy deleted.": ["Copia de recuperación borrada.", "Copie de récupération supprimée.", "Wiedereinziehungskopie gelöscht.", "Copia di recupero cancellata.", "削除された回復コピー。", "복구 복사 삭제."],
    "Recovery copy failed verification. The existing copy was kept.": ["La copia de recuperación falló la verificación. La copia existente se mantuvo.", "La copie de récupération a échoué. La copie existante a été conservée.", "Die Wiederfindungskopie wurde nicht überprüft; die vorhandene Kopie wurde beibehalten.", "La copia di recupero ha fallito la verifica. La copia esistente è stata mantenuta.", "回復コピーが失敗した検証。既存のコピーは保存されていました。", "복구 사본은 검증을 실패했습니다. 기존 사본은 보관되었습니다."],
    "Rename profile": ["Perfil de nombre", "Renommer le profil", "Umbenennungsprofil", "Rinomina profilo", "プロフィールの名前を変更して下さい", "이름 프로필"],
    "Rename selected profile": ["Renombrado perfil seleccionado", "Renommer le profil sélectionné", "Ausgewähltes Profil umbenennen", "Rinominare il profilo selezionato", "選択したプロファイルの名前を変更する", "선택된 프로필"],
    "Reopen saved state": ["Estado ahorrado reabrir", "Réouvrir l'état sauvegardé", "Geschützter Staat öffnen", "Riaprire lo stato salvato", "保存状態の再開", "Reopen 저장 상태"],
    "Replace item": ["Sustitúyase el tema", "Remplacer l'élément", "Ersetzungsposition", "Sostituire l'oggetto", "項目を取り替えて下さい", "아이템 교체"],
    "Replace slot {0}": ["Reemplazar la ranura {0}", "Remplacer la fente {0}", "Slot ersetzen {0}", "Sostituisci slot {0}", "スロットを交換 {0}", "연락처 {0}"],
    "Replace the item in this slot?": ["¿Reemplazar el artículo en esta ranura?", "Remplacer l'article dans cette fente ?", "Ersetzen Sie den Artikel in diesem Slot?", "Sostituire l'elemento in questa slot?", "このスロットにアイテムを交換しますか?", "이 슬롯에서 아이템을 교체합니까?"],
    "Request is too large.": ["La solicitud es demasiado grande.", "La demande est trop grande.", "Die Anfrage ist zu groß.", "La richiesta e' troppo grande.", "リクエストは大きすぎます。", "요청은 너무 크다."],
    "Resolving turn": ["Resolver la curva", "Resolution du virage", "Auflösungsdrehung", "Risolvere il turno", "解決の回転", "관련 제품"],
    "Restart after restoring storage access.": ["Reinicie después de restaurar el acceso al almacenamiento.", "Redémarrer après la restauration de l'accès au stockage.", "Neustart nach Wiederherstellung des Speicherzugriffs.", "Riavviare dopo il ripristino dell'accesso allo storage.", "ストレージアクセスを復元した後に再起動します。", "복원 저장 액세스 후 재시작."],
    "Return Pokémon": ["Volver Pokémon", "Retour de Pokémon", "Pokémon zurückgeben", "Ritorno Pokémon", "ポケモン", "포켓몬스터"],
    "Return already acknowledged. Current walker unchanged.": ["Regreso ya reconocido. Caminata actual sin cambios.", "Retour déjà reconnu. Courant marcheur inchangé.", "Zurück bereits bestätigt. Aktueller Walker unverändert.", "Ritorno già riconosciuto. Corrente walker invariato.", "すでに認めたリターン。現在のウォーカーは変更されていません。", "이미 인정 된 반환. 현재 walker는 변경되지 않았습니다."],
    "Return awaiting confirmation": ["Regreso a la espera de confirmación", "Retour en attente de confirmation", "Rückgabe wartet auf Bestätigung", "Ritorno in attesa di conferma", "待たせた確認を返す", "반환 대기 확인"],
    "Return earned watts to HGSS to contribute toward unlocking routes. The current route's encounter and item tables come from your walker.": ["Retorno ganado watts a HGSS para contribuir a desbloquear rutas. El encuentro de la ruta actual y las tablas de elementos provienen de su caminante.", "Retour de watts gagnés HGSS pour contribuer au déverrouillage des routes. La rencontre de la route actuelle et les tables d'articles viennent de votre marcheur.", "Erworbene Watt zurück zu HGSS Die aktuellen Routenbegegnungs- und Item-Tabellen stammen von Ihrem Walker.", "Ritorno guadagnato watt a HGSS per contribuire allo sblocco delle rotte. L'incontro e i tavolini attuali del percorso provengono dal vostro camminatore.", "獲得したワットをリターンする HGSS ルートのロック解除に貢献します。現在のルートの出会いとアイテムテーブルは、ウォーカーから来ています。", "수입된 와트로 HGSS 경로 잠금을 해제하는 데 기여합니다. 현재 경로의 만남과 아이템 테이블은 워커에서 온다."],
    "Return pending — activities paused": ["Regreso pendiente - actividades paradas", "Retour en attente — activités interrompues", "Rückkehr noch ausstehend — Aktivitäten angehalten", "Ritorno in sospeso — attività sospese", "リターン・ペンディング — アクティビティ・パユース", "반환 pending - 활동 일시 중지"],
    "Return phone copy": ["Copia del teléfono de devolución", "Copie du téléphone de retour", "Rückgabe des Telefons", "Copia del telefono di ritorno", "携帯電話のコピーを返して下さい", "휴대폰 사본"],
    "Return your current Pokémon before receiving another.": ["Devuelve tu Pokémon actual antes de recibir otro.", "Retournez votre Pokémon actuel avant d'en recevoir un autre.", "Gib dein aktuelles Pokémon zurück, bevor du ein anderes erhältst.", "Ritorna il tuo attuale Pokémon prima di ricevere un altro.", "別の受信前に現在のポケモンを返却してください。", "다른 것을 받기 전에 현재 Pokémon을 반환합니다."],
    "Returned. Console unlocked.": ["Consola desbloqueada.", "Retourné. Console déverrouillée.", "Zurück. Konsole entsperrt.", "Rientrato. Console sbloccato.", "返される。 コンソールがロック解除されました。", "반환된. 콘솔 잠금 해제."],
    "Returning Pokémon…": ["Volviendo Pokémon...", "Retour de Pokémon...", "Zurück zu Pokémon...", "Ritorno Pokémon...", "ポケモンを戻す...", "포켓몬을..."],
    "Reward could not be stored.": ["La recompensa no puede ser almacenada.", "La récompense n'a pas pu être stockée.", "Die Belohnung konnte nicht gespeichert werden.", "La ricompensa non poteva essere memorizzata.", "リワードは保存できませんでした。", "보상은 저장될 수 없습니다."],
    "Reward settings differ": ["Ajustes de recompensa difieren", "Les paramètres de la récompense diffèrent", "Die Belohnungseinstellungen unterscheiden sich", "Le impostazioni di coda differiscono", "リワードの設定は異なります", "보상 설정은 다릅니다."],
    "Route": ["Ruta", "Itinéraire", "Route", "Itinerario", "路線図", "오시는 길"],
    "SD Transporter repository": ["Repositorio SD Transporter", "Dépôt SD Transporter", "SD Transporter Repository", "SD Transporter repository", "SDトランスポーターリポジトリ", "SD 운송업자 저장소"],
    "SD Transporter's console features build on": ["Las características de consola de SD Transporter se basan en", "Les fonctionnalités de console de SD Transporter s'appuient sur", "SD Transporters Konsolenfunktionen bauen auf", "Le caratteristiche della console SD Transporter si basano su", "SDトランスフォーマーのコンソールは、上に構築されています", "SD Transporter의 콘솔 기능 구축"],
    "Save": ["Guardar", "Enregistrer", "Sparen", "Salva", "保存する", "(주)"],
    "Save this console": ["Guarda esta consola", "Enregistrer cette console", "Speichern Sie diese Konsole", "Salvare questa console", "このコンソールを保存", "이 콘솔을 저장"],
    "Saved battle result differs.": ["El resultado de batalla ahorrado difiere.", "Le résultat de la bataille enregistrée diffère.", "Das gespeicherte Schlachtergebnis unterscheidet sich.", "Risparmio risultato di battaglia differisce.", "戦闘結果が異なります。", "저장된 전투 결과가 다릅니다."],
    "Saved battle session is damaged.": ["La sesión de batalla salvada está dañada.", "La session de combat sauvegardée est endommagée.", "Gespeicherte Battle Session ist beschädigt.", "La sessione di battaglia salvata è danneggiata.", "保存されたバトルセッションが破損しています。", "저장된 전투 세션은 손상됩니다."],
    "Saved reward is damaged.": ["La recompensa salvada está dañada.", "La récompense enregistrée est endommagée.", "Die ersparte Belohnung ist beschädigt.", "La ricompensa salvata è danneggiata.", "保存された報酬は破損しています。", "보호된 보상은 손상됩니다."],
    "Saved state could not be verified.": ["El estado guardado no puede ser verificado.", "L'état sauvegardé n'a pas pu être vérifié.", "Der gespeicherte Zustand konnte nicht verifiziert werden.", "Lo stato salvato non poteva essere verificato.", "保存状態が確認できません。", "저장된 상태는 확인되지 않을 수 있었습니다."],
    "Saved state failed verification. Existing files were kept for recovery.": ["La verificación del estado guardado falló. Los archivos existentes fueron guardados para la recuperación.", "L'état sauvegardé a échoué. Les fichiers existants ont été conservés pour récupération.", "Die Überprüfung des gespeicherten Zustands ist fehlgeschlagen. Vorhandene Dateien wurden zur Wiederherstellung aufbewahrt.", "I file esistenti sono stati conservati per il recupero.", "保存状態が失敗した検証。 既存のファイルは回復のために保持されていました。", "저장된 상태는 검증을 실패했습니다. Existing 파일은 복구를 위해 보관되었습니다."],
    "Saved state reopened.": ["Estado salvado reabierto.", "L'état sauvé a rouvert.", "Der gerettete Staat wurde wieder geöffnet.", "Stato salvato riaperto.", "保存された状態が再オープンしました。", "저장된 상태는 재개합니다."],
    "Saved trainer binding is damaged. Existing files were kept.": ["Se daña la unión del entrenador guardado. Los archivos existentes fueron guardados.", "La fixation du formateur est endommagée. Les fichiers existants ont été conservés.", "Die gespeicherte Trainerbindung ist beschädigt, vorhandene Dateien wurden aufbewahrt.", "Il legame del formatore salvato è danneggiato. I file esistenti sono stati tenuti.", "保存されたトレーナーのバインディングは破損しています。既存のファイルは保存されていました。", "저장된 트레이너 바인딩은 손상됩니다. 기존 파일이 보관되었습니다."],
    "Saving both gifts": ["Salvando ambos regalos", "Sauver les deux cadeaux", "Beide Geschenke sparen", "Salvare entrambi i regali", "両方の贈り物を節約", "모두 저장"],
    "Search nearby phones": ["Buscar teléfonos cercanos", "Rechercher les téléphones à proximité", "Suchen Sie in der Nähe Telefone", "Cerca telefoni vicini", "近隣の携帯電話を検索", "인근 휴대폰"],
    "Searching for nearby Pokewalkers": ["Búsqueda por cerca Pokewalkers", "Recherche à proximité Pokewalkers", "Auf der Suche nach der Nähe Pokewalkers", "Cercare nelle vicinanze Pokewalkers", "近隣の検索 Pokewalkers", "자주 묻는 질문 Pokewalkers"],
    "Seconds per step": ["Segundos por paso", "Secondes par pas", "Sekunden pro Schritt", "Secondi per passo", "1歩あたりの秒数", "한 걸음당 초"],
    "Select a move": ["Seleccione un movimiento", "Sélectionner un mouvement", "Wählen Sie einen Move", "Selezionare una mossa", "移動を選択", "선택하기"],
    "Select an active Pokémon and finish syncing first.": ["Seleccione un Pokémon activo y termine la sincronización primero.", "Sélectionnez un Pokémon actif et terminez d'abord la synchronisation.", "Wählen Sie ein aktives Pokémon aus und beenden Sie zuerst die Synchronisierung.", "Selezionare un Pokémon attivo e terminare la sincronizzazione prima.", "アクティブなポケモンを選択し、最初に同期を完了します。", "포켓몬을 선택하고 첫 번째 동기화를 완료하십시오."],
    "Selected {0}.": ["Seleccionado {0}.", "Sélectionné {0}.", "Ausgewählt {0}.", "Selezionato {0}.", "選択する {0}.", "- 연혁 {0}."],
    "Selected · ": ["Seleccionado · ", "Sélectionné · ", "Ausgewählt · ", "Selezionato · ", "選択済み・ ", "선택 · "],
    "Session revoked": ["Período de sesiones revocado", "Séance révoquée", "Sitzung widerrufen", "Sessione revocata", "セッション再発", "세션 revoked"],
    "Settings": ["Ajustes", "Paramètres", "Einstellungen", "Impostazioni", "設定", "설정"],
    "Slot {0}: {1}": ["Ranura {0}: {1}", "Fente {0}: {1}", "Slot {0}: {1}", "Fessura {0}: {1}", "スロットスロット {0}: {1}", "팟캐스트 {0}: {1}"],
    "Source and licence": ["Fuente y licencia", "Source et licence", "Quelle und Lizenz", "Fonte e licenza", "ソースとライセンス", "근원과 면허"],
    "Start visit": ["Visita inicial", "Début de la visite", "Beginn des Besuchs", "Iniziare a visitare", "見学開始", "자주 묻는 질문"],
    "Starting battle": ["Comenzar batalla", "Début de la bataille", "Startschussschlacht", "La battaglia di partenza", "バトル開始", "전투 시작"],
    "Step source": ["Fuente de pasos", "Source des pas", "Schrittquelle", "Fonte dei passi", "歩数の計測方法", "걸음 수 계산 방식"],
    "Steps": ["Pasos", "Étapes", "Stufen", "Passi", "ステップ", "한국어 (Korean)"],
    "Storage needs attention": ["Almacenamiento necesita atención", "Le stockage doit faire l'objet d'une attention particulière", "Storage braucht Aufmerksamkeit", "La conservazione ha bisogno di attenzione", "貯蔵は注意を必要とします", "저장은 주의합니다"],
    "Storage needs attention. Existing files were kept.": ["El almacenamiento necesita atención. Los archivos existentes fueron guardados.", "Les dossiers existants ont été conservés.", "Speichern braucht Aufmerksamkeit. Vorhandene Dateien wurden aufbewahrt.", "Lo stoccaggio ha bisogno di attenzione. I file esistenti sono stati tenuti.", "ストレージには注意が必要です。既存のファイルは保存されていました。", "저장은 주의합니다. 기존 파일이 보관되었습니다."],
    "Storage needs attention. Open Settings and Recovery copies.": ["Almacenamiento necesita atención. Configuración abierta y copias de recuperación.", "Le stockage a besoin d'attention. Ouvrez les paramètres et les copies de récupération.", "Storage braucht Aufmerksamkeit. Open Settings und Recovery Kopien.", "Lo storage ha bisogno di attenzione. Aprire Impostazioni e copie di recupero.", "ストレージには注意が必要です。 設定と復元のコピーを開きます。", "저장은 주의해야 합니다. 설정 및 복구 복사를 엽니다."],
    "Stored information": ["Información almacenada", "Informations stockées", "Gespeicherte Informationen", "Informazioni memorizzate", "店舗情報", "매장 정보"],
    "Sync failed.": ["Sincron falló.", "Sync a échoué.", "Sync fehlgeschlagen.", "Sync ha fallito.", "同期が失敗しました。", "Sync 실패."],
    "Sync failed: {0} Retry with the same console. Console recovery revokes this session and restores its earlier snapshot.": ["Sincron: {0} Retrocede con la misma consola. La recuperación de la consola revoca esta sesión y restaura su instantánea anterior.", "Sync a échoué : {0} Réessayer avec la même console. Console récupération révoque cette session et restaure son instantané antérieur.", "Sync fehlgeschlagen: {0} Wiederholen Sie es mit derselben Konsole.Die Konsolenwiederherstellung widerruft diese Sitzung und stellt den früheren Snapshot wieder her.", "Sync ha fallito: {0} Ripristino con la stessa console. Console recupero revoca questa sessione e ripristina la sua snapshot precedente.", "同期が失敗しました: {0} 同じコンソールで再試行します。コンソールの回復はこのセッションを繰り返し、以前のスナップショットを復元します。", "Sync 실패: {0} 동일한 콘솔을 가진 Retry. 콘솔 복구는이 세션을 수정하고 이전 스냅 샷을 복원합니다."],
    "Sync session does not match.": ["Sincronización no coincide.", "La session Sync ne correspond pas.", "Die Synchronisierungssitzung stimmt nicht überein.", "La sessione di sincronizzazione non corrisponde.", "同期セッションは一致しません。", "Sync 세션은 일치하지 않습니다."],
    "Sync with a 3DS or NDS console over local Wi-Fi": ["Sincronización con una consola de 3DS o NDS en la zona Wi-Fi", "Synchroniser avec une console 3DS ou NDS sur local Wi-Fi", "Synchronisieren mit einer 3DS- oder NDS-Konsole Wi-Fi", "Sincronizza con una console 3DS o NDS sul locale Wi-Fi", "ローカル上の3DSまたはNDSコンソールと同期する Wi-Fi", "로컬에 3DS 또는 NDS 콘솔과 동기화 Wi-Fi"],
    "TWiLight Menu++": ["TWiLight Menu+", "Menu TWilight++", "TWiLight Menü ++", "TWiLight Menu +", "TWiLight メニュー ++", "TWiLight 메뉴++"],
    "That move has no PP left": ["Ese movimiento no tiene PP izquierda", "Ce mouvement n'a pas de gauche PP", "Dieser Schritt hat keinen PP mehr", "Quella mossa non ha PP lasciato", "その動きにPPが残っていない", "그 움직임은 PP가 왼쪽이 없다."],
    "The Pokemon played together. Both gifts were saved. Meet again tomorrow.": ["El Pokemon jugó juntos, ambos regalos fueron salvados, nos vemos mañana.", "Le Pokémon a joué ensemble, les deux cadeaux ont été sauvés, on se retrouve demain.", "Die Pokémon spielten zusammen. Beide Geschenke wurden gerettet. Treffen Sie sich morgen wieder.", "I Pokemon hanno giocato insieme, entrambi i regali sono stati salvati.", "ポケモンが一緒にプレーしました。贈り物も保存されていました。明日は再び会います。", "Pokemon이 함께 연주했습니다. 둘 다 선물이 저장되었습니다. 다시 내일 만나십시오."],
    "The Pokémon play together and each Pokewalker receives a gift. The same two devices can meet once per day. Partners remain in their own profiles.": ["Los Pokémon juegan juntos y cada uno Pokewalker recibe un regalo. Los mismos dos dispositivos pueden reunirse una vez al día. Los socios permanecen en sus propios perfiles.", "Les Pokémon jouent ensemble et chacun Pokewalker Les deux mêmes appareils peuvent se rencontrer une fois par jour. Les partenaires restent dans leurs propres profils.", "Die Pokémon spielen zusammen und jeder Pokewalker Die beiden Geräte können sich einmal am Tag treffen. Die Partner bleiben in ihren eigenen Profilen.", "I Pokémon giocano insieme e ciascuno Pokewalker Gli stessi due dispositivi possono incontrarsi una volta al giorno. I partner rimangono nei loro profili.", "ポケモンが一緒に遊び、それぞれ Pokewalker ギフトを受け取る。同じ2つのデバイスは、1日1回満たすことができます。 パートナーは自分のプロフィールに残ります。", "Pokémon은 함께 플레이하고 각각 Pokewalker 선물을받습니다. 동일한 두 장치는 하루에 한 번 만날 수 있습니다. 파트너는 자신의 프로필에 남아 있습니다."],
    "The app keeps up to ten recovery copies per Pokéwalker. A new copy is verified before the oldest is removed. Recovery copies are separate from active profiles and are not loaded automatically.": ["La aplicación mantiene hasta diez copias de recuperación por Pokéwalker. Una copia nueva se verifica antes de que se elimine el más antiguo. Las copias de recuperación están separadas de los perfiles activos y no se cargan automáticamente.", "L'application conserve jusqu'à dix copies de récupération par Pokéwalker. Une nouvelle copie est vérifiée avant que la plus ancienne ne soit retirée. Les copies de récupération sont séparées des profils actifs et ne sont pas chargées automatiquement.", "Die App hält bis zu zehn Wiederherstellungskopien pro Pokéwalker. Eine neue Kopie wird überprüft, bevor die älteste entfernt wird. Wiederherstellungskopien sind von aktiven Profilen getrennt und werden nicht automatisch geladen.", "L'app conserva fino a dieci copie di recupero per Pokéwalker. Una nuova copia viene verificata prima che il più antico venga rimosso. Le copie di recupero sono separate dai profili attivi e non vengono caricate automaticamente.", "アプリは最大10枚の回復コピーを1枚保持します。 Pokéwalker. 最古のコピーが削除される前に、新しいコピーが検証されます。 復元コピーはアクティブなプロファイルとは分離され、自動的にロードされません。", "앱은 최대 10개의 복구 복사본을 유지합니다. Pokéwalker. 새로운 사본은 가장 오래된 제거되기 전에 확인됩니다. 회복 사본은 활동적인 단면도에서 분리되고 자동적으로 적재되지 않습니다."],
    "The battle ended in a draw.": ["La batalla terminó en un sorteo.", "La bataille s'est terminée par un tirage au sort.", "Der Kampf endete mit einem Unentschieden.", "La battaglia terminò in un pareggio.", "決闘が終わりました。", "전투는 그리기에서 끝납니다."],
    "The companion is licensed under GPL-3.0-or-later.": ["El compañero está licenciado bajo GPL-3.0-o-later.", "Le compagnon est titulaire d'une licence en vertu de la GPL-3.0 ou plus tard.", "Der Begleiter ist unter GPL-3.0-or-later lizenziert.", "Il compagno è sotto licenza GPL-3.0-or-later.", "同行者はGPL-3.0-or-laterでライセンスされています。", "동반자는 GPL-3.0-or-later에서 라이선스를 받습니다."],
    "The other phone is not running a compatible Pokewalker.": ["El otro teléfono no es compatible Pokewalker.", "L'autre téléphone n'est pas compatible Pokewalker.", "Das andere Telefon führt keine kompatible Pokewalker.", "L'altro telefono non è in esecuzione di un compatibile Pokewalker.", "他の電話は互換性がありません Pokewalker.", "다른 전화는 호환되지 않습니다. Pokewalker."],
    "The other phone sent invalid Pokémon details.": ["El otro teléfono envió detalles inválidos de Pokémon.", "L'autre téléphone a envoyé des données de Pokémon invalides.", "Das andere Telefon schickte ungültige Pokémon-Details.", "L'altro telefono ha inviato dettagli Pokémon non validi.", "他の携帯電話は無効なポケモンの詳細を送信しました。", "다른 전화는 잘못된 포켓몬 세부 정보를 보냈습니다."],
    "The saved return checksum was missing or did not match. Keep the console on Phone sync and retry. Your phone copy remains locked.": ["La suma de comprobación de retorno guardada desapareció o no coincidió. Mantenga la consola en la sincronización y reingreso del teléfono. Su copia de teléfono permanece bloqueada.", "La somme de contrôle de retour enregistrée était manquante ou ne correspondait pas. Gardez la console sur la synchronisation du téléphone et réessayez. Votre copie de téléphone reste verrouillée.", "Die gespeicherte Rücksendesumme fehlte oder stimmte nicht überein. Halten Sie die Konsole auf Telefon synchron und versuchen Sie es erneut. Ihre Telefonkopie bleibt gesperrt.", "Il checksum di ritorno salvato mancava o non corrispondeva. Mantenere la console sulla sincronizzazione del telefono e riprovare. La copia del telefono rimane bloccata.", "保存されたリターンチェックサムが欠落していたり、一致しなかった。電話の同期と再試行のコンソールをキープしてください。あなたの電話コピーはロックされたままです。", "저장된 반환 체크섬은 누락되었거나 일치하지 않았습니다. 전화 동기화 및 재발에 콘솔을 유지하십시오. 휴대폰 사본은 잠겨 있습니다."],
    "The selected Pokémon changed. Reconnect from its current profile.": ["El Pokémon seleccionado cambió. Reconecte de su perfil actual.", "Le Pokémon sélectionné a changé. Reconnecter à partir de son profil actuel.", "Das ausgewählte Pokémon hat sich geändert. Reconnect von seinem aktuellen Profil.", "Il Pokémon selezionato è cambiato. Riconnettersi dal suo profilo attuale.", "選択したポケモンが変更されました。現在のプロファイルから再接続します。", "선택된 포켓몬이 변경됩니다. 현재 프로필에서 다시 연결됩니다."],
    "The selected move is unavailable.": ["El movimiento seleccionado no está disponible.", "Le déplacement sélectionné n'est pas disponible.", "Der ausgewählte Zug ist nicht verfügbar.", "La mossa selezionata non è disponibile.", "選択された移動は利用できません。", "선택된 이동은 사용할 수 없습니다."],
    "These Pokewalkers already met today.": ["Éstos PokewalkerYa nos conocemos hoy.", "Ces Pokewalkers déjà rencontré aujourd'hui.", "Diese PokewalkerHeute haben wir uns schon getroffen.", "Questi PokewalkerSi è già incontrato oggi.", "こんな感じで Pokewalkerすでに今日会いました。", "이 름 Pokewalkers 이미 오늘 만났습니다."],
    "These Pokémon cannot visit.": ["Estos Pokémon no pueden visitar.", "Ces Pokémon ne peuvent pas venir.", "Diese Pokémon können sie nicht besuchen.", "Questi Pokémon non possono visitare.", "こちらのポケモンはお立ち寄りできません。", "이 Pokémon은 방문할 수 없습니다."],
    "This Pokéwalker already received today's gift.": ["Esto. Pokéwalker ya recibió el regalo de hoy.", "Cette Pokéwalker déjà reçu le cadeau d'aujourd'hui.", "Dies ist Pokéwalker Das heutige Geschenk haben wir bereits erhalten.", "Questo e' questo. Pokéwalker già ricevuto il dono di oggi.", "詳しくはこちら Pokéwalker すでに今日の贈り物を受け取りました。", "... Pokéwalker 이미 오늘 선물 받았습니다."],
    "This battle is already complete.": ["Esta batalla ya está completa.", "Cette bataille est déjà terminée.", "Dieser Kampf ist bereits abgeschlossen.", "Questa battaglia è già completa.", "この戦いはすでに完了しています。", "이 전투는 이미 완료됩니다."],
    "This handoff was revoked. Try Receive again for a fresh handoff.": ["Este desvío fue revocado. Intente Recibir de nuevo para un nuevo desvío.", "Cette remise a été révoquée. Essayez de recevoir une nouvelle remise.", "Dieses Handoff wurde widerrufen. Versuchen Sie erneut Empfangen für ein neues Handoff.", "Questo decollo è stato revocato, prova a ricevere un nuovo decollo.", "このハンドオフが再発されました。新鮮なハンドオフのためにもう一度受け取りましょう。", "이 핸프오프가 부활되었습니다. 신선한 핸프오프를 다시 받아보세요."],
    "This iPhone does not provide step history.": ["Este iPhone no proporciona historia de paso.", "Cet iPhone ne fournit pas d'historique des étapes.", "Dieses iPhone bietet keine Schritthistorie.", "Questo iPhone non fornisce la cronologia delle fasi.", "このiPhoneはステップ履歴を提供していません。", "이 iPhone은 단계의 역사를 제공하지 않습니다."],
    "This independent project is not affiliated with Nintendo, Creatures, Game Freak or The Pokémon Company. Game names identify compatibility. Displayed game sprites, menus and sound scores come from your own Pokémon data. Retail ROMs, saves and firmware are not bundled. The device shell image was supplied by the project owner; its original sample LCD is covered by the live display. Image rights remain with their respective owners.": ["Este proyecto independiente no está afiliado a Nintendo, Creatures, Game Freak o The Pokémon Company. Los nombres de los juegos identifican la compatibilidad. Los sprites de juego, menús y puntuaciones sonoras vienen de sus propios datos de Pokémon. Los ROMs minoristas, los ahorros y el firmware no están empaquetados. La imagen de la shell del dispositivo fue suministrada por el propietario del proyecto; su muestra original LCD está cubierta por la pantalla en vivo.", "Ce projet indépendant n'est pas affilié à Nintendo, Creatures, Game Freak ou The Pokémon Company. Les noms de jeux identifient la compatibilité. Les sprites, les menus et les partitions sonores des jeux affichés proviennent de vos propres données Pokémon. Les ROM, les sauvegardes et les firmwares ne sont pas groupés. L'image de l'appareil a été fournie par le propriétaire du projet; son écran LCD original est couvert par l'affichage en direct.", "Dieses unabhängige Projekt ist nicht mit Nintendo, Creatures, Game Freak oder The Pokémon Company verbunden. Spielnamen identifizieren Kompatibilität. Angezeigte Spiel-Sprites, Menüs und Sound-Scores stammen aus Ihren eigenen Pokémon-Daten. Einzelhandels-ROMs, Speicher und Firmware sind nicht gebündelt. Das Gerät Shell-Image wurde vom Projektbesitzer geliefert; das Original-Muster-LCD wird durch das Live-Display abgedeckt. Bildrechte verbleiben bei ihren jeweiligen Besitzern.", "Questo progetto indipendente non è affiliato a Nintendo, Creatures, Game Freak o The Pokémon Company. I nomi dei giochi identificano la compatibilità. I germogli di gioco visualizzati, menu e punteggi sonori provengono dai propri dati Pokémon. Le ROM al dettaglio, i risparmi e il firmware non sono in bundle. L'immagine della shell del dispositivo è stata fornita dal proprietario del progetto; il suo campione LCD originale è coperto dal display live.", "この独立したプロジェクトは、任天堂、クリーチャー、ゲームフリーク、またはポケモン会社と提携していません。ゲーム名は互換性を識別します。表示されたゲームスプライト、メニュー、サウンドスコアは、あなた自身のポケモンデータから来ています。小売ROM、保存、ファームウェアはバンドルされていません。デバイスシェルイメージは、プロジェクト所有者によって供給されました。元のサンプルLCDは、ライブディスプレイで覆われています。画像の権利は、それぞれの所有者に残っています。", "이 독립적 인 프로젝트는 Nintendo, Creatures, Game Freak 또는 The Pokémon Company와 제휴하지 않습니다. 게임 이름은 호환성을 식별합니다. 표시 된 게임 스프라이트, 메뉴 및 사운드 점수는 자신의 Pokémon 데이터에서 제공됩니다. 소매 ROM, 저장 및 펌웨어는 번들하지 않습니다. 장치 쉘 이미지는 프로젝트 소유자에 의해 공급되었습니다. 원래 샘플 LCD는 라이브 디스플레이로 덮여 있습니다. 이미지 권리는 해당 소유자와 함께 남아 있습니다."],
    "This phone session was already retired. Start a fresh handoff.": ["Esta sesión telefónica ya estaba retirada.", "Cette session téléphonique était déjà à la retraite.", "Diese Telefonsitzung war bereits im Ruhestand. Starten Sie eine neue Handoff.", "Questa sessione di telefono era già in pensione.", "既に退会しました。 新鮮な手渡を開始します。", "이 전화 세션은 이미 은퇴했습니다. 신선한 손전등을 시작하십시오."],
    "This phone session was already returned or deleted.": ["Esta sesión telefónica ya fue devuelta o eliminada.", "Cette session téléphonique a déjà été retournée ou supprimée.", "Diese Telefonsitzung wurde bereits zurückgegeben oder gelöscht.", "Questa sessione telefonica è stata già restituita o cancellata.", "この電話セッションは既に返されたり削除されたりしました。", "이 전화 세션은 이미 반환되거나 삭제되었습니다."],
    "This walker is already checked out to a different session.": ["Este caminante ya está registrado en una sesión diferente.", "Ce marcheur est déjà vérifié à une autre session.", "Dieser Walker ist bereits zu einer anderen Sitzung ausgecheckt.", "Questo walker è già controllato in una sessione diversa.", "このウォーカーは、すでに異なるセッションにチェックアウトされています。", "이 워커는 이미 다른 세션에 체크 아웃."],
    "Time-based walking": ["Caminando en el tiempo", "Marche dans le temps", "Zeitbasiertes Gehen", "Camminata a tempo", "タイムベースウォーキング", "시간 기반 산책"],
    "To remove a Pokémon, select its profile and use Settings > Delete active walker. Recovery snapshots remain separate.": ["Para eliminar un Pokémon, seleccione su perfil y utilice Ajustes  ⁇  Eliminar caminante activo. Las instantáneas de recuperación permanecen separadas.", "Pour supprimer un Pokémon, sélectionnez son profil et utilisez Paramètres > Supprimer le marcheur actif. Les instantanés de récupération restent séparés.", "Um ein Pokémon zu entfernen, wählen Sie sein Profil aus und verwenden Sie Einstellungen > Aktiven Wanderer löschen.", "Per rimuovere un Pokémon, selezionare il suo profilo e utilizzare Impostazioni > Eliminare walker attivo.", "ポケモンを削除するには、そのプロファイルを選択し、[設定]> [アクティブなウォーカーを削除]を使用します。 回復スナップショットは別々に残ります。", "포켓몬을 제거하려면 프로필을 선택하고 Settings > Delete active walker를 사용하십시오. Recovery Snapshots는 분리되어 있습니다."],
    "Today": ["Hoy", "Aujourd'hui", "Heute", "Oggi", "今日更新", ". . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . ."],
    "Trainer": ["Entrenador", "Formateur", "Ausbilder", "Allenatore", "トレーナー", "회사 소개"],
    "Trainer card": ["Ficha de entrenador", "Carte Dresseur", "Trainerpass", "Scheda Allenatore", "トレーナーカード", "트레이너 카드"],
    "Trainer name or ID does not match this profile. Recover the console handoff and select the matching profile.": ["El nombre del entrenador o la identificación no coinciden con este perfil. Recuperar el handoff de la consola y seleccionar el perfil de coincidencia.", "Nom du formateur ou ID ne correspond pas à ce profil. Récupérez la console handoff et sélectionnez le profil correspondant.", "Der Name oder die ID des Trainers stimmen nicht mit diesem Profil überein.", "Il nome o l'ID del formatore non corrisponde a questo profilo. Recuperare il handoff della console e selezionare il profilo corrispondente.", "トレーナー名またはIDはこのプロファイルに一致しません。 コンソールのハンドオフを回復し、マッチングプロファイルを選択します。", "트레이너 이름 또는 ID는이 프로필과 일치하지 않습니다. 콘솔을 복구하고 일치하는 프로필을 선택하십시오."],
    "Trainer name or Trainer ID does not match this phone profile. Select the matching walker.": ["El nombre del entrenador o el ID del entrenador no coincide con este perfil del teléfono. Seleccione el caminante que coincida.", "Nom du formateur ou identifiant du formateur ne correspond pas à ce profil téléphonique. Sélectionnez le marcheur correspondant.", "Der Trainername oder die Trainer-ID stimmt nicht mit diesem Telefonprofil überein.", "Nome Trainer o Trainer ID non corrisponde a questo profilo del telefono. Selezionare il walker corrispondente.", "トレーナー名またはトレーナーIDは、この携帯電話のプロファイルに一致しません。 マッチングウォーカーを選択します。", "트레이너 이름 또는 트레이너 ID는이 전화 프로필과 일치하지 않습니다. 일치하는 워커를 선택하십시오."],
    "Trainer unavailable": ["Entrenador no disponible", "Dresseur indisponible", "Trainer nicht verfügbar", "Allenatore non disponibile", "トレーナーは利用できません", "트레이너 사용 불가"],
    "Turn on Bluetooth and allow Pokewalker access in Settings.": ["Enciende. Bluetooth y permitir Pokewalker acceso en Ajustes.", "Allumez Bluetooth et permettre Pokewalker accès dans les paramètres.", "Einschalten Bluetooth und erlauben Pokewalker Zugriff in Settings.", "Accendere Bluetooth e consentire Pokewalker accesso in Impostazioni.", "ターンダウン Bluetooth そして許可して下さい Pokewalker 設定でアクセスします。", "기타 제품 Bluetooth 그리고 허용 Pokewalker 설정에서 액세스."],
    "Two different registered Pokewalkers with partners are required.": ["Dos registrados diferentes Pokewalkers con socios son necesarios.", "Deux personnes différentes enregistrées Pokewalkers avec les partenaires sont nécessaires.", "Zwei verschiedene registrierte Pokewalkers mit Partnern erforderlich sind.", "Due diversi registrati Pokewalkers con i partner sono necessari.", "登録された2つの異なる Pokewalkerパートナー様とお取引下さい。", "두 개의 다른 등록 Pokewalkers와 파트너가 필요합니다."],
    "Unexpected activity confirmation.": ["Confirmación de actividad inesperada.", "Une confirmation d'activité inattendue.", "Unerwartete Aktivitätsbestätigung", "Conferma di attività inaspettata.", "予期しないアクティビティの確認。", "유효성 검사."],
    "Unexpected battle confirmation.": ["Confirmación de batalla inesperada.", "Confirmation inattendue de la bataille.", "Unerwartete Kampfbestätigung.", "Una conferma di battaglia inaspettata.", "予想外の戦闘確認。", "배틀 확인."],
    "Unexpected battle start.": ["Comienzo de batalla inesperado.", "Un début de bataille inattendu.", "Unerwarteter Kampfbeginn.", "Inaspettato inizio di battaglia.", "予想外の戦いの始まり。", "전투 시작."],
    "Unexpected battle turn.": ["Un giro de batalla inesperado.", "Tourne la bataille inattendue.", "Unerwartete Schlachtwende.", "Inaspettato giro di battaglia.", "予想外の戦いの回転。", "폭발적인 전투 회전."],
    "Unexpected connection request.": ["Solicitud de conexión inesperada.", "Demande de connexion inattendue.", "Unerwartete Verbindungsanforderung.", "Richiesta di connessione inaspettata.", "予想外の接続要求。", "연결 요청이 없습니다."],
    "Unexpected connection response.": ["Respuesta de conexión inesperada.", "Réponse inattendue à la connexion.", "Unerwartete Verbindungsreaktion.", "Risposta di connessione inaspettata.", "期待外の接続応答。", "비교된 연결 응답."],
    "Unexpected visit confirmation.": ["Confirmación de visita inesperada.", "Une confirmation de visite inattendue.", "Unerwartete Besuchsbestätigung", "Conferma di visita inaspettata.", "予期しない訪問確認。", "자주 묻는 질문"],
    "Unexpected visit.": ["Visita inesperada.", "Visite inattendue.", "Unerwarteter Besuch.", "Visita inaspettata.", "見学予定外", "방문을 계획."],
    "Unknown Pokémon": ["Unknown Pokémon", "Pokémon inconnu", "Unbekannte Pokémon", "Pokémon sconosciuto", "未知のポケモン", "알 수없는 포켓몬"],
    "Unknown item": ["Tema desconocido", "Élément inconnu", "Unbekannt", "Oggetto sconosciuto", "不明な項目", "관련 상품"],
    "Unknown profile.": ["Perfil desconocido.", "Profil inconnu.", "Profil unbekannt.", "Un profilo sconosciuto.", "不明なプロファイル。", "잘 알려진 프로필."],
    "Unknown sync endpoint.": ["Punto final desconocido de sincronización.", "Fin de la synchronisation inconnue.", "Unbekannter Sync-Endpunkt.", "Sconosciuto punto finale di sincronizzazione.", "未知の同期エンドポイント。", "알려진 동기화 endpoint."],
    "Unsupported Bluetooth message.": ["Sin apoyo Bluetooth Mensaje.", "Sans support Bluetooth Message.", "Nicht unterstützt Bluetooth Nachricht.", "Non supportato Bluetooth messaggio.", "サポートされていない Bluetooth メッセージ。", "지원되지 않음 Bluetooth 이름 *"],
    "Use selected move": ["Use el movimiento seleccionado", "Utiliser le déplacement sélectionné", "Verwenden Sie selected move", "Utilizzare la mossa selezionata", "選択された移動を使用する", "선택된 이동"],
    "Version": ["Versión", "Version", "Version", "Versione", "バージョン", "버전"],
    "Visit a Pokéwalker": ["Visitar un Pokéwalker", "Visitez une Pokéwalker", "Besuch a Pokéwalker", "Visitare una Pokéwalker", "訪問する Pokéwalker", "자주 묻는 질문 Pokéwalker"],
    "Visit another profile on this phone, or connect to a nearby phone over Bluetooth.": ["Visite otro perfil en este teléfono, o conéctese a un teléfono cercano Bluetooth.", "Visitez un autre profil sur ce téléphone, ou connectez-vous à un téléphone voisin par Bluetooth.", "Besuchen Sie ein anderes Profil auf diesem Telefon oder verbinden Sie sich mit einem nahe gelegenen Telefon über Bluetooth.", "Visitare un altro profilo su questo telefono, o connettersi a un telefono vicino Bluetooth.", "この電話の別のプロフィールにアクセスするか、または近くの電話に接続して下さい Bluetooth.", "이 전화에서 다른 프로필을 방문하거나 가까운 전화에 연결 Bluetooth."],
    "Visit complete. Gifts saved.": ["Visita completa. Regalos guardados.", "Visite terminée. Cadeaux sauvegardés.", "Besuch komplett. Geschenke gespeichert.", "Visita completa. Regali salvati.", "訪問完了。 ギフト保存。", "전체 방문. 저장 된 선물."],
    "WFC connection failed. Check compatible Wi-Fi settings.": ["Error de conexión WFC. Comprobar compatible Wi-Fi Ajustes.", "La connexion WFC a échoué. Wi-Fi les paramètres.", "WFC-Verbindung fehlgeschlagen. Kompatibilität prüfen Wi-Fi Einstellungen.", "Collegamento WFC fallito. Controllare compatibile Wi-Fi impostazioni.", "WFC接続が失敗しました。 互換性をチェックする Wi-Fi 設定。", "WFC 연결이 실패했습니다. 호환 가능 Wi-Fi 설정."],
    "Waiting for the other move": ["Esperando el otro movimiento", "Attendre l'autre mouvement", "Warten auf den anderen Zug", "In attesa dell'altra mossa", "他の動きを待ちます", "다른 이동을 위해 대기"],
    "Waiting for the other phone": ["Esperando el otro teléfono", "Attendre l'autre téléphone", "Warten auf das andere Telefon", "Attendere l'altro telefono", "他の携帯電話を待っています", "다른 전화에 대한 대기"],
    "Waiting for the other player": ["Esperando al otro jugador", "Attendre l'autre joueur", "Warten auf den anderen Spieler", "Aspettando l'altro giocatore", "他のプレイヤーを待っています", "다른 플레이어의 기대"],
    "Walker 1": ["Walker 1", "Marcheur 1", "Walker 1", "Walker 1", "ウォーカー 1", "워커 1"],
    "Walker data check failed. Your last saved progress was kept.": ["El cheque de datos de Walker falló, su último progreso guardado se mantuvo.", "La vérification des données de Walker a échoué.", "Die Walker-Datenprüfung ist fehlgeschlagen. Der letzte gespeicherte Fortschritt wurde beibehalten.", "Il controllo dei dati di Walker non è riuscito. Il tuo ultimo progresso salvato è stato mantenuto.", "ウォーカーのデータチェックが失敗しました。 保存された最後の進捗が保存されました。", "워커 데이터 체크가 실패했습니다. 마지막으로 저장된 진행 상황을 유지했습니다."],
    "Walker data includes trainer information, Pokémon and step totals. It is sent directly to the console IP you enter over an unencrypted local connection. Use a trusted network. No developer server receives it.": ["Los datos de Walker incluyen información de entrenadores, Pokémon y totales de pasos. Se envía directamente a la consola IP que introduce una conexión local no cifrada. Utilice una red de confianza. Ningún servidor desarrollador lo recibe.", "Les données de Walker incluent les informations du formateur, Pokémon et les totaux d'étapes. Il est envoyé directement à l'IP de la console que vous entrez sur une connexion locale non chiffrée. Utilisez un réseau de confiance. Aucun serveur développeur ne le reçoit.", "Walker-Daten beinhalten Trainerinformationen, Pokémon und Schrittsummen. Sie werden direkt an die Konsolen-IP gesendet, die Sie über eine unverschlüsselte lokale Verbindung eingeben. Verwenden Sie ein vertrauenswürdiges Netzwerk. Kein Entwicklerserver erhält sie.", "I dati di Walker includono informazioni sui formatori, Pokémon e i totali delle fasi. Viene inviato direttamente alla console IP che si immette su una connessione locale non crittografata.", "ウォーカーデータには、トレーナー情報、ポケモン、ステップ合計が含まれます。 暗号化されていないローカル接続を介して入力したコンソールIPに直接送信されます。 信頼できるネットワークを使用してください。 開発者サーバーはそれを受け取ります。", "워커 데이터에는 트레이너 정보, Pokémon, Step totals가 포함되어 있습니다. 로컬 연결을 암호화하지 않는 콘솔 IP에 직접 전송됩니다. 신뢰할 수있는 네트워크를 사용하십시오. 개발자 서버가 수신되지 않습니다."],
    "Walker profiles": ["Perfiles de Walker", "Profils de Walker", "Walkerprofile", "Profili Walker", "ウォーカープロファイル", "Walker 프로필"],
    "Walker profiles · {0}": ["Perfiles de Walker · {0}", "Profils de marcheurs · {0}", "Walkerprofile · {0}", "Profili Walker · {0}", "ウォーカープロファイル・ {0}", "워커 프로파일 · {0}"],
    "Walker {0}": ["Walker {0}", "Marcheur {0}", "Walker {0}", "Walker. {0}", "ウォーカー {0}", "채용 정보 {0}"],
    "Walking": ["Pasos", "Marche", "Gehen", "Camminata", "歩数", "걷기"],
    "Walking paused": ["Pausa para caminar", "Arrêt de marche", "Walking pausiert", "Camminare in pausa", "ウォーキングパユース", "걷기 paused"],
    "When you choose Receive Pokémon or Return Pokémon, the app sends data directly to the DS or 3DS console address you entered. Transfers use HTTP on your local Wi-Fi network and are not encrypted. Use a private network you trust. No developer server receives the data.": ["Cuando elija Recibir Pokémon o Regresar Pokémon, la aplicación envía datos directamente a la dirección de consola DS o 3DS que ingresó. Las transferencias utilizan HTTP en su local Wi-Fi red y no están cifrados. Utilice una red privada en la que usted confía. Ningún servidor desarrollador recibe los datos.", "Lorsque vous choisissez Recevoir Pokémon ou Retourner Pokémon, l'application envoie les données directement à l'adresse de la console DS ou 3DS que vous avez saisie. Wi-Fi et ne sont pas cryptés. Utilisez un réseau privé que vous avez confiance. Aucun serveur développeur ne reçoit les données.", "Wenn Sie Pokémon empfangen oder Pokémon zurückgeben, sendet die App Daten direkt an die von Ihnen eingegebene DS- oder 3DS-Konsolenadresse. Wi-Fi Netzwerk und nicht verschlüsselt. Verwenden Sie ein privates Netzwerk, dem Sie vertrauen. Kein Entwicklerserver erhält die Daten.", "Quando si sceglie di ricevere Pokémon o Pokémon di ritorno, l'applicazione invia i dati direttamente all'indirizzo di console DS o 3DS inserito. Wi-Fi rete e non sono crittografati. Utilizzare una rete privata di cui ti fidi. Nessun server sviluppatore riceve i dati.", "「Receive Pokémon」または「Return Pokémon」を選択すると、入力した「DS」または「3DS」のコンソールアドレスに直接データが送信されます。 転送は、ローカルでHTTPを使用します。 Wi-Fi ネットワークは暗号化されていません。 信頼するプライベートネットワークを使用してください。 開発者サーバーはデータを受信しません。", "Pokémon 또는 Return Pokémon을 선택하면 앱이 DS 또는 3DS 콘솔 주소로 직접 데이터를 전송합니다. 로컬에서 HTTP를 사용합니다. Wi-Fi 네트워크는 암호화되지 않습니다. 신뢰할 수있는 개인 네트워크를 사용하십시오. 개발자 서버가 데이터를 수신하지 않습니다."],
    "Wi-Fi sync": ["Wi-Fi sincronización", "Wi-Fi synchronisation", "Wi-Fi Sync", "Wi-Fi sincronizzazione", "Wi-Fi 同期", "Wi-Fi sync를"],
    "You can export or delete recovery copies, delete active Pokémon, remove saved console addresses, and revoke permissions in your phone's settings. Uninstalling or clearing app data removes private profiles and recovery copies; files you exported or kept on a console remain separate. Return or export a Pokémon before clearing app data.": ["Puede exportar o eliminar copias de recuperación, eliminar Pokémon activo, eliminar direcciones de consola guardadas y revocar permisos en los ajustes de su teléfono. Desinstalar o limpiar los datos de la aplicación elimina los perfiles privados y copias de recuperación; los archivos que exportó o mantuvo en una consola permanecen separados.", "Vous pouvez exporter ou supprimer des copies de récupération, supprimer Pokémon actif, supprimer les adresses de console sauvegardées et révoquer les autorisations dans les paramètres de votre téléphone. Désinstaller ou effacer des données de l'application supprime les profils privés et les copies de récupération; les fichiers que vous avez exportés ou conservés sur une console restent séparés. Retourner ou exporter un Pokémon avant de supprimer des données de l'application.", "Sie können Wiederherstellungskopien exportieren oder löschen, aktive Pokémon löschen, gespeicherte Konsolenadressen entfernen und Berechtigungen in den Einstellungen Ihres Telefons widerrufen. Deinstallieren oder Löschen von App-Daten entfernt private Profile und Wiederherstellungskopien; Dateien, die Sie exportiert oder auf einer Konsole aufbewahrt haben, bleiben getrennt. Geben Sie ein Pokémon zurück oder exportieren Sie es, bevor Sie App-Daten löschen.", "È possibile esportare o eliminare copie di recupero, eliminare Pokémon attivo, rimuovere gli indirizzi di console salvati e revocare le autorizzazioni nelle impostazioni del telefono.", "回復コピーをエクスポートまたは削除したり、アクティブなポケモンを削除したり、保存されたコンソールアドレスを削除したり、携帯電話の設定で権限を破棄したりすることができます。アプリデータのアンインストールや消去は、プライベートプロファイルと回復コピーを削除します。エクスポートまたはコンソールに保存されたファイルは別々に残ります。アプリデータを消去する前に、ポケモンを返すか、またはエクスポートします。", "당신은 복구 사본을 내보내거나 삭제할 수 있습니다, 활성 Pokémon을 삭제, 저장된 콘솔 주소를 제거, 휴대 전화의 설정에서 권한이 취소. 제거 또는 삭제 앱 데이터는 개인 프로필 및 복구 복사를 제거; 당신이 내보낼 파일 또는 콘솔에 보관은 별도 남아. 앱 데이터를 정리하기 전에 포켓몬을 반환 또는 내보내기."],
    "You won. Choose a slot for your item reward.": ["Ganaste. Elige una ranura para tu premio de artículo.", "Vous avez gagné. Choisissez une fente pour votre récompense d'article.", "Sie haben gewonnen. Wählen Sie einen Slot für Ihre Artikelbelohnung.", "Hai vinto. Scegli una slot per la ricompensa del tuo prodotto.", "勝ちました。アイテム報酬のスロットを選択します。", "당신은 이겼습니다. 당신의 품목 보상을 위한 구멍을 선택하십시오."],
    "You won. Your item reward is saved.": ["Ganaste, tu recompensa es salvada.", "Vous avez gagné, votre récompense est sauvée.", "Du hast gewonnen. Deine Item-Belohnung wird gerettet.", "Hai vinto, la ricompensa dell'oggetto e' salvata.", "獲得したアイテムが保存されます。", "귀하는 보상합니다. 상품 보상은 저장됩니다."],
    "Your pack": ["Tu mochila", "Votre sac", "Dein Beutel", "La tua borsa", "バッグ", "가방"],
    "Your pack is full. Replace an item or leave the reward.": ["Su paquete está lleno. Reemplazar un artículo o dejar la recompensa.", "Votre paquet est plein. Remplacez un article ou laissez la récompense.", "Deine Packung ist voll. Ersetze einen Gegenstand oder lass die Belohnung.", "Sostituisci un articolo o lascia la ricompensa.", "あなたのパックはいっぱいです。アイテムを交換するか、報酬を残します。", "팩이 가득합니다. 아이템을 교체하거나 보상을 남길 수 있습니다."],
    "for build instructions and complete notices.": ["para construir instrucciones y avisos completos.", "pour les instructions de construction et les avis complets.", "für Bauanweisungen und vollständige Hinweise.", "per istruzioni di costruzione e comunicazioni complete.", "指示を造り、通知を完了するため。", "건설 지침 및 전체 공지 사항."],
    "iPhone Pokewalker": ["iPhone Pokewalker", "iPhone Pokewalker", "iPhone Pokewalker", "iPhone Pokewalker", "iPhoneアプリ Pokewalker", "아이폰 OS Pokewalker"],
    "iPhone pedometer": ["Podómetro del iPhone", "Podomètre de l’iPhone", "iPhone-Schrittzähler", "Contapassi iPhone", "iPhoneの歩数計", "iPhone 만보기"],
    "lumirth/pw reconstruction": ["reconstrucción lumirth/pw", "reconstruction lumirth/pw", "lumirth/pw-Rekonstruktion", "ricostruzione lumirth/pw", "lumirth/pw 再建", "lumirth/pw 재건축"],
    "mamba2410 and contributors": ["mamba2410 y contribuyentes", "mamba2410 et contributeurs", "mamba2410 und Mitwirkende", "mamba2410 e collaboratori", "mamba2410とコントリビューター", "mamba2410 및 기여자"],
    "or visit the": ["o visitar el", "ou visiter les", "oder besuchen Sie die", "o visitare il", "または訪問して下さい", "또는 방문"],
    "source repository": ["repositorio de fuentes", "dépôt source", "Source Repository", "repository sorgente", "ソースリポジトリ", "소스 저장소"],
]
