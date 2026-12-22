import AppKit
import QuartzCore

enum SnowTool: String, CaseIterable {
    case off = "None", shovel = "Shovel", blower = "Leaf blower", broom = "Broom", melt = "Heat lamp", snowmaker = "Snowmaker", plow = "Plow"
    case flamethrower = "Flamethrower"
}
// Sample the whole swipe so a fast flick still catches flakes between frames.
struct CursorGust {
    private let start: CGPoint
    private let delta: CGVector
    private let lengthSquared: CGFloat
    private let strength: CGFloat

    init?(from start: CGPoint, to end: CGPoint, elapsed: Double) {
        guard elapsed > 0, elapsed < 0.15 else { return nil }
        let dx = end.x - start.x, dy = end.y - start.y
        let distance = hypot(dx, dy)
        let speed = distance / elapsed
        guard speed > 450, distance < 600 else { return nil }
        self.start = start
        delta = CGVector(dx: dx, dy: dy)
        lengthSquared = distance * distance
        strength = min(1500, (speed - 450) * 0.9) / distance
    }

    func wind(at point: CGPoint) -> CGVector {
        let x = point.x - start.x, y = point.y - start.y
        let t = min(1, max(0, (x * delta.dx + y * delta.dy) / lengthSquared))
        let dx = x - t * delta.dx, dy = y - t * delta.dy
        let weight = max(0, 1 - (dx * dx + dy * dy) / (160 * 160))
        let scale = strength * weight * weight
        return CGVector(dx: delta.dx * scale, dy: delta.dy * scale)
    }
}

struct SnowSettings {
    static let sliders: [(String,String,ClosedRange<Double>,Double)] = [
        ("Flurry density","snowDensity",0.25...3,1),
        ("Fall speed","snowFallSpeed",0.35...2.5,1),
        ("Flake size","snowFlakeSize",0.55...2.2,1),
        ("Wind","snowWind",(-95)...95,0),
        ("Drift depth","snowDriftDepth",0...120,64),
        ("Tool size","snowToolSize",18...115,52)
    ]
    var values = SnowSettings.sliders.map { $0.3 }
    var terrain = false, forest = false, carve = true
    var seed = 81, riderCount = 0, cohesion = 2
    var span = 260.0, height = 0.78, speed = 1.0, trailSeconds = 3.4
    var gravity = 420.0, drag = 0.24, gust = 12.0, flutter = 17.0
    var bounce = 0.16, settling = 1.0, force = 1.0
    var style = "Mixed"
    var riderScale = 1.15
    var branchSnow=false, branchCapacity=6
    var branchCatch=0.82,branchShake=76.0,branchRecoil=1.0,spindrift=0.0
    var cursorGust: CursorGust?
    var storm=0.0, sunshine=0.0
    var streaks=0.0,crystals=0.0,crystalScale=1.0
    var tool = SnowTool.shovel
    var holdShift = true
    func caption(_ n:Int) -> String {
        let title = Self.sliders[n].0, value = values[n]
        if n == 3 { return value.rounded() == 0 ? "Wind: calm" : "Wind: \(Int(abs(value).rounded())) \(value < 0 ? "←" : "→")" }
        if n == 4 && value < 2 { return "Drift depth: off" }
        if n >= 4 { return "\(title): \(Int(value.rounded())) pt" }
        return "\(title): \(Int((value*100).rounded()))%"
    }
}

