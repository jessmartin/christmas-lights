import AppKit
import QuartzCore

final class HolidayNight: NSView {
    private let gradient = CAGradientLayer()
    private let smallStars = CAShapeLayer(), brightStars = CAShapeLayer()
    var look = Look() { didSet { redrawSky() } }
    var theme: LightsTheme { look.theme }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(gradient)
        layer?.addSublayer(smallStars)
        layer?.addSublayer(brightStars)
        smallStars.fillColor = NSColor.white.withAlphaComponent(0.17).cgColor
        brightStars.fillColor = NSColor.white.withAlphaComponent(0.36).cgColor
        redrawSky()
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func layout() {
        super.layout()
        redrawSky()
    }
    private func redrawSky() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let upper = NSColor(srgbRed: 0.022, green: 0.044, blue: 0.085, alpha: 1)
        let lower = theme == .classic
            ? NSColor(srgbRed: 0.085, green: 0.16, blue: 0.22, alpha: 1)
            : NSColor(srgbRed: 0.045, green: 0.20, blue: 0.19, alpha: 1)
        gradient.frame = bounds
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
        gradient.colors = [look.color("skyBottom",lower).cgColor, look.color("skyTop",upper).cgColor]
        let a = CGMutablePath(), b = CGMutablePath()
        for i in 0..<look.int("starCount") {
            let x = CGFloat((i * 881 + 37) % 1009) / 1009 * bounds.width
            let y = (0.21 + 0.76 * CGFloat((i * 367 + 91) % 1013) / 1013) * bounds.height
            let diameter = i % 13 == 0 ? 2.0 : 0.9
            (i % 13 == 0 ? b : a).addEllipse(in: CGRect(x: x, y: y, width: diameter, height: diameter))
        }
        smallStars.frame = bounds; brightStars.frame = bounds
        smallStars.path = a; brightStars.path = b
    }
}

// Snow particles and the resting drift live in separate Core Animation layers.
// Only the moving paths change at frame rate; the bank changes at 12 Hz.
final class SnowCanvas: NSView {
    var look = Look() { didSet {
        theme = look.theme
        CATransaction.begin(); CATransaction.setDisableActions(true)
        hillside.setup(size:bounds.size,look:look)
        CATransaction.commit()
        opacity = look.number("snowOpacity")
        updateColors()
        elapsedBank = 1
    }}
    private var opacity = 1.0
    private let grit = [CAShapeLayer(),CAShapeLayer(),CAShapeLayer()]
    let hillside = Hillside()
    let weather=CrystalLayer()
    let grove = NSView(frame:.zero)
    var model: SnowField { field }
    func rollSnow(from start:CGFloat,to end:CGFloat) {
        field.rollSnow(from:start,to:end)
        elapsedBank=1
    }
    func scatterSnowball(at point:CGPoint) { field.scatterSnowball(at:point) }
    func clearSnow() { field.clear();hillside.boughs.clear(); elapsedBank = 1 }
    func blast(at x:CGFloat) {
        field.blast(at:x,radius:245)
        hillside.boughs.shake(near:x)
        hillside.impact(at:x,radius:245)
        elapsedBank=1
    }
    func avalanche(at x:CGFloat? = nil) {
        field.avalanche(at:x)
        hillside.boughs.jostle()
        elapsedBank=1
    }
    func plow(at x:CGFloat,direction:CGFloat) {
        guard x>=0,x<bounds.width,!field.heights.isEmpty else { return }
        field.clearTrack(at:x,direction:direction)
        elapsedBank=1
    }
    private var field = SnowField()
    private let fire = (0..<3).map { _ in CAShapeLayer() }
    private let bank = CAShapeLayer()
    private let shades = (0..<3).map { _ in CAShapeLayer() }
    private let flakes = [CAShapeLayer(), CAShapeLayer()]
    private var elapsedBank: Double = 0
    private var geometry: CGSize = .zero
    var theme: LightsTheme = .classic { didSet { updateColors() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        grove.frame = bounds
        grove.wantsLayer = true
        grove.layer?.addSublayer(hillside.background)
        ([bank] + shades).forEach { layer?.addSublayer($0) }
        layer?.addSublayer(hillside.foreground)
        ([weather.streaks]+grit+flakes+[weather.crystals]+fire).forEach { layer?.addSublayer($0) }
        updateColors()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func updateColors() {
        let tint = look.color("snowColor",theme.snow)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        bank.fillColor = tint.withAlphaComponent(look.flag("terrain") ? 0.95 : 0.76).cgColor
        shades[0].fillColor = NSColor.white.withAlphaComponent(0.32).cgColor
        shades[1].fillColor = tint.withAlphaComponent(0.82).cgColor
        shades[2].fillColor = NSColor(srgbRed: 0.64, green: 0.80, blue: 0.91, alpha: 0.30).cgColor
        for i in 0..<3 { grit[i].fillColor = shades[i].fillColor }
        weather.tint(tint)
        alphaValue = opacity
        flakes[0].fillColor = tint.withAlphaComponent(0.54).cgColor
        flakes[1].fillColor = tint.withAlphaComponent(0.90).cgColor
        CATransaction.commit()
    }
    func reset() {
        hillside.reset()
        weather.clear()
        field = SnowField()
        geometry = .zero
        elapsedBank = 1
        CATransaction.begin(); CATransaction.setDisableActions(true)
        ([bank] + shades + grit + flakes + fire).forEach { $0.path = nil }
        CATransaction.commit()
    }
    func step(_ dt: Double, settings: SnowSettings, pointer:CGPoint? = nil, prior:CGPoint? = nil) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if geometry != bounds.size {
            geometry = bounds.size
            field.layout(geometry)
            hillside.setup(size:geometry,look:look)
            (flakes+grit+[weather.crystals,weather.streaks]).forEach { $0.frame = bounds }
            let driftFrame = CGRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, CGFloat(SnowField.rows) * SnowField.cell + 2))
            ([bank] + shades).forEach { $0.frame = driftFrame }
            elapsedBank = 1
        }
        field.tick(dt, settings: settings, pointer:pointer, prior:prior,boughs:hillside.boughs)
        if settings.tool == .flamethrower,let pointer {
            FlameJet(origin:pointer,radius:settings.values[5]).draw(fire,time:field.clock)
        } else if fire[0].path != nil {
            fire.forEach { $0.path=nil }
        }
        hillside.update(field:field,configuration:settings)
        if !field.airborne.isEmpty {
            let dust = (0..<3).map { _ in CGMutablePath() }
            for g in field.airborne {
                dust[Int(g.shade)-1].addEllipse(in:CGRect(x:g.x-1.45,y:g.y-1.45,width:2.9,height:2.9))
            }
            for i in 0..<3 { grit[i].path = dust[i] }
        } else { for layer in grit where layer.path != nil { layer.path = nil } }
        let falling = [CGMutablePath(), CGMutablePath()]
        weather.draw(field.flakes,clock:field.clock,settings:settings,bounds:bounds,falling:falling)
        for i in 0..<2 { flakes[i].path = falling[i] }

