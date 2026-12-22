import AppKit

// One transparent desktop layer per display. Local scenery follows that display's
// drift, while the controller schedules events shared by a whole train.
final class LivingWorld: NSView {
    private let prints = CAShapeLayer(), bolt = CALayer()
    private var ice = [CALayer]()
    private var footprints = [CGPoint]()
    private var clock = 0.0, lastMinute = -1.0
    private var flash = 0.0, scatter = 0.0
    private var nextLightning = Double.random(in: 12...29), nextSlide = Double.random(in: 16...30)
    private var nextBuilder = Double.random(in: 80...210), nextIce = 25.0
    private var lastPointer: CGPoint?, motion = CGVector.zero, lastMotion = 0.0
    private var pointer: CGPoint?, roll: CALayer?
    private var fight: SnowballFight?
    private var seekDen = false
    private var den: FoxDen?
    var hasFox: Bool { visitors.contains { $0.kind == .fox } }
    private var configured = CGSize.zero
    private var lightsMask = 0
    private var railOrigin: CGFloat = 0
    private let trackSnow = CAShapeLayer()
    private let snowmanScene = CALayer()
    private var accumulation = 0.0, lastCover = 0.0
    private var clearedThrough: CGFloat?
    private var clearingEast = true
    private(set) var daylight = 0.0

    private enum Kind {
        case fox, builder, worker, climber, snowman, yeti, penguin, santa, ufo, fighter
    }
    private struct Visitor {
        let kind: Kind, body: CALayer, origin: CGPoint
        var age = 0.0, life: Double, speed: Double
        var startled = 0.0
        var scoops = 0
    }
    private var visitors = [Visitor]()
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(_ look: Look) {
        wantsLayer = true
        isHidden = !look.flag("snowfall")
        lightsMask = look.int("lightsEdgeMask")
        if isHidden { reset() }
    }
    func reset() {
        snowmanScene.removeFromSuperlayer()
        snowmanScene.sublayers = nil
        trackSnow.removeFromSuperlayer()
        trackSnow.path = nil
        accumulation = 0
        lastCover = 0
        clearedThrough = nil
        for item in ice { item.removeFromSuperlayer() }
        fight = nil
        den = nil
        seekDen = false
        visitors.removeAll()
        layer?.sublayers = nil
        ice.removeAll()
        footprints.removeAll()
        prints.path = nil
        for window in neighbors { window.drawTracks(prints) }
        roll = nil
        configured = .zero
        clock = 0
        flash = 0
    }

    @discardableResult
    private func place(
        _ item: CALayer, _ image: CGImage, _ w: CGFloat, _ h: CGFloat, _ z: CGFloat = 3, parent: CALayer? = nil
    ) -> CALayer {
        item.contents = image
        item.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        item.anchorPoint = CGPoint(x: 0.5, y: 0)
        item.zPosition = z
        (parent ?? layer)?.addSublayer(item)
        return item
    }

    private func setup() {
        reset()
        configured = bounds.size
        snowmanScene.name = "Snowman scene"
        snowmanScene.zPosition = 2
        place(bolt, WinterArt.lightningArt, 300, 260, 9)
        prints.fillColor = Ink.rgb(0x456895, 0.48)
        layer?.addSublayer(prints)
        let count = max(2, min(30, Int(bounds.width / 90)))
        for i in 0..<(count * 2) {
            let item = place(CALayer(), WinterArt.icicleArt, 11, 28, 5)
            item.name = "Icicle"
            item.anchorPoint.y = 1
            item.position.x = (CGFloat(i % count) + 0.45) * bounds.width / CGFloat(count)
            ice.append(item)
        }
    }