struct SnowField {
    struct Flake { var x:CGFloat, y:CGFloat, speed:CGFloat, radius:CGFloat, phase:CGFloat, drift:CGFloat, vx:CGFloat = 0, lift:CGFloat = 0 }
    struct Grain { var x:CGFloat, y:CGFloat, vx:CGFloat, vy:CGFloat, shade:UInt8, life:CGFloat }
    static let cell:CGFloat = 2.5
    static let rows = 48
    private(set) var size = CGSize.zero
    private(set) var flakes = [Flake]()
    private(set) var airborne = [Grain]()
    private(set) var heights = [Int]()
    private var cells = [UInt8]()
    private var state:UInt64 = 0x192b28e58a195b7
    private var time:CGFloat = 0
    private var parity = false
    private var meltCredit:CGFloat = 0
    private var toolCredit:CGFloat = 0
    var mass: Int { heights.reduce(0,+) + airborne.count + packedSnow.count }
    private var packedSnow = [UInt8]()
    private var crumbleAt = 0.0
    private(set) var ballX: CGFloat = 0
    private(set) var ballAngle: CGFloat = 0
    var ballRadius: CGFloat { Self.cell * sqrt(CGFloat(packedSnow.count) / .pi) }
    var crumbling: Bool { !packedSnow.isEmpty && time >= crumbleAt }
    func shade(_ x:Int,_ y:Int) -> UInt8 { cells[x*Self.rows+y] }
    func height(_ x:Int) -> CGFloat { CGFloat(heights[x])*Self.cell }
    func column(_ x:CGFloat) -> Int { min(heights.count-1,max(0,Int(x/Self.cell))) }
    private mutating func random() -> CGFloat {
        state = state &* 2862933555777941757 &+ 3037000493
        return CGFloat((state >> 40) & 0xFFFFFF) / 16777216
    }
    private mutating func flake(seed:Bool) -> Flake {
        let x = random()*size.width, y = seed ? random()*size.height : size.height+random()*32
        let depth = random()
        return Flake(x:x,y:y,speed:47+depth*95,radius:0.52+depth*1.42,phase:random()*6.28,drift:random()*25-12.5)
    }
    mutating func layout(_ next:CGSize) {
        guard next != size, next.width > 0, next.height > 0 else { return }
        size = next
        let n = max(1,Int(ceil(size.width/Self.cell)))
        packedSnow.removeAll()
        ballAngle = 0
        heights = Array(repeating:0,count:n)
        cells = Array(repeating:0,count:n*Self.rows)
        airborne.removeAll(); flakes.removeAll()
        riders.removeAll(); trails.removeAll(); terrainKey = nil; lastCap = -1; earthMoved = 0;lifted=0;liftCredit=0
    }
    @discardableResult mutating func add(_ grain:UInt8, to x:Int, cap:Int) -> Bool {
        let y = heights[x]
        guard y < min(Self.rows,cap) else { return false }
        cells[x*Self.rows+y] = grain
        heights[x] += 1
        return true
    }
    private mutating func pop(_ x:Int) -> UInt8 {
        heights[x] -= 1
        let i = x*Self.rows+heights[x], grain = cells[i]
        cells[i] = 0
        return grain
    }
    mutating func settle(cohesion:Int = 2) {
        guard heights.count > 1 else { return }
        parity.toggle()
        // One top grain moves sideways and down per pair; sweeping both directions avoids a leftward bias.
        for j in stride(from:parity ? 0 : 1,to:heights.count-1,by:2) {
            let right = j+1
            let dx = heights[j]-heights[right]
            let leftHigher = dx > 0
            let from = leftHigher ? j : right, to = leftHigher ? right : j
            if abs(dx) > cohesion || (cohesion > 1 && abs(dx) == cohesion && shade(from,heights[from]-1) == 1) {
                let g = pop(from)
                _ = add(g,to:to,cap:Self.rows)
            }
        }
    }
    mutating func blast(at x:CGFloat,radius:CGFloat) {
        guard !heights.isEmpty else { return }
        for i in heights.indices {
            let px=(CGFloat(i)+0.5)*Self.cell
            let offset=(px-x)/radius
            guard abs(offset)<1 else { continue }
            let floor=Int(pow(abs(offset),4)*CGFloat(Self.rows))
            while heights[i]>floor {
                let y=height(i)
                let shade=pop(i)
                if airborne.count<1550 && random()<0.08 {
                    let sign:CGFloat=offset<0 ? -1:1
                    airborne.append(Grain(x:px,y:y,vx:sign*(230+random()*450),vy:130+random()*480,shade:shade,life:1.2))
                }
            }
        }
        flakes.removeAll { hypot($0.x-x,$0.y)<radius }
    }
    mutating func rollSnow(from start: CGFloat, to end: CGFloat) {
        guard lastCap > 0, !heights.isEmpty, !crumbling else { return }
        let radius = ballRadius
        if radius > 0 && abs(start - ballX) > radius + 12 { return }
        let from = column(start), to = column(end)
        guard from != to else { return }
        let scoop = 3 + Int(radius / 14)
        for i in stride(from: from, to: to, by: from < to ? 1 : -1) {
            for _ in 0..<min(scoop, heights[i]) { packedSnow.append(pop(i)) }
        }
        guard !packedSnow.isEmpty else { return }
        ballX = end
        ballAngle -= (end - start) / ballRadius
        crumbleAt = time + (ballRadius >= 52 ? 0 : 1.5)
    }