        elapsedBank += dt
        guard pointer != nil || elapsedBank >= 1.0 / 12 else { return }
        elapsedBank = 0
        guard settings.values[4] >= Double(SnowField.cell) else {
            if bank.path != nil { bank.path = nil; shades.forEach { $0.path = nil } }
            return
        }
        let drift = CGMutablePath()
        var texture = [[CGRect]](repeating:[],count:3)
        let c = SnowField.cell
        var x = 0
        while x < field.heights.count {
            let h = field.heights[x], start = x
            x += 1
            while x < field.heights.count && field.heights[x] == h { x += 1 }
            if h > 0 { drift.addRect(CGRect(x: CGFloat(start)*c, y: 0, width: CGFloat(x-start)*c, height: CGFloat(h)*c)) }
        }
        for i in field.heights.indices {
            let h = field.heights[i]
            guard h > 0 else { continue }
            for y in max(0, h-3)..<h {
                let shade = Int(field.shade(i,y))-1
                guard texture.indices.contains(shade) else { continue }
                texture[shade].append(CGRect(x: CGFloat(i)*c+0.18, y: CGFloat(y)*c+0.2, width: c-0.32, height: c-0.34))
            }
        }
        bank.path = drift
        for i in 0..<3 {
            let path=CGMutablePath()
            if !texture[i].isEmpty { path.addRects(texture[i]) }
            shades[i].path=path
        }
    }
}