    private func add(_ kind: Kind, at x: CGFloat, speed: CGFloat = 0, life: Double = 15) {
        guard visitors.count < 32 else { return }
        if kind == .fighter && visitors.contains(where: { $0.kind == .fighter }) { return }
        let body = CALayer()
        body.name = String(describing: kind)
        switch kind {
        case .fox: place(body, WinterArt.fox, 54, 36)
        case .yeti: place(body, WinterArt.yetiArt, 86, 117)
        case .penguin: place(body, WinterArt.penguinArt, 170, 145)
        case .ufo:
            place(body, WinterArt.ufoArt, 123, 65, 9)
            place(CALayer(), WinterArt.beam, 92, 141, 1, parent: body).position = CGPoint(x: 61, y: -134)
            place(CALayer(), SleighArt.deer(0, phase: 2), 67, 57, 2, parent: body)
        case .santa:
            place(body, SleighArt.sleigh(Look(), wave: 1), 135, 90, 6)
            place(CALayer(), SleighArt.deer(0, phase: 4), 80, 69, 1, parent: body).position = CGPoint(x: 175, y: 3)
        case .snowman: place(body, WinterArt.snowmanArt, 52, 76, parent: snowmanScene)
        case .builder, .worker, .climber, .fighter:
            place(body, FestiveCargo.elf.art(), 31, 40, 7, parent: kind == .builder || kind == .fighter ? snowmanScene : nil)
            if kind == .worker || kind == .builder {
                let canopy = kind == .builder && speed > 0 ? 1 : 0
                place(CALayer(), ElfVisit.canopies[canopy], 65, 60, 2, parent: body).position = CGPoint(x: 15, y: 21)
            }
            if kind == .climber {
                let rope = CALayer()
                rope.backgroundColor = Ink.rgb(0x905C37)
                rope.anchorPoint = CGPoint(x: 0.5, y: 0)
                rope.position = CGPoint(x: 14, y: 25)
                body.addSublayer(rope)
            }
        }
        body.position = CGPoint(x: x, y: 0)
        visitors.append(Visitor(kind: kind, body: body, origin: body.position, life: life, speed: speed))
    }

    private var neighbors = [VisitorWindow]()
    private var row: CGRect?
    private var travel: CGRect { row ?? bounds }

    func connect(_ home: HolidayStage, to stages: [HolidayStage]) {
        neighbors = stages.filter { $0 !== home && $0.rail.segments == home.rail.segments }
            .map { VisitorWindow($0, origin: home.rail.frame.minX) }
        guard !neighbors.isEmpty else { return }
        row = home.rail.frame
        home.snow.hillside.travelBounds = row
        home.snow.hillside.neighboringSurface = { [weak self] x in self?.neighboringSurface(x, radius: 2) }
    }

    private func neighboringSurface(_ x: CGFloat, radius: Int) -> CGFloat? {
        guard let window = neighbors.first(where: { $0.range.contains(x) }) else { return nil }
        return window.stage?.snow.model.surface(x - window.range.lowerBound, radius: radius)
    }

    func drawVisitors(from hillside: Hillside) {
        guard !neighbors.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for window in neighbors {
            guard let stage = window.stage, let background = stage.world.layer else { continue }
            for visitor in visitors {
                switch visitor.kind {
                case .builder: window.show(visitor.body, in: stage.world.snowmanScene)
                case .fox, .penguin, .yeti, .santa, .ufo: window.show(visitor.body, in: background)
                default: break
                }
            }
            for elf in hillside.visitingElves { window.show(elf, in: stage.snow.hillside.background) }
            window.finishFrame()
        }
    }

    func visitFox(east: Bool = Bool.random()) {
        guard !isHidden, !hasFox else { return }
        add(.fox, at: east ? travel.minX - 27 : travel.maxX + 27, speed: east ? 38 : -38, life: .infinity)
        seekDen = true
    }