    private mutating func crumble(_ dt: CGFloat) {
        // Fill low spots near the center first, spreading farther as the mound rises.
        let center = column(ballX)
        let remaining = max(dt, crumbleAt + 0.45 - time + dt)
        let count = min(packedSnow.count, Int(ceil(CGFloat(packedSnow.count) * dt / remaining)))
        for _ in 0..<count {
            var target = center, best = Int.max
            for distance in 0..<heights.count {
                if distance >= best { break }
                for i in [center - distance, center + distance] where heights.indices.contains(i) {
                    let score = heights[i] * 2 + distance
                    if heights[i] < Self.rows && score < best { target = i; best = score }
                }
            }
            if best == Int.max { packedSnow.removeAll(); break }
            add(packedSnow.removeLast(), to: target, cap: Self.rows)
        }
        if packedSnow.isEmpty { ballAngle = 0 }
    }

    mutating func scatterSnowball(at point:CGPoint) {
        guard lastCap>0 else { return }
        for _ in 0..<24 where airborne.count<1800 {
            airborne.append(Grain(x:point.x,y:point.y,vx:random()*130-65,vy:random()*95,
                                  shade:UInt8(1+Int(random()*3)),life:3))
        }
    }

    mutating func clearTrack(at x:CGFloat,direction:CGFloat) {
        for i in column(x-8)...column(x+8) where heights[i]>2 && airborne.count<1600 {
            let y=height(i)
            let grain=pop(i)
            airborne.append(Grain(x:CGFloat(i)*Self.cell,y:y,vx:direction*(65+random()*120),
                                  vy:105+random()*115,shade:grain,life:2))
        }
    }