// The saver, the live desktop, the workshop and PNG exports all mount these views.
// The desktop has a transparent backdrop. Saver and preview supply a night sky.
final class HolidayStage: NSView {
    let hearth: HearthView
    let village: VillageView
    let sleigh: SleighView
    let theatre: PaperTheatre
    let rail:RailwayView
    let northern:NorthernSky
    let night: HolidayNight
    let snow: SnowCanvas
    let lights: Lights
    private(set) var look = Look()
    private(set) var snowSettings = SnowSettings()
    let desktop: Bool
    #if !SAVER
    let tool = ToolIndicator()
    let world=LivingWorld()
    let globes=SnowGlobes()
    var forecast=StationForecast()
    var weather:DesktopWeather?
    override func resetCursorRects() {
        super.resetCursorRects()
        guard !desktop, let cursor = tool.cursor, !visibleRect.isEmpty else { return }
        addCursorRect(visibleRect,cursor:cursor)
    }
    func indicate(_ pointer:CGPoint?) {
        let old = tool.cursor
        let local = pointer.flatMap { p -> CGPoint? in
            guard !snow.isHidden, snowSettings.values[4] >= Double(SnowField.cell),
                  look.flag("toolCursor"), bounds.contains(p),
                  p.y <= CGFloat(SnowField.rows)*SnowField.cell+snowSettings.values[5] ||
                  (snowSettings.tool != .snowmaker && snow.hillside.boughs.nearPowder(p,radius:snowSettings.values[5])) else { return nil }
            return p
        }
        tool.paint(tool:snowSettings.tool,point:local,scale:look.number("toolScale"),desktop:desktop)
        if old !== tool.cursor && !desktop { window?.invalidateCursorRects(for:self) }
    }
    #endif
    private var phase = 0.0
    private var sinceLight = 1.0
    init(frame: NSRect, desktop: Bool = false) {
        let bounds = NSRect(origin:.zero,size:frame.size)
        self.desktop = desktop
        hearth = HearthView(frame:bounds)
        village = VillageView(frame:bounds)
        sleigh = SleighView(frame:bounds)
        theatre = PaperTheatre(frame:bounds)
        night = HolidayNight(frame:bounds)
        northern = NorthernSky(frame:bounds,desktop:desktop)
        rail = RailwayView(frame:bounds)
        snow = SnowCanvas(frame:bounds)
        lights = Lights(frame:bounds)
        super.init(frame:frame)
        wantsLayer = true
        if !desktop { addSubview(night) }
        addSubview(northern)
        lights.wantsLayer = true
        #if !SAVER
        if desktop {
            rail.festive=true
            globes.frame=bounds
            addSubview(globes)
        }
        #endif
        addSubview(snow.grove)
        addSubview(village)
        #if SAVER
        sleigh.live = true
        #else
        sleigh.live = desktop
        #endif
        addSubview(sleigh)
        addSubview(snow)
        #if !SAVER
        if desktop { world.frame=bounds;addSubview(world) }
        #endif
        addSubview(village.street)
        addSubview(rail)
        addSubview(theatre)
        addSubview(hearth)
        addSubview(lights)
        #if !SAVER
        layer?.addSublayer(tool.layer)
        #endif
        for view in subviews { view.autoresizingMask = [.width,.height] }
    }
    required init?(coder:NSCoder) { fatalError("not used") }
    func fadeScenery(_ opacity:CGFloat) {
        northern.fade(to:opacity)
        rail.alphaValue=opacity
        #if !SAVER
        globes.alphaValue=opacity
        world.alphaValue=opacity
        #endif
        village.alphaValue = opacity
        village.street.alphaValue = opacity
        sleigh.alphaValue = opacity
        theatre.alphaValue = opacity
        hearth.alphaValue = opacity
        snow.alphaValue = opacity * look.number("snowOpacity")
        snow.grove.alphaValue = snow.alphaValue
    }
    func apply(_ next: Look, animated: Bool = false) {
        look = next
        northern.apply(next)
        rail.apply(next)
        hearth.apply(next)
        village.apply(next)
        sleigh.apply(next)
        theatre.apply(next)
        if !desktop { night.look = next }
        snow.look = next
        #if !SAVER
        if desktop { world.apply(next) }
        #endif
        snowSettings = next.snow
        #if SAVER
        snowSettings.tool = .off
        snowSettings.holdShift = true
        #endif
        snow.isHidden = !next.flag("snowfall")
        snow.grove.isHidden = snow.isHidden || !next.flag("forest")
        snow.grove.alphaValue = snow.alphaValue
        lights.configure(next, animateEdges:animated)
        lights.isHidden = !desktop && (!next.flag("lightsPowered") || next.int("lightsEdgeMask") == 0)
        sinceLight = 1
    }
    func reset() {
        phase = 0
        sinceLight = 1
        snow.reset()
        #if !SAVER
        world.reset()
        #endif
        northern.reset()
        rail.reset()
        hearth.reset()
        village.reset()
        sleigh.reset()
        theatre.reset()
        lights.phase = 0
    }
    func frame(_ dt: Double, pointer raw: CGPoint? = nil, prior previous: CGPoint? = nil) {
        northern.step(dt)
        rail.step(dt,snow:snow.model)
        hearth.step(dt,pointer:raw)
        let pointer: CGPoint? = hearth.poking ? nil : raw
        let prior: CGPoint? = hearth.containsFire(previous) ? nil : previous
        #if !SAVER
        indicate(pointer)
        #endif
        var conditions=snowSettings
        #if !SAVER
        if let weather { conditions=weather.snow }
        #endif
        if !snow.isHidden { snow.step(dt,settings:conditions,pointer:pointer,prior:prior) }
        #if !SAVER
        if desktop {
            world.step(dt,snow:snow,rail:rail,lights:lights,weather:conditions,toolPointer:pointer)
            village.liveWind=conditions.values[3]
            village.daylight=world.daylight
            lights.stepDamage(dt)
            globes.step(dt,field:snow.isHidden ? nil:snow.model,storm:snow.isHidden ? 0:conditions.storm)
        }
        #endif
        village.step(dt) { x in
            snow.isHidden || snow.model.heights.isEmpty ? 0 : snow.model.surface(x)
        }
        sleigh.step(dt)
        theatre.step(dt) { x in
            snow.isHidden || snow.model.heights.isEmpty ? 0 : snow.model.surface(x)
        }
        sinceLight += dt
        phase += dt * look.number("twinkleSpeed")
        if !lights.isHidden && sinceLight >= 0.030 && (sinceLight >= 1 || (!lights.paused && lights.intensity > 0)) {
            lights.phase = phase
            lights.redrawBorder()
            sinceLight = 0
        }
    }
}