    func trigger(_ event: DesktopEvent) {
        guard !isHidden else { return }
        let w = bounds.width
        switch event {
        case .fox: visitFox()
        case .lightning: flash = 0.55
        case .snowmen: build(at: w * 0.49)
        case .snowball: add(.fighter, at: w * 0.41, life: 26)
        case .santaCrash:
            add(.santa, at: w * 0.4, life: 16)
            for side: CGFloat in [-1, 1] { add(.worker, at: w * 0.4 + side * 51, speed: 4, life: 12) }
        case .yeti: add(.yeti, at: travel.minX - 55, speed: 49, life: (travel.width + 120) / 49)
        case .penguin: add(.penguin, at: travel.minX - 95, speed: 218, life: (travel.width + 200) / 218)
        case .ufo: add(.ufo, at: w * 0.57, life: 13)
        case .avalanche: scatter = 1
        default: break
        }
    }
    private func build(at x: CGFloat) {
        for side: CGFloat in [-1, 1] {
            add(.builder, at: x + side * 32, speed: side * ElfVisit.runSpeed, life: .infinity)
        }
        add(.snowman, at: x, life: 320)
    }

    func forEachSnowman(_ visit: (CGFloat) -> Void) {
        for a in visitors where a.kind == .snowman && a.age >= 8 && a.speed == 0 && a.life > a.age {
            visit(a.origin.x)
        }
    }

    func impact(at p: CGPoint, power: CGFloat) {
        guard !isHidden else { return }
        let radius = 300 * power
        guard p.x > travel.minX - radius, p.x < travel.maxX + radius else { return }
        func force(_ point: CGPoint) -> Double {
            max(0, 1 - hypot(point.x - p.x, point.y - p.y) / radius)
        }
        for i in visitors.indices {
            let body = visitors[i].body
            let f = force(body.position)
            guard f > 0 else { continue }
            if visitors[i].kind == .snowman {
                body.contents = WinterArt.damagedSnowmanArt
                visitors[i].life = visitors[i].age + 3
                spray(body.position, parent: snowmanScene)
            } else {
                visitors[i].startled = 1 + f * 3
            }
            visitors[i].speed = (body.position.x < p.x ? -1 : 1) * (55 + 185 * f)
        }
        for item in ice
        where force(CGPoint(x: item.position.x + (item.superlayer === layer ? 0 : railOrigin), y: item.position.y)) > 0
        { drop(item) }
    }

    func flame(_ jet: FlameJet, dt: Double) {
        for i in visitors.indices where visitors[i].kind == .snowman {
            let body = visitors[i].body
            if jet.contains(CGPoint(x: body.position.x, y: body.position.y + 24)) {
                body.opacity = max(0, body.opacity - Float(dt * 0.65))
                body.contents = WinterArt.damagedSnowmanArt
                if body.opacity == 0 { visitors[i].life = 0 }
            }
        }
    }

    func observe(pointer: CGPoint?) { self.pointer = pointer }
    private func gestures(_ snow: SnowCanvas, toolPointer: CGPoint?) {
        guard let p = pointer ?? toolPointer else {
            lastPointer = nil
            motion = .zero
            return
        }
        guard let last = lastPointer, clock - lastMotion < 0.4 else {
            lastPointer = p
            lastMotion = clock
            motion = .zero
            return
        }
        let dx = p.x - last.x
        let dy = p.y - last.y
        let distance = hypot(dx, dy)
        guard distance > 9 else { return }
        let reversed = dx * motion.dx + dy * motion.dy < -48
        motion = CGVector(dx: dx, dy: dy)
        lastPointer = p
        lastMotion = clock
        if let den, den.contains(p) {
            if reversed && den.contains(last) { den.wake() }
            return
        }
        if reversed {
            for item in ice where !item.isHidden && item.frame.height >= 3 {
                let offset = item.superlayer === layer ? 0 : railOrigin
                let area = item.frame.offsetBy(dx: offset, dy: 0).insetBy(dx: -25, dy: -13)
                if area.contains(last) && area.contains(p) {
                    drop(item)
                    return
                }
            }
        }
        guard pointer != nil else { return }
        if reversed {
            if let top = snow.hillside.perch(near: p.x), abs(p.x - top.x) < 32, p.y < top.y + 20,
                p.y > snow.model.surface(p.x)
            {
                snow.hillside.boughs.shake(near: p.x)
            }
        }
        let bank = snow.model.surface(p.x)
        let radius = snow.model.ballRadius
        if abs(dx) > 3 && abs(dx) < 75 && abs(dy) < 20 && p.y < bank + max(10, radius * 2) &&
            (radius > 0 || bank > 12) {
            snow.rollSnow(from: last.x, to: p.x)
        }
    }