    // Move real grains down both sides of a steep bank instead of painting an
    // avalanche over the scene.  The normal settling pass finishes the fan.
    mutating func avalanche(at point:CGFloat?) {
        guard heights.count>8 else { return }
        let center=point.map(column) ?? heights.indices.max(by:{ heights[$0]<heights[$1] }) ?? heights.count/2
        let radius=min(70,max(12,heights.count/8))
        for offset in 0..<radius {
            let source=min(heights.count-1,max(0,center+(offset%2==0 ? offset/2:-offset/2)))
            guard heights[source]>2 else { continue }
            let direction=source<center ? -1:1
            let destination=min(heights.count-1,max(0,source+direction*(3+offset/5)))
            let count=min(5,max(0,heights[source]-heights[destination]-1))
            for _ in 0..<count {
                let grain=pop(source)
                if !add(grain,to:destination,cap:Self.rows) { _=add(grain,to:source,cap:Self.rows) }
            }
        }
        for _ in 0..<12 { settle(cohesion:1) }
    }
    mutating func clear() {
        packedSnow.removeAll()
        ballAngle = 0
        heights = Array(repeating:0,count:heights.count)
        cells = Array(repeating:0,count:cells.count)
        airborne.removeAll(); riders.removeAll(); trails.removeAll(); earthMoved = 0;lifted=0;liftCredit=0
    }
    mutating func work(_ tool:SnowTool, at p:CGPoint, from prior:CGPoint?, radius:CGFloat, dt:CGFloat, force:CGFloat = 1) {
        guard tool != .off, !heights.isEmpty else { return }
        if tool == .flamethrower {
            let jet=FlameJet(origin:p,radius:radius)
            let lo=column(p.x-jet.reach),hi=column(p.x)
            toolCredit+=dt*force*70
            let layers=Int(toolCredit)
            toolCredit-=CGFloat(layers)
            for i in lo...hi {
                let x=(CGFloat(i)+0.5)*Self.cell
                for _ in 0..<layers {
                    guard heights[i]>0,jet.contains(CGPoint(x:x,y:height(i))) else { break }
                    _=pop(i)
                }
            }
            airborne.removeAll { jet.contains(CGPoint(x:$0.x,y:$0.y)) }
            return
        }
        let a = prior ?? p
        guard min(a.y,p.y) < CGFloat(Self.rows)*Self.cell+radius, max(a.y,p.y) >= -radius else { return }
        let d = CGPoint(x:p.x-a.x,y:p.y-a.y), denominator = d.x*d.x+d.y*d.y
        let side:CGFloat = abs(d.x)>0.35 ? (d.x < 0 ? -1 : 1) : (p.x < size.width/2 ? -1 : 1)
        let lo = column(min(a.x,p.x)-radius), hi = column(max(a.x,p.x)+radius)
        let speed:CGFloat = tool == .blower ? 880 : tool == .melt ? 650 : tool == .broom ? 530 : 760
        toolCredit = min(80,toolCredit+dt*speed*force)
        if tool == .snowmaker {
            let emit = min(Int(toolCredit),max(0,1800-airborne.count))
            for _ in 0..<emit {
                let vx = side*random()*170*sqrt(force)
                let vy = (45+95*random())*sqrt(force)
                let tint = UInt8(1+Int(random()*3))
                airborne.append(Grain(x:p.x,y:max(1,p.y),vx:vx,vy:vy,shade:tint,life:5))
            }
            toolCredit -= CGFloat(emit)
            return
        }
        let candidates = (lo...hi).filter { x in
            guard heights[x] > 0 else { return false }
            let cx = (CGFloat(x)+0.5)*Self.cell, cy = height(x)
            let t = denominator > 0 ? min(1,max(0,((cx-a.x)*d.x+(cy-a.y)*d.y)/denominator)) : 1
            return hypot(cx-a.x-t*d.x,cy-a.y-t*d.y) < radius
        }
        guard !candidates.isEmpty else { return }
        let start = Int(random()*CGFloat(candidates.count))
        var used = 0
        for j in 0..<min(Int(toolCredit),candidates.count*(tool == .shovel ? 3 : 2)) {
            let x = candidates[(j+start)%candidates.count]
            guard heights[x] > 0, airborne.count < 1800 || tool == .melt else { continue }
            let y = height(x), g = pop(x)
            used += 1
            if tool == .melt { continue }
            if tool == .plow {
                let pile = column(p.x + side*(radius*0.82+random()*radius*0.36))
                if !add(g,to:pile,cap:Self.rows) { _ = add(g,to:x,cap:Self.rows) }
                continue
            }
            let h = random()
            let vx:CGFloat, vy:CGFloat
            switch tool {
            case .blower: vx = side*(165+245*h); vy = 46+180*random()
            case .shovel: vx = side*(55+135*h); vy = 100+100*random()
            case .broom: vx = side*(72+100*h); vy = 16+29*random()
            default: continue
            }
            airborne.append(Grain(x:(CGFloat(x)+0.5)*Self.cell,y:y+1,vx:vx*sqrt(force),vy:vy*sqrt(force),shade:g,life:5))
        }
        toolCredit -= CGFloat(used)
    }

    // Rolling terrain is actual granular snow, seeded once for a particular profile.
    // A shovel or Clear Drifts can still remove it. A live color edit never reseeds it.
    struct Terrain: Equatable {
        let enabled: Bool
        let seed: Int
        let depth: Int
        let scale: Double
        let span: Double
    }
    struct Rider {
        var x: CGFloat
        var speed: CGFloat
        var heading: CGFloat
        var y: CGFloat = 0
        var angle: CGFloat = 0
        var distance: CGFloat = 0
        var traveled: CGFloat = 0
        var sled = false
        var visible = false
    }
    struct Track {
        let point: CGPoint
        let time: Double
        let id: Int
        let start: Bool
    }
    private(set) var riders = [Rider]()
    private(set) var trails = [Track]()
    private(set) var earthMoved = 0
    private var snowfallLimits = [Int]()
    private var terrainKey: Terrain?
    private var settleCredit = 0.0
    private var lastCap = -1
    var clock: Double { time }

