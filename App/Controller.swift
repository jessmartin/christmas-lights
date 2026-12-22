import AppKit
import QuartzCore

final class Overlay: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
final class Controller: NSObject, NSApplicationDelegate {
    let store: WorkshopStore
    private(set) var snapshot: Snapshot
    var look: Look { snapshot.look }
    var stages = [HolidayStage]()
    var panels = [Overlay]()
    var views: [Lights] { stages.map(\.lights) }
    var snowViews: [SnowCanvas] { stages.map(\.snow) }
    var snowSettings: SnowSettings { look.snow }
    var snowToolRows = [NSButton]()
    private var dynamicWeather = UserDefaults.standard.object(forKey:"dynamicWeather") as? Bool ?? true
    private var blizzardStart:Double?
    private var sunStart:Double?
    private var crashRequested=false
    private var preview=EventPreview()
    private var toolShift=ToolShift()
    private var nextBreakdown=Double.random(in:2700...4500)
    private var nextEncounter=Double.random(in:900...1800)
    private var nextFox=Double.random(in:10...25)
    private var nextVisitor=Double.random(in:2700...5400)
    private var plowCooldown=0.0
    private var nextCrash=Double.random(in:1800...3600)
    var snowEnabled: Bool { look.flag("snowfall") }
    var theme: LightsTheme { look.theme }
    var themeRows = [NSButton]()
    var shapeRows = [NSButton]()
    private var lastWindPointer: CGPoint?
    var lastSnowPointer: CGPoint?
    var postcard: Overlay?
    var postcardTimer: Timer?
    var album: AlbumWindow?
    var workshop: WorkshopWindow?
    var lastRead = 0.0
    var warning = NSTextField(labelWithString:"")
    var testMode = false
    var item: NSStatusItem?
    var tick: Timer?
    let preferences = NSPopover()
    var preferencePages = [NSView]()
    var eventCategoryPages=[NSView]()
    var eventRows=[NSButton]()
    var powerMenuRow: NSButton?
    var launchScreenSaver: (URL, @escaping (Error?) -> Void) -> Void = { url, completion in
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            completion(error)
        }
    }
    static let screenSaverEngine = URL(fileURLWithPath:
        "/System/Library/CoreServices/ScreenSaverEngine.app", isDirectory: true)
    var power: StrandPower
    var steady: Bool { look.flag("steady") }
    var lastTick = ProcessInfo.processInfo.systemUptime
    var previousPointer: CGPoint?
    var size: CGFloat { look.number("bulbSize") }
    var shape: BulbShape { look.shape }
    var edgeMask: Int { look.int("lightsEdgeMask") }
    var speed: Double { look.number("twinkleSpeed") }
    var intensity: Double { look.number("twinkleIntensity") }
    var labels = [Int:NSTextField]()
    var eraserEnabled: Bool { look.flag("eraserEnabled") }
    var eraserDelay: Double { look.number("eraserDelay") }
    var eraserRadius: Double { look.number("eraserRadius") }

    init(store:WorkshopStore = WorkshopStore(), testing:Bool = false) {
        self.store = store
        self.testMode = testing
        self.sound = CracklingFire(offline:testing)
        let initial = try? store.read()
        snapshot = initial ?? Snapshot(look:Look(),revision:"invalid",exists:false)
        power = StrandPower(on:snapshot.look.flag("lightsPowered"))
        super.init()
        if initial == nil { warning.stringValue = "Check settings.json in the workshop." }
    }
    func addSlider(to container:NSView, x:CGFloat, width:CGFloat, y:CGFloat, tag:Int, label:String,
                   range:ClosedRange<Double>, value:Double, display:String) {
        let field = NSTextField(labelWithString:display)
        field.font = .systemFont(ofSize:12)
        field.frame = NSRect(x:x,y:y+22,width:width,height:17)
        container.addSubview(field)
        labels[tag] = field
        let slider = NSSlider(value:value,minValue:range.lowerBound,maxValue:range.upperBound,
                              target:self,action:#selector(changeSlider(_:)))
        slider.tag = tag
        slider.frame = NSRect(x:x,y:y+2,width:width,height:20)
        slider.isContinuous = false
        slider.setAccessibilityLabel(label)
        container.addSubview(slider)
    }
    private func prefLabel(_ label:String, frame:NSRect, weight:NSFont.Weight = .regular, size:CGFloat = 13,
                           color:NSColor = .labelColor, into view:NSView) {
        let field = NSTextField(labelWithString:label)
        field.font = .systemFont(ofSize:size,weight:weight)
        field.textColor = color
        field.frame = frame
        view.addSubview(field)
    }
    private func icon(_ name:String, _ label:String) -> NSImage? {
        NSImage(systemSymbolName:name,accessibilityDescription:label)?
            .withSymbolConfiguration(.init(pointSize:13,weight:.semibold))
    }
    @discardableResult private func prefButton(_ label:String, _ symbol:String, _ action:Selector,
                    _ frame:NSRect, into view:NSView, selected:Bool? = nil) -> NSButton {
        let row = NSButton(title:label,target:self,action:action)
        if let on = selected { row.setButtonType(.pushOnPushOff); row.state = on ? .on : .off }
        row.image = icon(symbol,label)
        row.imagePosition = .imageLeading
        row.imageHugsTitle = true
        row.bezelStyle = .rounded
        row.controlSize = .regular
        row.font = .systemFont(ofSize:12)
        row.frame = frame
        if label.isEmpty { row.imagePosition = .imageOnly }
        else if row.fittingSize.width > frame.width { row.imagePosition = .noImage }
        row.setAccessibilityLabel(label)
        view.addSubview(row)
        return row
    }
    private func prefCheck(_ label:String, on:Bool, at rect:NSRect, action:Selector, into view:NSView) {
        let button = NSButton(checkboxWithTitle:label,target:self,action:action)
        button.state = on ? .on : .off
        button.frame = rect
        view.addSubview(button)
    }
    private func section(_ label:String, _ symbol:String, at y:CGFloat, into parent:NSView) {
        let picture = NSImageView(frame:NSRect(x:0,y:y,width:18,height:18))
        picture.image = icon(symbol,label)
        picture.contentTintColor = .controlAccentColor
        parent.addSubview(picture)
        prefLabel(label,frame:NSRect(x:26,y:y,width:362,height:18),weight:.semibold,into:parent)
    }
    private func line(at y:CGFloat, into view:NSView) {
        let rule = NSBox(frame:NSRect(x:0,y:y,width:view.bounds.width,height:1))
        rule.boxType = .separator; view.addSubview(rule)
    }
    func buildPreferencesForTest() { buildPreferences() }
    private func buildPreferences() {
        shapeRows.removeAll()
        themeRows.removeAll()
        snowToolRows.removeAll()
        eventRows.removeAll();eventCategoryPages.removeAll()
        labels.removeAll()
        let controller = NSViewController()
        let shell = NSView(frame:NSRect(x:0,y:0,width:428,height:501))
        controller.view = shell
        prefLabel("Christmas Lights",frame:NSRect(x:20,y:463,width:174,height:28),weight:.semibold,size:18,into:shell)
        prefButton("Album","book",#selector(openAlbum(_:)),NSRect(x:189,y:465,width:76,height:27),into:shell)
        prefButton("Workshop","hammer",#selector(openWorkshop(_:)),NSRect(x:266,y:465,width:105,height:27),into:shell)
        let close = prefButton("","xmark",#selector(closePreferences(_:)),NSRect(x:374,y:467,width:34,height:24),into:shell)
        close.setAccessibilityLabel("Close preferences"); close.toolTip = "Close preferences"
        let titles=["Lights","Snow","Pointer","Events"]
        let tabs = NSSegmentedControl(labels:titles,trackingMode:.selectOne,target:self,action:#selector(showPreferencePage(_:)))
        tabs.frame = NSRect(x:20,y:428,width:388,height:28)
        for (i,symbol) in ["lightbulb","snowflake","cursorarrow","bolt.fill"].enumerated() {
            tabs.setImage(icon(symbol,titles[i]),forSegment:i)
            tabs.setWidth(96,forSegment:i)
        }
        tabs.selectedSegment = 0
        shell.addSubview(tabs)
        let lights = NSView(frame:NSRect(x:20,y:53,width:388,height:362))
        let snow = NSView(frame:lights.frame)
        let pointer = NSView(frame:lights.frame)
        let events=NSView(frame:lights.frame)
        preferencePages = [lights,snow,pointer,events]
        for (i,page) in preferencePages.enumerated() {
            page.isHidden = i != 0
            shell.addSubview(page)
        }

        section("Bulbs","lightbulb",at:334,into:lights)
        for (i,shape) in BulbShape.allCases.enumerated() {
            let symbol = ["lightbulb","drop","circle"][i]
            let row = prefButton(shape.rawValue,symbol,#selector(changeShape(_:)),
                       NSRect(x:i*131,y:295,width:126,height:27),into:lights,selected:shape == self.shape)
            row.font = .systemFont(ofSize:11)
            row.imagePosition = .noImage
            shapeRows.append(row)
        }
        addSlider(to:lights,x:0,width:185,y:250,tag:0,label:"Bulb size",range:0.65...1.85,value:Double(size),display:"Bulb size: \(Int((size*100).rounded()))%")
        addSlider(to:lights,x:202,width:186,y:250,tag:5,label:"Brightness",range:0...1.8,value:look.number("bulbBrightness"),display:"Brightness")
        line(at:242,into:lights)
        section("Theme & edges","rectangle",at:218,into:lights)
        for (i,choice) in LightsTheme.allCases.enumerated() {
            let row = prefButton(choice.rawValue,i == 0 ? "gift" : "leaf",#selector(selectTheme(_:)),
                       NSRect(x:i*197,y:180,width:191,height:28),into:lights,selected:choice == theme)
            themeRows.append(row)
        }
        for (i,edge) in ScreenEdge.menuOrder.enumerated() {
            let row = prefButton(edge.title,["arrow.up","arrow.left","arrow.down","arrow.right"][i],#selector(toggleEdge(_:)),
                       NSRect(x:i*99,y:143,width:92,height:27),into:lights,selected:edge.isEnabled(in:edgeMask))
            row.tag = edge.rawValue
            row.setAccessibilityLabel("\(edge.title) edge")
        }
        line(at:132,into:lights)
        section("Twinkle","sparkles",at:105,into:lights)
        prefCheck("Keep lights steady",on:steady,at:NSRect(x:210,y:104,width:175,height:21),action:#selector(toggleSteady(_:)),into:lights)
        addSlider(to:lights,x:0,width:187,y:50,tag:1,label:"Twinkle speed",range:0.25...2.5,value:speed,display:String(format:"Twinkle speed: %.2f×",speed))
        addSlider(to:lights,x:202,width:186,y:50,tag:2,label:"Twinkle intensity",range:0...1,value:intensity,display:"Twinkle intensity: \(Int((intensity*100).rounded()))%")

        section("Snowfall","snowflake",at:334,into:snow)
        prefCheck("Enable snowfall",on:snowEnabled,at:NSRect(x:226,y:332,width:160,height:22),action:#selector(toggleSnow(_:)),into:snow)
        for (i,row) in SnowSettings.sliders.enumerated() where i < 5 {
            addSlider(to:snow,x:CGFloat((i%2)*202),width:186,y:CGFloat(284-(i/2)*41),tag:i+30,label:row.0,range:row.2,
                      value:snowSettings.values[i],display:snowSettings.caption(i))
        }
        prefCheck("Dynamic weather",on:dynamicWeather,at:NSRect(x:202,y:207,width:186,height:24),
                  action:#selector(toggleWeather(_:)),into:snow)
        line(at:190,into:snow)
        section("Snow tools","wand.and.stars",at:165,into:snow)
        for (i,tool) in SnowTool.allCases.enumerated() {
            let symbols = ["nosign","tray.and.arrow.up","wind","paintbrush","sun.max","cloud.snow","arrow.right.to.line","flame.fill"]
            let row = prefButton(tool.rawValue,symbols[i],#selector(selectSnowTool(_:)),
                       NSRect(x:(i%4)*98,y:130-(i/4)*34,width:94,height:26),into:snow,selected:tool == snowSettings.tool)
            row.font = .systemFont(ofSize:11)
            if row.fittingSize.width > row.frame.width { row.imagePosition = .noImage }
            snowToolRows.append(row)
        }
        prefButton("Clear drifts","trash",#selector(clearSnow(_:)),NSRect(x:278,y:160,width:110,height:26),into:snow)
        let t = SnowSettings.sliders[5]
        addSlider(to:snow,x:0,width:186,y:47,tag:35,label:t.0,range:t.2,value:snowSettings.values[5],display:snowSettings.caption(5))
        prefCheck("Hold Shift to use tool",on:snowSettings.holdShift,at:NSRect(x:199,y:48,width:188,height:24),action:#selector(toggleSnowShift(_:)),into:snow)
        prefLabel("Open Events to trigger a blizzard or a train crash.",frame:NSRect(x:0,y:9,width:388,height:21),
                  size:12,color:.secondaryLabelColor,into:snow)

        section("Living desktop events","sparkles",at:340,into:events)
        let eventTabs=NSSegmentedControl(labels:["Railway","Weather","Rare"],trackingMode:.selectOne,
                                         target:self,action:#selector(showEventCategory(_:)))
        eventTabs.frame=NSRect(x:0,y:303,width:388,height:27);eventTabs.selectedSegment=0;events.addSubview(eventTabs)
        let groups:[[DesktopEvent]]=[
            [.train,.passengers,.story,.breakdown,.conductor,.crash,.repairs,.deer,.plow,.fallenTree,.robbers,.goldTrain],
            [.blizzard,.sunshine,.gust,.lightning,.avalanche,.trees,.globes,.fox,.snowmen,.elves,.snowball],
            [.santa,.star,.aurora,.fire,.santaCrash,.yeti,.ufo,.penguin]
        ]
        for (pageIndex,group) in groups.enumerated() {
            let page=NSView(frame:NSRect(x:0,y:32,width:388,height:262));page.isHidden=pageIndex != 0;events.addSubview(page);eventCategoryPages.append(page)
            for (index,event) in group.enumerated() {
                let (title,symbol)=event.label
                let button=prefButton(title,symbol,#selector(triggerEvent(_:)),
                    NSRect(x:CGFloat(index%2)*199,y:226-CGFloat(index/2)*36,width:189,height:28),into:page)
                button.tag=event.rawValue;button.isEnabled=power.on && event.available(look);eventRows.append(button)
            }
        }
        prefLabel("Dimmed events need their scene enabled in Workshop.",
                  frame:NSRect(x:0,y:9,width:388,height:22),size:12,color:.secondaryLabelColor,into:events)

        section("Push the light cord","cursorarrow.rays",at:332,into:pointer)
        prefCheck("Move lights out of the way with the pointer",on:eraserEnabled,
                  at:NSRect(x:0,y:291,width:388,height:26),action:#selector(toggleEraser(_:)),into:pointer)
        prefLabel("The strand slides aside and springs back after the delay.",
                  frame:NSRect(x:0,y:260,width:388,height:20),size:12,color:.secondaryLabelColor,into:pointer)
        addSlider(to:pointer,x:0,width:186,y:196,tag:3,label:"Cord push size",range:24...200,value:eraserRadius,display:"Cord push size: \(Int(eraserRadius.rounded())) pt")
        addSlider(to:pointer,x:202,width:186,y:196,tag:4,label:"Cord return delay",range:0...10,value:eraserDelay,
                  display:String(format:"Cord return delay: %.1f s",eraserDelay))

        line(at:180,into:pointer)
        section("Workshop","hammer",at:151,into:pointer)
        prefLabel("Preview a pack or tune every setting in a live snow globe.",frame:NSRect(x:0,y:119,width:388,height:21),size:12,color:.secondaryLabelColor,into:pointer)
        prefButton("Open workshop","sparkles",#selector(openWorkshop(_:)),NSRect(x:0,y:76,width:187,height:30),into:pointer)
        prefButton("Undo last edit","arrow.uturn.backward",#selector(undoEdit(_:)),NSRect(x:200,y:76,width:188,height:30),into:pointer)
        warning.frame = NSRect(x:0,y:9,width:388,height:54)
        warning.maximumNumberOfLines = 3
        warning.lineBreakMode = .byWordWrapping
        warning.textColor = .systemOrange
        warning.font = .systemFont(ofSize:11)
        pointer.addSubview(warning)
        let footer = NSView(frame:NSRect(x:20,y:8,width:388,height:43)); shell.addSubview(footer)
        line(at:42,into:footer)
        powerMenuRow = prefButton("Lights On","power",#selector(toggleLights(_:)),NSRect(x:0,y:6,width:142,height:28),into:footer)
        let saver = prefButton("Start Screen Saver","play.rectangle",#selector(startScreenSaver(_:)),
                               NSRect(x:145,y:6,width:165,height:28),into:footer)
        saver.toolTip = "Starts the screen saver selected in System Settings"
        prefButton("Quit","xmark.circle",#selector(quit(_:)),NSRect(x:315,y:6,width:73,height:28),into:footer)
        preferences.behavior = .transient
        preferences.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        preferences.contentSize = shell.bounds.size
        preferences.contentViewController = controller
        syncControls()
    }
    @objc private func showPreferencePage(_ sender:NSSegmentedControl) {
        for (i,page) in preferencePages.enumerated() { page.isHidden = i != sender.selectedSegment }
    }
    @objc private func showEventCategory(_ sender:NSSegmentedControl) {
        for (index,page) in eventCategoryPages.enumerated() { page.isHidden=index != sender.selectedSegment }
    }
    @objc private func closePreferences(_ sender:Any?) { preferences.performClose(sender) }
    @objc private func startScreenSaver(_ sender: NSButton) {
        preferences.performClose(sender)
        launchScreenSaver(Self.screenSaverEngine) { error in
            guard let error = error else { return }
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Couldn’t start the screen saver"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    private let sliderKeys: [Int:String] = [
        0:"bulbSize",1:"twinkleSpeed",2:"twinkleIntensity",3:"eraserRadius",4:"eraserDelay",5:"bulbBrightness",
        30:"snowDensity",31:"snowFallSpeed",32:"snowFlakeSize",33:"snowWind",34:"snowDriftDepth",35:"snowToolSize"
    ]
    func syncControls() {
        let snow = snowSettings
        for page in preferencePages {
            for view in page.subviews {
                if let slider = view as? NSSlider, let key = sliderKeys[slider.tag] {
                    let value = look.number(key)
                    slider.doubleValue = value
                    let caption: String
                    switch slider.tag {
                    case 0,2,5: caption = "\(Catalog.byKey[key]!.label): \(Int(round(value*100)))%"
                    case 1: caption = String(format:"Twinkle speed: %.2f×",value)
                    case 3: caption = "Cord push size: \(Int(round(value))) pt"
                    case 4: caption = String(format:"Cord return delay: %.1f s",value)
                    default: caption = snow.caption(slider.tag-30)
                    }
                    labels[slider.tag]?.stringValue = caption
                }
                guard let button = view as? NSButton else { continue }
                let checked: Bool
                switch button.action {
                case #selector(selectTheme(_:)): checked = button.title == theme.rawValue
                case #selector(changeShape(_:)): checked = button.title == shape.rawValue && (look.values["bulbPath"] as? [Any])?.isEmpty == true
                case #selector(toggleEdge(_:)): checked = (edgeMask & (1 << button.tag)) != 0
                case #selector(toggleSteady(_:)): checked = steady
                case #selector(toggleWeather(_:)): checked = dynamicWeather
                case #selector(triggerEvent(_:)):
                    button.isEnabled=power.on && DesktopEvent(rawValue:button.tag)?.available(look)==true
                    continue
                case #selector(toggleSnow(_:)): checked = snowEnabled
                case #selector(selectSnowTool(_:)): checked = button.title == snow.tool.rawValue
                case #selector(toggleSnowShift(_:)): checked = snow.holdShift
                case #selector(toggleEraser(_:)): checked = eraserEnabled
                default: continue
                }
                button.state = checked ? .on : .off
            }
        }
        for button in eventRows { button.isEnabled=power.on && DesktopEvent(rawValue:button.tag)?.available(look)==true }
        refreshPowerControl()
    }
    private func syncSound() {
        if sound.active || look.flag("fireSound") || sound.lastError != nil {
            let heat = stages.compactMap { $0.hearth.fire?.boost }.max() ?? 0
            sound.sync(look,powered:power.on,stir:heat)
            if let problem = sound.lastError { warning.stringValue = problem }
        }
    }
    func consume(_ state:Snapshot) {
        let wasStowed = power.stowed
        let old = look
        snapshot = state
        warning.stringValue = ""
        power.on = look.flag("lightsPowered")
        for (panel, stage) in zip(panels,stages) {
            stage.apply(look,animated:!wasStowed)
            stage.fadeScenery(1-power.slide)
            if !eraserEnabled { stage.lights.resetEraser() }
            if wasStowed && power.on && !testMode { panel.orderFrontRegardless() }
            if old.number("snowDriftDepth") > 0 && look.number("snowDriftDepth") == 0 { stage.snow.clearSnow() }
        }
        if !testMode && !old.flag("railway") && look.flag("railway") { updateDock(NSScreen.screens) }
        syncSound()
        if !look.flag("showCards") { dismissPostcard(nil) }
        previousPointer = nil
        lastSnowPointer = nil
        syncControls()
        workshop?.observe(state)
    }
    func reload() {
        do {
            let state = try store.read()
            if state.revision != snapshot.revision { consume(state) }
            warning.stringValue = ""
        } catch {
            warning.stringValue = "Keeping your last good settings. \(error)"
            workshop?.message(warning.stringValue,error:true)
        }
    }
    @discardableResult func edit(_ patch:Object) -> Bool {
        do { consume(try store.save(patch,expected:snapshot.revision)); return true }
        catch {
            reload()
            syncControls()
            warning.stringValue = "Couldn’t apply edit. \(error)"
            return false
        }
    }
    @objc func undoEdit(_ sender: Any?) {
        do { consume(try store.undo(expected:snapshot.revision)) }
        catch { warning.stringValue = String(describing:error) }
    }

    let sound: CracklingFire
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength:62)
        item?.button?.imagePosition = .imageOnly
        item?.button?.target = self
        item?.button?.action = #selector(pressStatusItem(_:))
        item?.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        buildPreferences()
        NotificationCenter.default.addObserver(self, selector:#selector(rebuild), name:NSApplication.didChangeScreenParametersNotification, object:nil)
        for event in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(dockChanged),name:event,object:nil)
        }
        rebuild()
        DispatchQueue.main.async { [weak self] in self?.showPostcard() }
        let timer = Timer(timeInterval:1.0/60.0,repeats:true) { [weak self] _ in
            guard let self else { return }
            let now=ProcessInfo.processInfo.systemUptime
            let shift=self.toolShift.active(now:now,held:NSEvent.modifierFlags.contains(.shift),
                keyboardIdle:CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.keyDown))
            self.tickDesktop(now:now,cursor:NSEvent.mouseLocation,shift:shift)
        }
        tick = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    func tickDesktop(now:Double, cursor:CGPoint, shift:Bool) {
        let interval = now-lastTick
        let elapsed = min(0.065,max(0,interval))
        lastTick = now
        if now-lastRead >= 0.7 {
            lastRead = now
            reload()
        }
        syncSound()
        let wasStowed = power.stowed
        let changedPower = power.step(elapsed)
        if power.stowed {
            previousPointer = nil; lastSnowPointer = nil; lastWindPointer = nil
            if !wasStowed {
                panels.forEach { $0.orderOut(nil) }
                for view in views {
                    view.resetEraser()
                    view.setEdges(edgeMask,animated:false)
                    view.switchSlide = 1
                    view.electricity = 0
                }
            }
            return
        }
        let snowSettings=stages.first?.snowSettings ?? look.snow
        preview.step(elapsed,stages:stages)
        let weatherTime=Date.timeIntervalSinceReferenceDate
        let front=DesktopWeather(snowSettings,time:weatherTime,automatic:dynamicWeather,manualStart:blizzardStart,sunStart:sunStart)
        if power.on && snowEnabled {
            if !stages.contains(where:{ $0.world.hasFox }) {
                nextFox-=elapsed
                if nextFox<=0 {
                    stages.randomElement()?.world.visitFox()
                    nextFox=Double.random(in:30...60)
                }
            }
            nextVisitor-=elapsed
            if nextVisitor<=0 {
                if Bool.random() { stages.randomElement()?.world.trigger(.santaCrash) }
                nextVisitor=Double.random(in:3600...7200)
            }
        }
        if power.on && look.flag("railway") {
            nextEncounter-=elapsed
            plowCooldown-=elapsed
            if stages.allSatisfy({ $0.rail.availableForEncounter }) {
                if snowEnabled && front.snow.storm>0.85 && plowCooldown<=0 {
                    for s in stages { s.rail.trigger(.plow) }
                    plowCooldown=900
                } else if nextEncounter<=0 && stages.first?.rail.readyForCrash==true {
                    let roll=Double.random(in:0...1)
                    var event:DesktopEvent?
                    if roll<0.05 { event = .goldTrain }
                    else if roll<0.15 { event = .robbers }
                    else if roll<0.52 { event = .fallenTree }
                    if let event { for s in stages { s.rail.trigger(event) } }
                    nextEncounter=Double.random(in:900...1800)
                }
            }
            nextCrash-=elapsed
            nextBreakdown-=elapsed
            if crashRequested || (nextCrash<=0 && stages.first?.rail.readyForCrash == true) {
                derail()
            } else if nextBreakdown<=0 && nextCrash>60 && !stages.isEmpty && stages.allSatisfy({ $0.rail.canBreakDown }) {
                for stage in stages { stage.rail.breakDown() }
                nextBreakdown=Double.random(in:2700...4500)
            }
        }
        let toolActive = power.on && snowEnabled && (!snowSettings.holdShift || shift) && snowSettings.tool != .off
        let pointer = eraserEnabled && power.on && power.retraction == 0 && power.warmth == 1 ? cursor : nil
        // Both copies of a spanning railway need the cursor height on its actual display.
        var heating=false
        var wagonJet:(FlameJet,CGRect)?
        // Snapshot obstructions before either display advances or removes a snowman.
        for stage in stages { stage.rail.snowmen.removeAll(keepingCapacity:true) }
        for source in stages {
            source.world.forEachSnowman { x in
                for stage in stages where stage.rail.segments==source.rail.segments {
                    stage.rail.snowmen.append(x-source.rail.frame.minX)
                }
            }
        }
        let cursorPanel=panels.first { $0.frame.contains(cursor) }
        for (panel,stage) in zip(panels,stages) {
            let frame = panel.frame
            stage.rail.trackPointer=nil
            if power.on,let host=cursorPanel,host.frame.maxY>frame.minY,host.frame.minY<frame.maxY {
                stage.rail.trackPointer=CGPoint(x:cursor.x-frame.minX-stage.rail.frame.minX,
                                                y:cursor.y-host.frame.minY)
            }
            func local(_ p:CGPoint) -> CGPoint { CGPoint(x:p.x-frame.minX,y:p.y-frame.minY) }
            let overFire = frame.contains(cursor) && stage.hearth.containsFire(local(cursor))
            let active = overFire ? power.on && shift : toolActive
            let touch = active && frame.contains(cursor) ? local(cursor) : nil
            let start = lastSnowPointer.flatMap { frame.contains($0) ? local($0) : nil }
            let view = stage.lights
            let changedEdge = view.stepEdges(elapsed)
            let erasing = pointer.map { view.updateEraser(global:$0,previous:previousPointer,frame:frame,now:now) } ?? false
            if changedPower {
                view.switchSlide = power.slide
                view.electricity = power.warmth
                stage.fadeScenery(1-power.slide)
            }
            if snowEnabled {
                let offset=front.frontDelay(x:stage.rail.frame.minX,width:stage.rail.bounds.width,screen:frame.width)
                var localWeather=offset==0 ? front:DesktopWeather(snowSettings,time:weatherTime-offset,automatic:dynamicWeather,manualStart:blizzardStart,sunStart:sunStart)
                if preview.gust>0 { localWeather.snow.values[3]+=220*sin(preview.gust*Double.pi/6) }
                if power.on, let previous=lastWindPointer {
                    localWeather.snow.cursorGust=CursorGust(from:local(previous),to:local(cursor),elapsed:interval)
                }
                stage.weather=localWeather
                if stage.rail.hasStations {
                    stage.forecast.update(snowSettings,time:weatherTime-offset,automatic:dynamicWeather,manualStart:blizzardStart,sunStart:sunStart)
                    stage.rail.forecastImage=stage.forecast.image
                }
            } else { stage.weather=nil;stage.rail.forecastImage=nil }
            stage.globes.track(power.on && panel === cursorPanel ? local(cursor):nil,now:now)
            stage.world.observe(pointer:power.on && !toolActive && panel === cursorPanel ? local(cursor):nil)
            stage.frame(elapsed,pointer:touch,prior:start)
            if let position=stage.rail.plowPosition {
                stage.snow.plow(at:position+stage.rail.frame.minX,direction:stage.rail.plowDirection)
            }
            if let touch,toolActive,!overFire,snowSettings.tool == .flamethrower {
                let jet=FlameJet(origin:touch,radius:snowSettings.values[5])
                heating=stage.rail.hitByFlame(jet,within:stage.bounds)
                let x = -stage.rail.frame.minX
                wagonJet=(FlameJet(origin:CGPoint(x:touch.x+x,y:touch.y),radius:jet.radius),
                          stage.bounds.offsetBy(dx:x,dy:0))
                stage.world.flame(jet,dt:elapsed)
            }
            if erasing || changedPower || changedEdge { view.redrawBorder() }
        }
        for stage in stages { stage.world.drawVisitors(from:stage.snow.hillside) }
        if let (jet,screen)=wagonJet {
            for stage in stages where stage.rail.trackPointer != nil {
                stage.rail.heatWagons(jet,dt:elapsed,screen:screen)
            }
        }
        // Apply the visible hit to both copies of a spanning locomotive.
        var explode=false
        for stage in stages where heating || stage.rail.engineHeat>0 {
            let rail=stage.rail
            rail.heatEngine(elapsed,heating:heating && rail.trackPointer != nil)
            if rail.engineHeat>=1 { explode=true }
        }
        if explode { derail(overheatedOnly:true) }
        lastWindPointer = power.on && snowEnabled ? cursor : nil
        previousPointer = pointer
        lastSnowPointer = toolActive ? cursor : nil
    }

    private var desktopFrames=[CGRect]()
    @objc private func dockChanged() {
        updateDock(NSScreen.screens)
    }
    private func updateDock(_ screens:[NSScreen]) {
        guard look.flag("railway") else { return }
        guard screens.contains(where:{ $0.visibleFrame.minY-$0.frame.minY>4 }) else {
            for stage in stages { stage.rail.docks=[] }
            return
        }
        // The Dock window covers a whole display. Estimate the centered icon strip without Accessibility access.
        let defaults=UserDefaults.standard.persistentDomain(forName:"com.apple.dock") ?? [:]
        let apps=defaults["persistent-apps"] as? [[String:Any]] ?? []
        let pinned=Set(apps.compactMap { ($0["tile-data"] as? Object)?["bundle-identifier"] as? String })
        let running=NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let extra=Set(running.compactMap(\.bundleIdentifier)).subtracting(pinned).count
        let folders=(defaults["persistent-others"] as? [Any])?.count ?? 0
        let recent=(defaults["recent-apps"] as? [Any])?.count ?? 0
        let count=apps.count+extra+folders+recent+1
        for (stage,screen) in zip(stages,screens) {
            let origin=screen.frame.minX+stage.rail.frame.minX
            stage.rail.docks=screens.compactMap { other -> CGRect? in
                let frame=other.frame
                let height=other.visibleFrame.minY-frame.minY
                guard height>4,frame.maxY>screen.frame.minY,frame.minY<screen.frame.maxY else { return nil }
                let tile=min(CGFloat((defaults["tilesize"] as? NSNumber)?.doubleValue ?? 48),height-6)
                let width=min(frame.width,CGFloat(count)*(tile+7)+42)
                return CGRect(x:frame.midX-origin-width/2,y:0,width:width,height:height)
            }
        }
    }

    @objc func rebuild() {
        let screens=NSScreen.screens
        let frames=screens.map { $0.frame }
        if !testMode && frames == desktopFrames {
            updateDock(screens)
            return
        }
        lastWindPointer = nil
        desktopFrames=frames
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll(); stages.removeAll()
        let flightSeed=Int.random(in:1...99_999_999)
        for screen in screens {
            var frame = screen.frame
            frame.size.height = min(screen.frame.maxY,screen.visibleFrame.maxY)-frame.minY
            if testMode { frame = NSRect(x:20,y:20,width:900,height:420) }
            let panel = Overlay(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
            panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false; panel.level = .floating
            panel.animationBehavior = .none
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
            if #available(macOS 13.0,*) { panel.collectionBehavior.insert(.canJoinAllApplications) }
            let stage = HolidayStage(frame:NSRect(origin:.zero,size:frame.size),desktop:true)
            if !testMode {
                stage.rail.frame=Self.railFrame(screen.frame,in:frames)
                let origin=screen.frame.minX+stage.rail.frame.minX
                stage.rail.segments=frames.filter { $0.maxY>frame.minY && $0.minY<frame.maxY }
                    .map { $0.offsetBy(dx:-origin,dy:0) }.sorted { $0.minX<$1.minX }
                stage.sleigh.frame=stage.rail.frame
                stage.sleigh.flightSeed=flightSeed
                stage.globes.configure(size:frame.size,seed:Int(frame.minX))
            }
            stage.apply(look)
            stage.lights.switchSlide = power.slide
            stage.lights.electricity = power.warmth
            stage.fadeScenery(1-power.slide)
            panel.contentView = stage
            panel.setFrame(frame,display:false)
            panels.append(panel); stages.append(stage)
            if !power.stowed && !testMode { panel.orderFrontRegardless() }
            if testMode { break }
        }
        for stage in stages {
            stage.world.connect(stage, to:stages)
        }
        if !testMode { updateDock(screens) }
    }
    // Each panel clips its portion of the same track. Keep vertically stacked displays independent.
    static func railFrame(_ screen:CGRect,in screens:[CGRect])->CGRect {
        let row=screens.filter { $0.maxY>screen.minY && $0.minY<screen.maxY }
        let left=row.map(\.minX).min() ?? screen.minX
        let right=row.map(\.maxX).max() ?? screen.maxX
        return CGRect(x:left-screen.minX,y:0,width:right-left,height:row.map(\.height).min() ?? screen.height)
    }

    @objc private func toggleWeather(_ sender:NSButton) {
        dynamicWeather=sender.state == .on
        UserDefaults.standard.set(dynamicWeather,forKey:"dynamicWeather")
        if !dynamicWeather { blizzardStart=nil;sunStart=nil }
    }
    @objc private func triggerEvent(_ sender:NSButton) {
        guard let event=DesktopEvent(rawValue:sender.tag),power.on,event.available(look) else { return }
        preferences.performClose(sender)
        switch event {
        case .blizzard:
            sunStart=nil
            blizzardStart=Date.timeIntervalSinceReferenceDate-6
        case .sunshine:
            blizzardStart=nil
            sunStart=Date.timeIntervalSinceReferenceDate-6
        case .crash:
            guard !stages.contains(where:{ $0.rail.crashing }) else { return }
            crashRequested=true
            derail()
        case .story:
            let host=panels.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
            guard stages.indices.contains(host) else { return }
            let source=stages[host]
            let x=source.bounds.midX-source.rail.frame.minX
            for stage in stages where stage.rail.segments==source.rail.segments {
                stage.rail.trigger(.story,storyX:x)
            }
        case .train,.passengers,.breakdown,.conductor,.repairs,.deer,.plow,.fallenTree,.robbers,.goldTrain:
            for stage in stages { stage.rail.trigger(event) }
            if event == .plow { plowCooldown=900 }
            if event == .breakdown { nextBreakdown=Double.random(in:2700...4500) }
        case .avalanche:
            for stage in stages { stage.snow.avalanche();stage.world.trigger(event) }
        case .snowball,.lightning,.fox,.snowmen,.santaCrash,.yeti,.ufo,.penguin:
            if event == .fox && stages.contains(where:{ $0.world.hasFox }) { return }
            let host=panels.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
            if stages.indices.contains(host) { stages[host].world.trigger(event) }
        default: preview.show(event,on:stages)
        }
    }
    private func derail(overheatedOnly:Bool=false) {
        guard stages.contains(where:{ $0.rail.impactCar != nil }) else { return }
        crashRequested=false
        for stage in stages {
            if overheatedOnly && stage.rail.engineHeat<1 { continue }
            guard let impact=stage.rail.derail() else { continue }
            let local=impact.x+stage.rail.frame.minX
            stage.snow.blast(at:local)
            stage.globes.shake(near:local)
            let point=CGPoint(x:local,y:impact.y)
            stage.world.impact(at:point,power:overheatedOnly ? 1.25:1)
            stage.village.impact(at:point,radius:overheatedOnly ? 330:250)
            stage.lights.damage(near:point,radius:overheatedOnly ? 300:235)
        }
        nextCrash=Double.random(in:1800...3600)
    }

    @objc private func selectTheme(_ sender:NSButton) {
        edit(["lightsTheme":sender.title,"bulbPalette":[String](),"cordColor":"","snowColor":"","skyTop":"","skyBottom":""])
    }
    @objc private func toggleSnow(_ sender:NSButton) { edit(["snowfall":!snowEnabled]) }
    @objc private func selectSnowTool(_ sender:NSButton) { edit(["snowTool":sender.title]) }
    @objc private func toggleSnowShift(_ sender:NSButton) { edit(["snowHoldShift":!snowSettings.holdShift]) }
    @objc private func clearSnow(_ sender:NSButton) { snowViews.forEach { $0.clearSnow() } }
    @objc func changeSlider(_ sender:NSSlider) { if let key = sliderKeys[sender.tag] { edit([key:sender.doubleValue]) } }
    @objc func changeShape(_ sender:NSButton) { edit(["bulbShape":sender.title,"bulbPath":[[Double]]()]) }
    @objc func toggleEdge(_ sender:NSButton) { edit(["lightsEdgeMask":edgeMask ^ (1<<sender.tag)]) }
    @objc func toggleEraser(_ sender:NSButton) { edit(["eraserEnabled":!eraserEnabled]) }
    @objc func toggleLights(_ sender:Any?) { edit(["lightsPowered":!power.on]) }
    @objc func toggleSteady(_ sender:NSButton) { edit(["steady":!steady]) }
    @objc func openWorkshop(_ sender:Any?) {
        preferences.performClose(nil)
        reload()
        if workshop == nil {
            let window = WorkshopWindow(store:store,state:snapshot)
            window.didSave = { [weak self] state in self?.consume(state) }
            workshop = window
        }
        workshop?.observe(snapshot)
        if !testMode {
            NSApp.activate(ignoringOtherApps:true)
            workshop?.showWindow(sender)
        }
    }
    @objc func openAlbum(_ sender:Any?) {
        preferences.performClose(nil)
        dismissPostcard(nil)
        guard !Album.entries.isEmpty else { return }
        if album == nil {
            let window = AlbumWindow(index:Album.entries.count-1)
            window.tryScene = { [weak self] id in
                self?.openWorkshop(nil)
                self?.workshop?.choose(id)
            }
            album = window
        }
        if !testMode {
            NSApp.activate(ignoringOtherApps:true)
            album?.showWindow(sender)
        }
    }
    func showPostcard() {
        guard look.flag("showCards"), postcard == nil, let latest = Album.entries.last, let screen = NSScreen.main else { return }
        let receipt = store.root.appendingPathComponent("last-card.txt")
        guard (try? String(contentsOf:receipt,encoding:.utf8)) != latest.version else { return }
        let visible = screen.visibleFrame
        let scale = min(0.68, (visible.width-30)/680, (visible.height-52)/504)
        let w = 680*scale, h = 504*scale
        let frame = NSRect(x:visible.maxX-w-22,y:visible.minY+24,width:w,height:h+36)
        let card = Overlay(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        card.isReleasedWhenClosed = false
        card.appearance = NSAppearance(named:.aqua)
        card.isOpaque = false
        card.backgroundColor = .clear
        card.hasShadow = true
        card.hidesOnDeactivate = false
        card.level = NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
        card.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle]
        let root = NSView(frame:NSRect(origin:.zero,size:frame.size))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.holiday("#FCF5E6")!.cgColor
        root.layer?.cornerRadius = 9
        root.layer?.masksToBounds = true
        let art = Letterpress(index:Album.entries.count-1)
        art.frame = NSRect(x:0,y:36,width:w,height:h)
        root.addSubview(art)
        let close = NSButton(title:"Dismiss",target:self,action:#selector(dismissPostcard(_:)))
        close.bezelStyle = .rounded
        close.frame = NSRect(x:w-112,y:5,width:98,height:27)
        let album = NSButton(title:"Open Christmas album",target:self,action:#selector(openAlbum(_:)))
        album.bezelStyle = .rounded
        album.frame = NSRect(x:14,y:5,width:186,height:27)
        root.addSubview(close); root.addSubview(album)
        card.contentView = root
        postcard = card
        if !testMode { card.orderFrontRegardless() }
        do {
            try Documents.privateFolder(store.root)
            try latest.version.write(to:receipt,atomically:true,encoding:.utf8)
        } catch { warning.stringValue = "Couldn’t save card status." }
        postcardTimer = Timer.scheduledTimer(withTimeInterval:look.number("cardSeconds"),repeats:false) { [weak self] _ in self?.dismissPostcard(nil) }
    }
    @objc func dismissPostcard(_ sender:Any?) {
        postcardTimer?.invalidate()
        postcardTimer = nil
        postcard?.orderOut(nil)
        postcard = nil
    }
    private func refreshPowerControl() {
        let isOn = power.on
        item?.button?.image = NSImage(size:NSSize(width:60,height:20),flipped:false) { _ in
            CandyLever.icon(on:isOn).draw(in:NSRect(x:2,y:0,width:30,height:20))
            ("🎄" as NSString).draw(at:NSPoint(x:39,y:0.2),withAttributes:[.font:NSFont.systemFont(ofSize:16)])
            return true
        }
        item?.button?.toolTip = isOn ? "Lights on. Lever: turn off. Tree: settings." : "Lights off. Lever: turn on. Tree: settings."
        item?.button?.setAccessibilityLabel("Christmas Lights settings")
        powerMenuRow?.title = isOn ? "Turn Lights Off" : "Turn Lights On"
    }
    @objc private func pressStatusItem(_ sender:NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, let window = sender.window {
            let point = sender.convert(window.convertPoint(fromScreen:NSEvent.mouseLocation),from:nil)
            if point.x < sender.bounds.midX + 3 {
                toggleLights(sender)
                return
            }
        }
        if preferences.isShown { preferences.performClose(sender); return }
        let anchor = NSRect(x:sender.bounds.maxX-24,y:sender.bounds.minY,width:22,height:sender.bounds.height)
        preferences.show(relativeTo:anchor,of:sender,preferredEdge:.minY)
        preferences.contentViewController?.view.window?.makeKey()
    }
    @objc func quit(_ sender:NSButton) { NSApp.terminate(nil) }
}