    private func drawRoll(_ field: SnowField) {
        let radius = field.ballRadius
        guard radius > 0 else {
            roll?.removeFromSuperlayer()
            roll = nil
            return
        }
        if roll == nil {
            roll = place(CALayer(), WinterArt.snowballArt, 10, 10, 7)
            roll?.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        }
        let scale = radius / 4.5
        let flatten: CGFloat = field.crumbling ? 0.65 : 1
        roll?.position = CGPoint(x: field.ballX, y: field.surface(field.ballX) + radius * flatten * 0.85)
        roll?.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale * flatten).rotated(by: field.ballAngle))
    }

    private func spray(_ point: CGPoint, parent: CALayer? = nil) {
        for _ in 0..<7 {
            let shard = place(CALayer(), WinterArt.snowballArt, 6, 7, 9, parent: parent)
            shard.position = point
            let burst = CAKeyframeAnimation(keyPath: "position")
            let dx = Double.random(in: -55...55)
            burst.values = [
                point, CGPoint(x: point.x + dx / 2, y: point.y + Double.random(in: 10...42)),
                CGPoint(x: point.x + dx, y: point.y - 6),
            ]
            burst.duration = 0.42
            shard.add(burst, forKey: "spray")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { shard.removeFromSuperlayer() }
        }
    }
    private func drop(_ item: CALayer) {
        guard !item.isHidden, item.animation(forKey: "drop") == nil else { return }
        let base = CGPoint(x: item.position.x, y: max(3, min(80, item.position.y - 32)))
        let fall = CABasicAnimation(keyPath: "position")
        fall.fromValue = item.position
        fall.toValue = base
        fall.duration = 0.62
        fall.timingFunction = CAMediaTimingFunction(name: .easeIn)
        item.add(fall, forKey: "drop")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) { [weak self] in
            guard let self, item.superlayer != nil else { return }
            self.spray(CGPoint(x: base.x + (item.superlayer === self.layer ? 0 : self.railOrigin), y: base.y))
            item.setAffineTransform(CGAffineTransform(scaleX: 1, y: 0.01))
            item.setValue(self.clock, forKey: "frozenAt")
        }
    }
    static func daylight(at hour: Double) -> Double {
        let t = max(0, min(1, (7.5 - abs(hour - 12)) / 3))
        return t * t * (3 - 2 * t)
    }

    private func coverTrack(_ dt: Double, rail: RailwayView, storm: Double, field: SnowField) {
        guard let route = rail.route, !rail.isHidden else { return }
        if storm > 0.4 && accumulation == 0 { clearedThrough = nil }
        accumulation = min(1, max(0, accumulation + dt * (storm > 0.4 ? 0.18 : -0.017)))
        if let blade = rail.plowPosition {
            clearedThrough = blade
            clearingEast = rail.plowDirection > 0
        }
        guard accumulation > 0 else {
            if trackSnow.path != nil { trackSnow.path = nil }
            return
        }
        guard clock - lastCover > 0.16 else { return }
        lastCover = clock
        if trackSnow.superlayer == nil {
            trackSnow.fillColor = Ink.rgb(0xF5FCFF, 0.94)
            trackSnow.zPosition = 1.6
            rail.layer?.addSublayer(trackSnow)
        }
        let path = CGMutablePath()
        for local in stride(from: 0.0, to: Double(bounds.width), by: 5) {
            let x = local - rail.frame.minX
            if let edge = clearedThrough, clearingEast ? x <= edge : x >= edge { continue }
            let height = min(13, field.surface(local) * 0.18) * accumulation
            if height > 1 { path.addRect(CGRect(x: x, y: route.point(x).y - 2, width: 5.2, height: height)) }
        }
        trackSnow.path = path
    }

    func step(_ dt: Double, snow: SnowCanvas, rail: RailwayView, lights: Lights, weather: SnowSettings, toolPointer: CGPoint? = nil) {
        guard !isHidden, bounds.width > 100 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if configured != bounds.size { setup() }
        clock += dt
        let minute = floor(Date.timeIntervalSinceReferenceDate / 60)
        if minute != lastMinute {
            lastMinute = minute
            let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: Date())
            let hour = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60
            daylight = Self.daylight(at: hour)
            rail.rushHour = (7..<10).contains(hour) || (16..<19).contains(hour)
            lights.daylight = daylight
        }
        gestures(snow, toolPointer: toolPointer)
        let field = snow.model
        drawRoll(field)
        let w = bounds.width
        railOrigin = rail.frame.minX
        coverTrack(dt, rail: rail, storm: weather.storm, field: field)
        let route = rail.isHidden ? nil : rail.route
        // Preserve display-local positions between the station and the passing train.
        let parent = route == nil ? layer : rail.layer
        if snowmanScene.superlayer !== parent {
            parent?.addSublayer(snowmanScene)
        }
        let localFrame = bounds.offsetBy(dx: route == nil ? 0 : -railOrigin, dy: 0)
        if snowmanScene.frame != localFrame { snowmanScene.frame = localFrame }
        func ground(_ x: CGFloat) -> CGFloat {
            let track = route?.point(min(rail.bounds.width, max(0, x - rail.frame.minX))).y ?? 0
            let surface = neighboringSurface(x, radius: 5) ?? field.surface(x, radius: 5)
            return max(track + 4, surface - 2)
        }
        if weather.storm > 0.75 {
            nextSlide -= dt
            nextLightning -= dt
            if nextSlide <= 0 {
                snow.avalanche()
                scatter = 1
                nextSlide = 90
            }
            if nextLightning <= 0 {
                flash = 0.55
                nextLightning = 65
            }
        }
        if flash == 0.55 {
            let x = Double.random(in: w * 0.2...w * 0.8)
            bolt.position = CGPoint(x: x, y: bounds.height - 260)
            lights.damage(near: CGPoint(x: x, y: bounds.height - 10), radius: 76, duration: 9)
            add(.climber, at: x, life: 12)
        }
        flash = max(0, flash - dt)
        bolt.opacity = Float(min(1, flash * 3))
        lights.flash = flash
        nextIce -= dt
        if nextIce <= 0, let item = ice.randomElement() {
            drop(item)
            nextIce = Double.random(in: 28...90)
        }
        for (i, item) in ice.enumerated() {
            let top = i < ice.count / 2
            if !top, let railLayer = rail.layer, item.superlayer !== railLayer {
                item.removeFromSuperlayer()
                item.zPosition = 1.3
                railLayer.addSublayer(item)
            }
            item.isHidden = top ? lightsMask & 1 == 0 : route == nil
            if item.isHidden { continue }
            if !top {
                item.position.x = (Double(i - ice.count / 2) + 0.45) * w / Double(ice.count / 2) - rail.frame.minX
            }
            item.position.y = top ? bounds.height - 9 : (route?.point(item.position.x).y ?? 0) - 5
            let age = clock - ((item.value(forKey: "frozenAt") as? Double) ?? -30)
            item.setAffineTransform(
                CGAffineTransform(scaleX: 0.85, y: min(1, max(0.01, age / 110)) * (0.56 + Double(i % 4) * 0.13)))
        }
        nextBuilder -= dt
        if nextBuilder <= 0 && field.surface(w * 0.45) > 15 {
            let x = Double.random(in: w * 0.3...w * 0.9)
            if Int.random(in: 0...2) == 0 { add(.fighter, at: x, life: 25) } else { build(at: x) }
            nextBuilder = Double.random(in: 220...540)
        }
        scatter = max(0, scatter - dt)
        for i in visitors.indices.reversed() {
            var a = visitors[i]
            let body = a.body
            a.age += dt
            let t = a.age
            if a.kind == .fighter && fight != nil { a.life = max(a.life, t + 0.6) }
            if t >= a.life {
                if a.kind == .fox {
                    den?.remove()
                    den = nil
                    footprints.removeAll()
                    prints.path = nil
                    for window in neighbors { window.drawTracks(prints) }
                }
                body.removeFromSuperlayer()
                visitors.remove(at: i)
                continue
            }
            var x = body.position.x + a.speed * dt
            var y = ground(x)
            switch a.kind {
            case .fox:
                if seekDen {
                    den = FoxDen(rail: rail, snow: snow, east: a.speed > 0) ?? FoxDen(surfaceAt: w * .random(in: 0.2...0.8))
                    seekDen = false
                }
                if let den {
                    let direction: CGFloat = a.speed > 0 ? 1 : -1
                    if a.startled > 0 || scatter > 0 || (route == nil && den.buried) { den.wake() }
                    if !den.entered && a.startled > 0 {
                        self.den = nil
                    } else if den.entered || (x - den.x) * direction >= 0 {
                        let shovel = weather.tool == .shovel ? toolPointer : nil
                        if den.step(dt, body: body, direction: direction, ground: ground(den.x),
                                    snow: snow, shovel: shovel, radius: weather.values[5]) {
                            visitors[i] = a
                            continue
                        }
                        den.remove()
                        self.den = nil
                        a.speed = direction * 90
                        a.startled = 1
                    }
                }
                if x < travel.minX - 28 || x > travel.maxX + 28 { a.life = t }
                y += abs(sin(t * 8)) * min(9, abs(a.speed) * 0.15)
                if Int(t * 3) != Int((t - dt) * 3) {
                    footprints.append(CGPoint(x: x, y: ground(x)))
                    if footprints.count > 60 { footprints.removeFirst() }
                    let path = CGMutablePath()
                    for p in footprints { path.addEllipse(in: CGRect(x: p.x, y: p.y, width: 4, height: 2)) }
                    prints.path = path
                    for window in neighbors { window.drawTracks(prints) }
                }
                body.setAffineTransform(
                    CGAffineTransform(scaleX: a.speed < 0 ? -1 : 1, y: 1).rotated(by: 0.08 * sin(t * 9)))
            case .penguin: body.setAffineTransform(CGAffineTransform(rotationAngle: -0.55 + 0.06 * sin(t * 7)))
            case .yeti:
                y += abs(sin(t * 3)) * 6
                body.setAffineTransform(CGAffineTransform(rotationAngle: 0.1 * sin(t * 3)))
            case .builder, .worker:
                let landing = a.kind == .builder ? t : t - a.speed
                x = a.origin.x
                y = ground(x) + max(0, 1 - landing / 3.2) * bounds.height + abs(sin(t * 7)) * 2
                body.sublayers?.first?.isHidden = landing > 3.2
                if a.kind == .builder {
                    let run = max(0, t - 8.6)
                    let index = a.speed < 0 ? 0 : 1
                    body.contents = ElfVisit.pose(index, airborne: landing < 3.2, run: run)
                    if run > 0 {
                        x = body.position.x + min(dt, run) * a.speed
                        y = ground(x) + abs(sin(run * 16 + Double(index))) * 4
                        body.setAffineTransform(CGAffineTransform(scaleX: a.speed < 0 ? -1 : 1, y: 1))
                        if x < travel.minX - 20 || x > travel.maxX + 20 { a.life = t }
                        break
                    }
                }
                let facing: CGFloat = a.kind == .builder && a.speed > 0 ? -1 : 1
                body.setAffineTransform(CGAffineTransform(scaleX: facing, y: 1).rotated(by: 0.2 * sin(t * 7)))
                if landing > 3.2 && Int(t * 2) != Int((t - dt) * 2) {
                    let sparkle = place(CALayer(), WinterArt.spark, 14, 14, 9, parent: body.superlayer)
                    sparkle.position = CGPoint(x: x + 14, y: y + 19)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { sparkle.removeFromSuperlayer() }
                }
            case .climber:
                y += (bounds.height - y - 49) * min(1, t / 6, max(0, (12 - t) / 3))
                body.sublayers?.first?.bounds = CGRect(x: 0, y: 0, width: 2, height: max(0, bounds.height - y - 30))
                x = a.origin.x + sin(t * 12) * 2
            case .fighter:
                let cursor = pointer ?? toolPointer
                let center = CGPoint(x: x, y: y + 21)
                if let ball = fight {
                    switch ball.step(dt, cursor: cursor, elf: center, width: w, ground: ground) {
                    case .flying: break
                    case .returned:
                        a.life = max(a.life, t + 12)
                    case .landed(let point):
                        snow.scatterSnowball(at: point)
                        spray(point, parent: snowmanScene)
                        ball.remove()
                        fight = nil
                    case .missed:
                        ball.remove()
                        fight = nil
                    case .hit:
                        spray(center, parent: snowmanScene)
                        ball.remove()
                        fight = nil
                        body.removeFromSuperlayer()
                        visitors.remove(at: i)
                        continue
                    }
                } else if Int(t / 4) != Int((t - dt) / 4), let cursor, a.life - t > 1.3 {
                    fight = SnowballFight(in: snowmanScene, from: center, toward: cursor)
                }
            case .snowman:
                if a.speed == 0, let route {
                    let trackX = x - rail.frame.minX
                    y = route.point(trackX).y + 3
                    if let job = rail.shoveling, abs(job.x - trackX) < 0.1, job.scoops > a.scoops {
                        a.scoops = job.scoops
                        spray(CGPoint(x: x, y: y + 12), parent: snowmanScene)
                        if a.scoops == Conductor.scoopsNeeded { a.life = t }
                    }
                }
                let remaining = 1 - Double(a.scoops) / Double(Conductor.scoopsNeeded)
                let growth = min(1, max(0, (t - 3) / 5)) * remaining
                if t > 22 && t - dt <= 22 {
                    body.contents = WinterArt.noseless
                    let carrot = place(CALayer(), WinterArt.carrot, 19, 6, 5, parent: body)
                    carrot.position = CGPoint(x: 39, y: 46)
                    let fall = CABasicAnimation(keyPath: "position.y")
                    fall.fromValue = 46
                    fall.toValue = 3
                    fall.duration = 0.5
                    carrot.position.y = 3
                    carrot.add(fall, forKey: "nose")
                }
                body.isHidden = growth == 0
                body.setAffineTransform(CGAffineTransform(scaleX: sqrt(growth), y: growth))
                if a.startled > 0 { y += abs(sin(t * 5)) * 20 }
            case .santa:
                let landing = max(0, 1 - t / 4)
                let depart = max(0, (t - 11) / 5)
                x = a.origin.x * (1 - landing) + (travel.minX - 215) * landing + (travel.maxX - a.origin.x + 125) * depart
                y = ground(x) + (landing * landing + depart * depart) * bounds.height * 0.72
                body.setAffineTransform(
                    CGAffineTransform(rotationAngle: t > 4 && t < 10 ? -0.16 + 0.03 * sin(t * 14) : 0))
                if t >= 4 && t - dt < 4 { spray(CGPoint(x: x, y: y)) }
            case .ufo:
                let lift = min(1, max(0, (t - 4) / 4))
                let leave = max(0, (t - 9) / 4)
                x = a.origin.x + leave * (travel.maxX - a.origin.x + 90)
                y = ground(a.origin.x) + 145 + sin(t * 3) * 5 + max(0, 1 - t / 3) * bounds.height + leave * 320
                body.sublayers?[0].opacity = t > 3 && t < 8.5 ? 1 : 0
                body.sublayers?[1].position = CGPoint(x: 61, y: (ground(a.origin.x) - y) * (1 - lift))
                body.sublayers?[1].opacity = Float(1 - lift * lift)
            }
            body.position = CGPoint(x: x, y: y)
            if x < travel.minX - 250 || x > travel.maxX + 250 { a.life = t }
            if a.kind != .snowman { body.opacity = Float(max(0, min(1, (a.life - t) * 2))) }
            visitors[i] = a
        }
    }
}