    func surface(_ point:CGFloat, radius:Int = 2) -> CGFloat {
        guard !heights.isEmpty else { return 0 }
        let center = column(point)
        var sum:CGFloat = 0, weights:CGFloat = 0
        let start = max(0,center-radius)
        let end = min(heights.count-1,center+radius)
        for i in start...end {
            let weight = CGFloat(radius+1-abs(i-center))
            sum += height(i)*weight
            weights += weight
        }
        return sum / weights
    }
    func gradient(_ x: CGFloat) -> CGFloat {
        let a = max(0,x-7), b = min(size.width,x+7)
        return (surface(b,radius:3)-surface(a,radius:3))/max(1,b-a)
    }
    mutating func prepareTerrain(_ settings:SnowSettings, cap:Int) {
        if cap == 0 {
            if lastCap != 0 { clear() }
            lastCap = 0
            terrainKey = nil
            return
        }
        if lastCap > cap {
            for i in heights.indices {
                while heights[i] > cap { _ = pop(i) }
            }
        }
        lastCap = cap
        let key = Terrain(enabled:settings.terrain,seed:settings.seed,depth:cap,scale:settings.height,span:settings.span)
        guard terrainKey != key else { return }
        let needsClear = terrainKey?.enabled == true
        terrainKey = key
        snowfallLimits.removeAll(keepingCapacity:true)
        if needsClear { clear() }
        guard key.enabled else { return }
        let phase = Double(key.seed % 101) * 0.124
        for i in heights.indices {
            let x = (Double(i) + 0.5)*Self.cell
            let f = x/key.span*2*Double.pi + phase
            let mound = 0.56 + 0.28*cos(f) + 0.10*sin(1.91*f+0.54) + 0.06*sin(3.5*f-phase)
            let n = min(cap, max(1,Int((Double(cap)*key.scale*mound).rounded())))
            snowfallLimits.append(min(cap,n+max(2,cap/6)))
            while heights[i] < n {
                let shade = UInt8(1+Int(random()*3))
                _ = add(shade,to:i,cap:cap)
            }
        }
    }
    mutating func ride(dt:CGFloat, settings:SnowSettings) {
        if settings.riderCount == 0 || lastCap == 0 || size.width < 90 {
            if !riders.isEmpty { riders.removeAll(); trails.removeAll() }
            return
        }
        let count = settings.riderCount
        if riders.count > count { riders.removeLast(riders.count-count); trails.removeAll { $0.id >= count } }
        while riders.count < count {
            let i = riders.count
            let x = (Double(i)+0.32) * size.width / CGFloat(count)
            let downhill:CGFloat = gradient(x) > 0 ? -1 : 1
            riders.append(Rider(x:x,speed:24+CGFloat(i%3)*7,heading:downhill))
        }
        if settings.trailSeconds <= 0 {
            if !trails.isEmpty { trails.removeAll() }
        } else {
            if let first = trails.firstIndex(where:{ time - $0.time <= settings.trailSeconds }) {
                if first > 0 { trails.removeFirst(first) }
            } else { trails.removeAll(keepingCapacity:true) }
        }
        for i in riders.indices {
            var rider = riders[i]
            rider.sled = settings.style == "Sledders" || (settings.style == "Mixed" && i%2 == 1)
            let old = rider.x
            let slope = gradient(old)
            let slopeForce = -slope / sqrt(1+slope*slope) * rider.heading
            let terminal = rider.sled ? 108.0 : 145.0
            let acceleration = 27 + slopeForce*225 - rider.speed*0.21 - rider.speed*rider.speed*0.0028
            let step = dt*settings.speed
            rider.speed = max(12, min(terminal,rider.speed+acceleration*step))
            let distance = rider.speed*step
            rider.distance += distance
            rider.traveled += distance
            rider.x += rider.heading*distance
            var discontinuous = !rider.visible
            if rider.x < -10 || rider.x > size.width+10 {
                rider.x = rider.heading > 0 ? 0 : size.width
                discontinuous = true
            }
            rider.y = surface(rider.x,radius:2)
            let incline = atan(gradient(rider.x))
            rider.angle += (incline-rider.angle) * min(1,dt*14)
            rider.visible = rider.y >= 3.2
            if rider.visible && (rider.distance >= 3.5 || discontinuous) {
                if settings.trailSeconds > 0 {
                    trails.append(Track(point:CGPoint(x:rider.x,y:max(0,rider.y-5.5)),time:time,id:i,start:discontinuous))
                }
                if settings.carve && Int(rider.traveled/10) != Int((rider.traveled - rider.distance)/10) {
                    let from = column(rider.x-1*rider.heading)
                    let to = column(rider.x+rider.heading*(9+min(17,rider.speed*0.15)))
                    if from != to && heights[from] > 1 && heights[to] < Self.rows {
                        let grain = pop(from)
                        _ = add(grain,to:to,cap:Self.rows)
                        earthMoved += 1
                    }
                }
                rider.distance = 0
            }
            riders[i] = rider
        }
        if trails.count > 1200 { trails.removeFirst(trails.count-1200) }
    }

    private var liftCredit:CGFloat=0
    private(set) var lifted=0
    /// Transport is conservative at takeoff. Exposed grains are popped from
    /// the same columns that a shovel can reach, then handled by the ordinary
    /// swept particle collisions. A calmer wind stops erosion.
    mutating func scour(wind:CGFloat,amount:CGFloat,dt:CGFloat) {
        guard amount>0,abs(wind)>28,heights.count>=6 else { liftCredit=0;return }
        let force=min(1.4,(abs(wind)-28)/85)
        liftCredit=min(36,liftCredit+dt*amount*force*min(850,size.width*0.45))
        let trials=min(Int(liftCredit),max(0,1800-airborne.count))
        liftCredit-=CGFloat(trials)
        guard trials>0 else { return }
        let direction=wind>0 ? 1 : -1
        for _ in 0..<trials {
            let i=2+Int(random()*CGFloat(heights.count-4))
            let h=heights[i]
            guard h>1 else { continue }
            let over=heights[i-2*direction]
            let lee=heights[i+2*direction]
            guard h>=over && (h>lee || h>over || shade(i,h-1)==1) else { continue }
            let y=height(i)+0.1
            let grain=pop(i)
            let vx=wind*(0.75+random()*0.51)
            let vy=18+random()*54*max(0.3,force)
            airborne.append(.init(x:(CGFloat(i)+0.5)*Self.cell,y:y,vx:vx,vy:vy,shade:grain,life:4))
            lifted+=1
        }
    }

    // Sample the surface gradually. Leave a base that follows the local hills.
    private mutating func thaw(_ warmth: CGFloat, dt: CGFloat, cap: Int) {
        meltCredit += warmth * dt * CGFloat(heights.count * cap) / 240
        while meltCredit >= 1 {
            meltCredit -= 1
            let i = Int(random() * CGFloat(heights.count))
            let normal = snowfallLimits.isEmpty ? cap : snowfallLimits[i]
            if heights[i] > max(1, normal / 3) { _ = pop(i) }
        }
    }

    mutating func tick(_ seconds:Double, settings:SnowSettings, pointer:CGPoint?, prior:CGPoint?,boughs:Boughs?=nil) {
        guard !heights.isEmpty else { return }
        let dt = CGFloat(min(0.065,max(0,seconds)))
        time += dt
        let area=min(190,max(24,size.width*size.height/13000))
        let desired=min(530+Int(2670*settings.storm),max(Int(7*(1-settings.sunshine)),Int(settings.values[0]*area)))
        // Each visible storm flake stands for a small cluster of windblown powder.
        let grains=1+Int((5*settings.storm).rounded())
        while flakes.count < desired { let f = flake(seed:true); flakes.append(f) }
        if flakes.count > desired { flakes.removeLast(flakes.count-desired) }
        let cap = Int(settings.values[4]/Double(Self.cell))
        prepareTerrain(settings,cap:cap)
        if settings.sunshine>0 && cap>0 { thaw(settings.sunshine,dt:dt,cap:cap) }
        if crumbling && dt > 0 { crumble(dt) }
        let wind = CGFloat(settings.values[3])
        let eddy = settings.gust * (0.62*sin(time*0.83) + 0.28*sin(time*1.32+1.9))
        if cap==0,let boughs,boughs.holds>0 { boughs.clear() }
        let forest=(settings.branchSnow && settings.forest && cap>0) ? boughs:nil
        forest?.advance(dt,time:time,wind:wind+eddy,pointer:pointer,settings:settings,into:&airborne)
        if cap>0 && settings.spindrift>0 { scour(wind:wind+eddy,amount:settings.spindrift,dt:dt) }
        for i in flakes.indices {
            var f = flakes[i]
            let previous=CGPoint(x:f.x,y:f.y)
            let ambient = wind + eddy + settings.gust*0.37*sin(f.x*0.009+f.y*0.013+time)
            let sway = f.drift + sin(time*(0.65+0.19*f.radius)+f.phase)*settings.flutter
            // Large flakes respond a little more slowly to a change of wind.
            let response = 1-exp(-dt*(6.5-1.7*f.radius))
            let gust = settings.cursorGust?.wind(at: previous) ?? .zero
            f.vx += (ambient+sway+gust.dx-f.vx)*response
            f.lift += (gust.dy-f.lift)*response
            f.x += f.vx*dt
            let terminal = f.speed*CGFloat(settings.values[1])*(1+0.065*sin(time*1.7+f.phase))
            f.y += (f.lift-terminal)*dt
            f.x = (f.x.truncatingRemainder(dividingBy:size.width)+size.width).truncatingRemainder(dividingBy:size.width)
            let x = column(f.x)
            if forest?.capture(f,from:previous,at:time,settings:settings)==true {
                f=flake(seed:false)
            } else if f.y <= height(x)+f.radius*settings.values[2]*0.5 {
                if cap > 0 {
                    let g = UInt8(1+Int(random()*3))
                    // A loose flake rolls into a nearby pocket before it packs.
                    let direction = f.vx > 0 ? 1 : -1
                    var landing = x
                    if g == 1 {
                        for j in 1...3 {
                            let next = x+direction*j
                            if heights.indices.contains(next) && heights[next] < heights[landing] { landing = next }
                            else { break }
                        }
                    }
                    for j in 0..<grains {
                        let cell=landing+direction*j
                        guard heights.indices.contains(cell) else { break }
                        let normal=snowfallLimits.isEmpty ? cap:snowfallLimits[cell]
                        let limit=normal+Int(Double(cap-normal)*0.72*settings.storm)
                        _ = add(g,to:cell,cap:limit)
                    }
                }
                f = flake(seed:false)
            }
            flakes[i] = f
        }
        if let p = pointer, cap > 0 {
            work(settings.tool,at:p,from:prior,radius:CGFloat(settings.values[5]),dt:dt,force:settings.force)
        } else { toolCredit = 0 }
        var write = 0
        for i in airborne.indices {
            var g = airborne[i]
            g.life -= dt
            guard g.life > 0 else { continue }
            // Sweep no more than one cell at a time so fast blower grains cannot
            // tunnel through a nearby ridge during a slow frame.
            let steps = max(1,min(32,Int(ceil(max(abs(g.vx),abs(g.vy))*dt/Self.cell))))
            let h = dt/CGFloat(steps)
            var landed = false
            for _ in 0..<steps {
                g.vx += ((wind+eddy)*0.30-g.vx)*(1-exp(-settings.drag*h))
                g.vy -= settings.gravity*h
                g.x += g.vx*h
                g.y += g.vy*h
                if g.x < 0 || g.x >= size.width { landed = true; break }
                let x = column(g.x)
                if g.y > height(x) { continue }
                if g.vy > 0 {
                    g.y = height(x)+0.2
                    g.vx *= 0.85
                    continue
                }
                if g.vy < -80 && settings.bounce > 0 && -g.vy*settings.bounce > 18 {
                    g.y = height(x)+0.5
                    g.vy = -g.vy*settings.bounce
                    g.vx *= 0.64
                    continue
                }
                if add(g.shade,to:x,cap:Self.rows) { landed = true; break }
                let direction = g.vx >= 0 ? 1 : -1
                for neighbor in [x+direction,x-direction] where heights.indices.contains(neighbor) {
                    if add(g.shade,to:neighbor,cap:Self.rows) { landed = true; break }
                }
                if landed { break }
                g.y = height(x)+1; g.vy = 10
            }
            if !landed { airborne[write] = g; write += 1 }
        }
        if write < airborne.count { airborne.removeLast(airborne.count-write) }
        ride(dt:dt,settings:settings)
        settleCredit += dt*120*settings.settling
        let sweeps = min(20,Int(settleCredit))
        for _ in 0..<sweeps { settle(cohesion:settings.cohesion) }
        settleCredit -= Double(sweeps)
    }
}
