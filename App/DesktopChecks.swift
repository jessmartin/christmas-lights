import AppKit

enum DesktopChecks {
    static func run() throws {
        let look=Look(["railway":true,"trainCargo":"Mixed","trainCars":5,"trainDirection":"Alternate",
                       "snowfall":true,"stationPosition":0.63,"trainSpeed":180.0])
        let rails=makeRails(look)
        try checkRoute(rails,look)
        try checkPointer(rails)
        try checkHeat(rails)
        try checkCrashes(rails)
        try checkPassengers(look)
        try checkCommuter(look)
        try checkStoryEvent(look)
        try checkWagons(look)
        try checkRepairs(look)
        try checkBreakdown(look)
        try checkShift()
        try checkGlobes()
        try checkElves()
        try checkFoxDen()
        try checkCrossings()
        try checkBuilders(look)
        try checkShoveling(look)
        try checkSnowballFight(look)
        try checkIcicles(look)
        try checkLivingScene(look)
        try checkRollingSnow()
        try checkCursorGust()
        try checkWeather(look,rails[0])
    }

    private static func expect(_ ok:Bool,line:Int = #line) throws {
        if !ok { throw LightError("test","Desktop check failed at line \(line).") }
    }

    private static func makeRails(_ look:Look)->[RailwayView] {
        let screens=[CGRect(x:0,y:0,width:1920,height:1080),CGRect(x:1920,y:0,width:1800,height:1169)]
        return screens.map { screen -> RailwayView in
            let rail=RailwayView(frame:Controller.railFrame(screen,in:screens))
            rail.festive=true
            rail.segments=screens
            rail.docks=[CGRect(x:600,y:0,width:720,height:65)]
            rail.apply(look)
            rail.step(0)
            return rail
        }
    }

    private static func checkRoute(_ rails:[RailwayView],_ look:Look) throws {
        let left=rails[0],right=rails[1]
        try expect(left.frame.width==3720 && right.frame.minX == -1920)
        let route=left.route!
        try expect(left.derail()==nil && right.derail()==nil)
        try expect(route.point(960).y>65 && route.point(3200).y<65)
        try expect(route.point(300).y<65 && route.point(1550).y<65)
        try expect(route.platforms.count==2)
        for trip in 0...1 {
            let plan=TrainRun(route,look,trip:trip)
            var stops=[Int]()
            for t in stride(from:0.0,to:plan.ends,by:0.04) {
                let state=plan.pose(t)
                guard state.atStation else { continue }
                let x=route.sample(plan.distance(0,at:state)).point.x
                let screen=x<1920 ? 0:1
                if stops.last != screen { stops.append(screen) }
            }
            try expect(stops == (trip==0 ? [0,1]:[1,0]))
        }
        print("PASS two station stops in each direction and narrow Dock clearance")
    }

    private static func checkPointer(_ rails:[RailwayView]) throws {
        let left=rails[0],right=rails[1],route=left.route!
        var directions=Set<Double>()
        for _ in 0..<900 {
            autoreleasepool { for r in rails { r.step(0.1) } }
            try expect(left.centers==right.centers)
            let x=left.centers.first!.x
            let direction=left.run!.direction
            if abs(x+direction*160-1920)<10 && directions.insert(direction).inserted {
                for r in rails {
                    let target=route.point(1920+direction*(60*route.scale+16))
                    r.trackPointer=target
                    let light=r.layer!.sublayers!.first{$0.name=="Steam locomotive"}!.sublayers!.first{$0.name=="Warning light"}!
                    var speed=r.state!.speed
                    for _ in 0..<22 {
                        r.step(0.1)
                        try expect(r.state!.speed<speed && light.opacity==0)
                        speed=r.state!.speed
                        if speed==0 { break }
                    }
                    let stopped=r.centers
                    try expect(abs(stopped[0].x-1920)<0.2)
                    for _ in 0..<5 { r.step(0.1) }
                    try expect(light.opacity==0 && r.state!.speed==0)
                    r.step(0.28)
                    try expect(light.opacity==1 && r.centers==stopped)
                    r.step(0.2)
                    try expect(light.opacity==0 && r.centers==stopped)
                    let person=r.layer!.sublayers!.first{$0.name=="Conductor"}!
                    try expect(person.isHidden)
                    for _ in 0..<27 { r.step(0.1) }
                    let cab=person.position.x
                    try expect(!person.isHidden)
                    for _ in 0..<16 { r.step(0.1) }
                    try expect((person.position.x-cab)*direction>75*route.scale)
                    try expect(person.sublayers!.last!.isHidden==false && r.centers==stopped)
                    r.trackPointer=CGPoint(x:target.x,y:target.y+200)
                    for _ in 0..<13 { r.step(0.1) }
                    try expect(person.isHidden && r.centers==stopped)
                    r.step(0.01)
                    try expect(r.state!.speed>0 && r.state!.speed<5 && r.centers != stopped)
                    r.trackPointer=nil
                }
                try expect(left.centers==right.centers)
            }
            if directions.count==2 { break }
        }
        try expect(directions.count==2)
        print("PASS gradual cursor braking, headlight flash, conductor walk, outburst and return before departure in both directions across displays")
    }

    private static func checkHeat(_ rails:[RailwayView]) throws {
        let right=rails[1]
        let screen=CGRect(x:0,y:0,width:1800,height:1169)
        let jet=FlameJet(origin:CGPoint(x:85,y:right.centers[0].y+70),radius:52)
        try expect(right.hitByFlame(jet,within:screen) && !rails[0].hitByFlame(jet,within:screen))
        for rail in rails {
            rail.heatEngine(0.6,heating:true)
            rail.heatEngine(0.5,heating:false)
            try expect(rail.engineHeat==0)
            rail.heatEngine(2.8,heating:true)
            try expect(rail.engineHeat>0.8 && rail.engineHeat<1)
            rail.heatEngine(0.3,heating:true)
            try expect(rail.engineHeat==1)
        }
        print("PASS flame aiming at the display seam, cooldown and sustained heat")
    }

    private static func checkCrashes(_ rails:[RailwayView]) throws {
        for r in rails {
            let bridge=r.layer?.sublayers?.first { $0.name=="Snowbound viaduct" }
            let hit=r.derail()!
            try expect(abs(hit.x-1920)<10 && r.derail()==nil && r.engineHeat==0)
            let before=r.trip
            for _ in 0..<60 { r.step(0.1) }
            try expect(r.trip==before+1 && r.vehicles==6)
            try expect(bridge != nil && bridge?.superlayer === r.layer)
            let layers=r.layer?.sublayers ?? []
            try expect(!layers.contains { $0.name=="Freight" || $0.zPosition==12 })
            let loads=layers.flatMap { $0.sublayers ?? [] }.filter { $0.name=="Freight" }
            try expect((loads.count==10 || loads.count==8) && loads.allSatisfy { $0.superlayer?.opacity==1 })
        }
        print("PASS continuous east/west crossing, Dock rise, seam collision, recovery")
        for r in rails {
            let entering=r.centers
            try expect(!r.readyForCrash && r.derail()?.x==entering[0].x && r.centers==entering)
            for _ in 0..<60 { r.step(0.1) }
            for _ in 0..<600 {
                if let index=r.impactCar,index>0 { break }
                r.step(0.1)
            }
            let exiting=r.centers
            let index=r.impactCar!
            try expect(index>0 && r.derail()?.x==exiting[index].x && r.centers==exiting)
        }
        print("PASS crash stays on the entering engine or a visible trailing car without jumping to a station")
    }

    private static func checkShift() throws {
        var shift=ToolShift()
        try expect(!shift.active(now:0,held:true,keyboardIdle:5))
        try expect(!shift.active(now:0.2,held:true,keyboardIdle:5))
        try expect(!shift.active(now:0.4,held:true,keyboardIdle:0.1))
        try expect(!shift.active(now:1,held:true,keyboardIdle:0.3))
        try expect(shift.active(now:2,held:true,keyboardIdle:1.3))
        try expect(!shift.active(now:2.1,held:true,keyboardIdle:0.01))
        try expect(!shift.active(now:3.5,held:false,keyboardIdle:1.4))
        try expect(!shift.active(now:4,held:true,keyboardIdle:1.9))
        print("PASS Shift tap, recent typing, deliberate hold and release")
    }

    private static func checkBreakdown(_ look:Look) throws {
        let rails=makeRails(look)
        for _ in 0..<300 {
            if rails.allSatisfy({ $0.canBreakDown }) { break }
            for rail in rails { rail.step(0.05) }
        }
        for rail in rails {
            try expect(rail.canBreakDown)
            rail.breakDown()
            rail.step(0.05)
            try expect(!rail.readyForCrash && rail.layer!.sublayers!.contains { $0.name=="Soot" })
            for _ in 0..<85 { rail.step(0.05) }
            let stopped=rail.centers
            try expect(rail.state?.speed==0)
            for _ in 0..<70 { rail.step(0.05) }
            let worker=rail.layer!.sublayers!.first { $0.name=="Conductor" }!
            let tools=worker.sublayers!.flatMap { $0.sublayers ?? [] }
            try expect(!worker.isHidden && tools.contains { $0.name=="Spanner" && !$0.isHidden })
            try expect(rail.centers==stopped && worker.sublayers!.last!.isHidden)
            for _ in 0..<111 { rail.step(0.05) }
            try expect(worker.isHidden && rail.centers==stopped)
            for _ in 0..<45 { rail.step(0.05) }
            try expect(rail.breakdown==nil && rail.centers != stopped && rail.state!.speed>0)
            try expect(!rail.layer!.sublayers!.contains { $0.name=="Soot" })
        }
        try expect(rails[0].centers==rails[1].centers)
        print("PASS synchronized breakdown, soot, roadside repair and departure")
    }

    private static func checkPassengers(_ look:Look) throws {
        let rail=makeRails(look)[0]
        func windows()->[CALayer] {
            let station=rail.layer!.sublayers!.first { $0.name=="Clock station" }!
            return station.sublayers!.filter { $0.name=="Waiting passenger" }
        }
        let before=windows().map(\.isHidden)
        rail.trigger(.passengers)
        let coach=rail.layer!.sublayers!.first { $0.name=="Holiday car 1" }!
        let seats=coach.sublayers!.filter { $0.name=="Coach passenger" }
        let walkers=rail.layer!.sublayers!.filter { $0.name=="Boarding passenger" }
        try expect(before.count==2 && windows().map(\.isHidden)==before)
        try expect(seats.map(\.isHidden)==before.map { !$0 })
        for _ in 0..<350 {
            rail.step(0.1)
            if walkers.filter({ !$0.isHidden }).count==2 { break }
        }
        try expect(rail.canLeave && walkers.filter({ !$0.isHidden }).count==2)
        for _ in 0..<70 where rail.canLeave { rail.step(0.1) }
        let after=windows().map(\.isHidden)
        try expect(after==before.map { !$0 } && seats.map(\.isHidden)==before)
        try expect(walkers.allSatisfy { $0.isHidden })
        rail.docks=[]
        rail.step(0)
        try expect(windows().map(\.isHidden)==after)
        let trip=rail.trip
        for _ in 0..<800 where rail.trip==trip { rail.step(0.1) }
        try expect(rail.trip==trip+1 && windows().map(\.isHidden)==after)
        rail.trigger(.train)
        try expect(windows().map(\.isHidden)==after)
        try expect(rail.derail() != nil && windows().map(\.isHidden)==after)
        for _ in 0..<60 { rail.step(0.1) }
        try expect(windows().map(\.isHidden)==after)
        print("PASS station occupants persist through cargo changes, Dock updates and crash recovery")
    }

    private static func checkCommuter(_ look:Look) throws {
        let route=RailRoute(CGSize(width:1440,height:900),look)
        let plan=TrainRun(route,look,trip:0),passengers=StationPassengers()
        let scene=CALayer(),depot=CALayer(),coach=CALayer()
        scene.addSublayer(depot)
        scene.addSublayer(coach)
        depot.position=route.point(route.platforms[0])
        passengers.mount([depot],scale:route.scale,seed:12)
        let person=scene.sublayers!.first { $0.name=="Commuter" }!
        func wait(_ dt:Double) {
            passengers.updateCommuter(dt,elapsed:plan.arrival-6,plan:plan,rail:route,closed:[])
        }
        func stop(_ t:Double) {
            passengers.step(plan.pose(t),elapsed:t,plan:plan,rail:route,closed:[])
        }
        passengers.load(scene:scene,depots:[depot],coach:coach,plan:plan,seed:3,demo:false,rebuilding:false)
        for seat in coach.sublayers! { seat.isHidden=true }
        wait(590)
        try expect(person.isHidden)
        wait(311)
        wait(5)
        let platform=person.position.x
        wait(70)
        try expect(!person.isHidden && person.position.x==platform && person.opacity==1)
        for full in [true,false] {
            passengers.load(scene:scene,depots:[depot],coach:coach,plan:plan,seed:3,demo:false,rebuilding:false)
            let seats=coach.sublayers!
            for seat in seats { seat.isHidden = !full }
            stop((plan.arrival+plan.departure)/2)
            try expect(person.isHidden != full)
            stop(plan.departure+0.1)
            wait(1)
            try expect(person.isHidden != full)
            if !full { try expect(!seats[0].isHidden && (seats[0].contents as AnyObject?) === (person.contents as AnyObject?)) }
        }
        wait(590)
        try expect(person.isHidden)
        print("PASS rare commuter waits through a full train, boards an open seat and stays away")
    }

    private static func checkStoryEvent(_ look:Look) throws {
        let rails=makeRails(look)
        for x in [2800.0,960.0] {
            for rail in rails { rail.trigger(.story,storyX:x) }
            for _ in 0..<45 { for rail in rails { rail.step(0.1) } }
            try expect(rails[0].centers==rails[1].centers)
            for rail in rails {
                let bubble=rail.layer!.sublayers!.first { $0.name=="Platform story" }
                try expect(bubble?.isHidden==false && bubble?.opacity==1 && abs(bubble!.position.x-x)<500)
            }
            for _ in 0..<45 { for rail in rails { rail.step(0.1) } }
            try expect(!rails[0].layer!.sublayers!.contains { $0.name=="Platform story" })
        }
        print("PASS on-demand stories play at the selected display and clear on departure")
    }

    private static func checkWagons(_ look:Look) throws {
        let rails=makeRails(look)
        for rail in rails {
            rail.trigger(.passengers)
            for _ in 0..<35 { rail.step(0.1) }
            let scene=rail.layer!
            let coach=scene.sublayers!.first { $0.name=="Holiday car 1" }!
            let rider=coach.sublayers!.first { $0.name=="Through passenger" }!
            let point=rider.convert(CGPoint(x:9,y:15),to:scene)
            let jet=FlameJet(origin:CGPoint(x:point.x+16,y:point.y+8.25),radius:10)
            rail.heatWagons(jet,dt:0.1,screen:rail.bounds)
            try expect(rider.isHidden)
            let escape=scene.sublayers!.first { $0.name=="Escaping rider" }
            try expect(escape != nil)
            for _ in 0..<12 { rail.step(0.1) }
            try expect(escape!.position.y>point.y)
            for _ in 0..<12 { rail.step(0.1) }
            try expect(escape!.superlayer==nil && rider.isHidden)
        }
        let scene=CALayer(),car=CALayer(),heat=WagonHeat(),passengers=StationPassengers()
        scene.addSublayer(car)
        let items:[CALayer]=[FestiveCargo.gingerbread,.candy,.ornament,.snowman,.deer,.fir,.gifts].map { kind in
            let item=CALayer()
            item.bounds=CGRect(x:0,y:0,width:35,height:45)
            item.position=CGPoint(x:60,y:45)
            item.contents=kind.art()
            car.addSublayer(item)
            heat.register(item,cargo:kind)
            return item
        }
        let jet=FlameJet(origin:CGPoint(x:124,y:78),radius:40)
        heat.apply(jet,dt:0.7,in:scene,screen:rails[0].bounds,passengers:passengers)
        try expect((items[0].contents as AnyObject?) !== FestiveCargo.gingerbread.art())
        try expect(items[1...3].allSatisfy { $0.frame.height<6 && abs($0.frame.minY-22.5)<0.01 })
        try expect(items[4].isHidden)
        for _ in 0..<10 { heat.step(0.1,rail:rails[0].route!,direction:1,snow:nil,offset:0) }
        try expect(scene.sublayers!.last!.position.y>150)
        let fir=items[5],gifts=items[6]
        try expect(fir.sublayers?.isEmpty != false)
        try expect(gifts.sublayers?.contains { $0.name=="Burning" }==true)
        heat.apply(jet,dt:0.5,in:scene,screen:rails[0].bounds,passengers:passengers)
        try expect((items[0].contents as AnyObject?) === FestiveCargo.gingerbread.toasted(4))
        heat.apply(jet,dt:0.4,in:scene,screen:rails[0].bounds,passengers:passengers)
        try expect(items[0].animation(forKey:"crumble") != nil)
        for _ in 0..<17 { heat.step(0.1,rail:rails[0].route!,direction:1,snow:nil,offset:0) }
        try expect(gifts.sublayers?.isEmpty != false && gifts.animation(forKey:"crumble") != nil)
        try expect((fir.contents as AnyObject?) === FestiveCargo.fir.art() && fir.animation(forKey:"crumble")==nil)
        print("PASS gingerbread blackens and gifts burn while firs stay intact")
        heat.clear()
        try expect(scene.sublayers!.count==1)
        var stories=0,replies=0
        for seed in 0..<100 {
            guard let story=PlatformStory(seed:seed,dwell:4,boarding:items[0],arriving:items[1]) else { continue }
            stories+=1
            story.update(0.3,scale:1)
            let bubble=car.sublayers!.last!
            try expect(bubble.name=="Platform story" && !bubble.isHidden)
            let first=bubble.contents as AnyObject?
            story.update(0.6,scale:1)
            if first !== (bubble.contents as AnyObject?) { replies+=1 }
            story.remove()
            try expect(bubble.superlayer==nil)
        }
        try expect((10...35).contains(stories) && replies>0 && replies<stories)
        print("PASS hot cargo, passenger escapes, flying reindeer and occasional platform stories")
    }

    private static func checkRepairs(_ look:Look) throws {
        let rail=makeRails(look)[0]
        rail.callTrain()
        let hit=rail.derail()
        try expect(hit != nil)
        func repairs()->[CALayer] {
            (rail.layer?.sublayers ?? []).flatMap { $0.sublayers ?? [] }.filter { $0.name=="Station repairs" }
        }
        try expect(repairs().count==1 && repairs()[0].sublayers!.allSatisfy { $0.isHidden })
        for _ in 0..<90 { rail.step(0.1) }
        try expect(repairs().count==1 && repairs()[0].sublayers!.allSatisfy { !$0.isHidden })
        var visited=[Int]()
        for _ in 0..<380 {
            rail.step(0.1)
            if rail.trip==1 && rail.state!.atStation {
                let station=rail.centers[0].x<1920 ? 0:1
                if visited.last != station { visited.append(station) }
            }
        }
        try expect(visited==[1] && repairs().isEmpty)
        for _ in 0..<650 {
            rail.step(0.1)
            if rail.state!.atStation && rail.centers[0].x<1920 {
                print("PASS damage, delayed repair crew, bypass, other station service and reopening")
                return
            }
        }
        throw LightError("test","Train failed to stop at the repaired station.")
    }

    private static func checkGlobes() throws {
        var field=SnowField()
        field.layout(CGSize(width:900,height:400))
        for i in field.heights.indices { for _ in 0..<32 { field.add(1,to:i,cap:48) } }
        let globes=SnowGlobes(frame:CGRect(x:0,y:0,width:900,height:400))
        globes.configure(size:globes.bounds.size,seed:0)
        globes.step(0.04,field:field,storm:0)
        let bodies=globes.layer!.sublayers!.filter { $0.contents != nil }
        try expect(bodies.count==1)
        let initial=bodies[0].position
        let center=bodies[0].convert(CGPoint(x:66,y:86),to:globes.layer)
        globes.track(center,now:0)
        globes.track(CGPoint(x:center.x+21,y:center.y),now:0.1)
        try expect(!globes.shaking)
        globes.track(center,now:0.2)
        try expect(globes.shaking)
        print("PASS a cursor reversal shakes the globe and a single pass does not")
        var melted=field
        let nozzle=CGPoint(x:440,y:115)
        for _ in 0..<30 { melted.work(.flamethrower,at:nozzle,from:nil,radius:50,dt:1.0/60) }
        try expect(melted.height(melted.column(340))<60 && melted.height(melted.column(480))==80)
        try expect(melted.airborne.isEmpty)
        print("PASS flamethrower melts only the aimed portion of the snowbank")
        var cleared=field
        cleared.blast(at:initial.x,radius:245)
        globes.step(0.04,field:cleared,storm:0)
        try expect(initial.y-bodies[0].position.y>70)
        globes.step(0.04,field:field,storm:0)
        try expect(bodies[0].position==initial)
        print("PASS single globe tracks clearing and rebuilding the snowbank")
        field.blast(at:450,radius:245)
        try expect(field.height(field.column(450))==0 && field.height(10)==80 && !field.airborne.isEmpty)
        print("PASS local snow clearing and airborne debris")
    }

    private static func checkLivingScene(_ look:Look) throws {
        try expect(LivingWorld.daylight(at:12)==1 && LivingWorld.daylight(at:0)==0)
        try expect(LivingWorld.daylight(at:5)<LivingWorld.daylight(at:7))
        let front=DesktopWeather(look.snow,time:20,automatic:false,manualStart:0)
        let left=front.frontDelay(x:0,width:3720,screen:1920)
        let right=front.frontDelay(x:-1920,width:3720,screen:1800)
        try expect(front.snow.values[3]>0 ? left<right:right<left)
        for event in [DesktopEvent.deer,.fallenTree] {
            let rails=makeRails(look)
            for rail in rails { rail.trigger(event) }
            var stopped=false,resumed=false
            for _ in 0..<800 {
                for rail in rails { rail.step(0.05) }
                try expect(rails[0].centers==rails[1].centers)
                let r=rails[0]
                if r.state?.speed==0 && r.state?.phase=="rolling" { stopped=true }
                if stopped && (r.state?.speed ?? 0)>0 && r.availableForEncounter { resumed=true;break }
            }
            try expect(stopped && resumed)
        }
        print("PASS daylight, moving fronts and synchronized braking and recovery for deer and fallen trees")
    }

    private static func checkElves() throws {
        let look=Look(["forest":true,"terrain":true,"snowfall":true,"snowDriftDepth":120])
        let hill=Hillside()
        var field=SnowField()
        field.layout(CGSize(width:900,height:420))
        hill.setup(size:field.size,look:look)
        try expect(!hill.sendElves(on:field))
        let snow=look.snow
        func advance(_ seconds:Int) {
            for _ in 0..<(seconds*20) {
                field.tick(0.05,settings:snow,pointer:nil,prior:nil,boughs:hill.boughs)
                hill.update(field:field,configuration:snow)
            }
        }
        advance(7)
        let count=hill.visibleTrees
        try expect(hill.sendElves(on:field) && !hill.sendElves(on:field))
        advance(6)
        try expect(hill.visiting && hill.visibleTrees==count)
        advance(6)
        try expect(!hill.visiting && hill.visibleTrees==count-1)
        advance(61)
        try expect(hill.visibleTrees==count)
        print("PASS parachute landing, single cut, escape and regrowth")
    }

    private static func checkFoxDen() throws {
        let look=Look(["railway":true,"railBridge":true,"railHeight":24,"railRise":0.56,
                       "snowfall":true,"terrain":true,"snowDriftDepth":120,"snowTool":"Shovel"])
        for (i,rail) in makeRails(look).enumerated() {
            let frame=CGRect(x:0,y:0,width:rail.segments[i].width,height:900)
            let world=LivingWorld(frame:frame),snow=SnowCanvas(frame:frame),lights=Lights(frame:frame)
            world.apply(look)
            snow.look=look
            try expect(FoxDen(rail:rail,snow:snow,east:true)==nil)
            snow.step(0.05,settings:look.snow)
            var weather=look.snow
            func step(_ point:CGPoint?=nil,tool:CGPoint?=nil) {
                world.observe(pointer:point)
                world.step(0.1,snow:snow,rail:rail,lights:lights,weather:weather,toolPointer:tool)
            }
            step()
            world.trigger(.fox)
            let fox=world.layer!.sublayers!.first { $0.name=="fox" }!
            func burrow()->CALayer? { world.layer!.sublayers!.first { $0.name=="Fox burrow" } }
            for _ in 0..<500 where burrow()==nil { step() }
            try expect(burrow() != nil)
            for _ in 0..<36 { step() }
            for _ in 0..<59 { world.step(10,snow:snow,rail:rail,lights:lights,weather:weather) }
            try expect(burrow() != nil)
            let x=fox.position.x
            let span=(x-rail.frame.minX)/rail.route!.spanWidth
            try expect(abs(span-floor(span)-0.5)<0.001 && fox.position.y<5)
            let left=CGPoint(x:x-10,y:10),right=CGPoint(x:x+10,y:10)
            step(CGPoint(x:x-50,y:10))
            step(CGPoint(x:x-68,y:10))
            step(left)
            step(right)
            for _ in 0..<12 { step() }
            try expect(burrow() != nil && fox.position.x==x)
            if i==0 {
                step(left)
                step(right)
                step(left)
            } else {
                snow.step(0.05,settings:look.snow,pointer:right)
                step(tool:right)
            }
            for _ in 0..<12 { step() }
            try expect(burrow()==nil && abs(fox.position.x-x)>15)
            for _ in 0..<250 where world.hasFox { step() }
            try expect(!world.hasFox)
            if i==0 {
                weather.tool = .snowmaker
                world.trigger(.fox)
                for _ in 0..<500 where burrow()==nil { step() }
                for _ in 0..<35 { step() }
                let center=burrow()!.position.x
                for dx:CGFloat in [-10,10,-10] { step(tool:CGPoint(x:center+dx,y:10)) }
                for _ in 0..<12 { step() }
                try expect(burrow()==nil)
            }
        }
        print("PASS fox naps between bridge columns on either display and wakes to a shake or shovel")
    }

    private static func checkCrossings() throws {
        let look = Look(["railway":false,"snowfall":true])
        let screens = [CGRect(x:0,y:0,width:800,height:600), CGRect(x:800,y:0,width:1000,height:700)]
        let stages = screens.map { screen in
            let stage = HolidayStage(frame:CGRect(origin:.zero,size:screen.size),desktop:true)
            stage.rail.frame = Controller.railFrame(screen,in:screens)
            stage.rail.segments = screens
            stage.apply(look)
            return stage
        }
        func step(_ seconds: Double) {
            for s in stages {
                s.world.step(seconds,snow:s.snow,rail:s.rail,lights:s.lights,weather:look.snow)
            }
            for s in stages { s.world.drawVisitors(from:s.snow.hillside) }
        }
        for s in stages { s.world.connect(s,to:stages) }
        step(0)
        let left = stages[0].world, right = stages[1].world
        right.visitFox(east:true)
        right.trigger(.snowmen)
        step(13)
        let scene = left.layer!.sublayers!.first { $0.name == "Snowman scene" }!
        try expect(scene.sublayers?.contains { $0.name == "builder" && $0.position.x > 0 } == true)
        step(827.0/38 - 13)
        func fox(_ world: LivingWorld) -> CALayer? { world.layer?.sublayers?.first { $0.name == "fox" } }
        try expect(abs((fox(left)?.position.x ?? 0) - 800) < 0.01 && abs(fox(right)!.position.x) < 0.01)
        step(24)
        let spot = fox(right)!.position.x
        try expect(fox(left) == nil && (200...800).contains(spot))
        step(300)
        try expect(fox(right)?.position.x == spot)
        step(610)
        step(1)
        step(1)
        step(15)
        step(0.1)
        try expect(!right.hasFox && fox(left) == nil)
        print("PASS westbound builder, eastbound fox at seam, surface nap and departure")
    }

    private static func checkBuilders(_ look:Look) throws {

        let frame=CGRect(x:0,y:0,width:1920,height:900)
        let world=LivingWorld(frame:frame),snow=SnowCanvas(frame:frame),lights=Lights(frame:frame)
        let rail=makeRails(look)[0]
        world.apply(look)
        func advance(_ seconds:Double) {
            world.step(seconds,snow:snow,rail:rail,lights:lights,weather:look.snow)
        }
        advance(0)
        world.trigger(.snowmen)
        let scene=rail.layer!.sublayers!.first { $0.name=="Snowman scene" }!
        let builders=scene.sublayers!.filter { $0.name=="builder" }
        try expect(builders.count==2)
        advance(8)
        let start=builders.map { $0.position.x }
        advance(3)
        try expect(builders[0].position.x<start[0]-300 && builders[1].position.x>start[1]+300)
        try expect(builders.allSatisfy { $0.opacity==1 })
        advance(5)
        advance(0.1)
        try expect(builders.allSatisfy { $0.superlayer==nil })
        try expect(scene.sublayers!.contains { $0.name=="snowman" && !$0.isHidden })
        print("PASS both builders run offscreen and leave the snowman behind")
    }

    private static func checkShoveling(_ look:Look) throws {
        for direction in ["Eastbound","Westbound"] {
            let rails=makeRails(Look(look.values.merging(["trainDirection":direction,"stationPosition":0.49]) { _,new in new }))
            let rail=rails[1]
            let frame=CGRect(x:0,y:0,width:1800,height:900)
            let world=LivingWorld(frame:frame),snow=SnowCanvas(frame:frame),lights=Lights(frame:frame)
            world.apply(look)
            func animate(_ dt:Double) {
                world.step(dt,snow:snow,rail:rail,lights:lights,weather:look.snow)
            }
            animate(0)
            world.trigger(.snowmen)
            animate(9)
            let figure=rail.layer!.sublayers!.first { $0.name=="Conductor" }!
            let scene=rail.layer!.sublayers!.first { $0.name=="Snowman scene" }!
            let snowman=scene.sublayers!.first { $0.name=="snowman" }!
            let station=rail.layer!.sublayers!.last { $0.name=="Clock station" }!
            let wagon=rail.layer!.sublayers!.first { $0.name=="Holiday car 1" }!
            try expect(abs(scene.convert(snowman.position,to:rail.layer).x-station.position.x)<0.1)
            try expect(scene.zPosition>station.zPosition && scene.zPosition<wagon.zPosition)
            var strokes=Set<Int>(),departed=false
            for _ in 0..<500 {
                var obstacles=[CGFloat]()
                world.forEachSnowman { obstacles.append($0-rail.frame.minX) }
                for copy in rails {
                    copy.snowmen=obstacles
                    copy.step(0.1)
                }
                animate(0.1)
                try expect(rail.centers==rails[0].centers)
                if let job=rail.shoveling {
                    try expect(rail.state?.speed==0 && job.x==snowman.position.x-rail.frame.minX)
                    if job.scoops>0 {
                        try expect(!figure.isHidden && abs(figure.position.x-job.x)<45)
                        strokes.insert(job.scoops)
                    }
                }
                if !strokes.isEmpty && rail.state!.speed>0 {
                    try expect(figure.isHidden && snowman.superlayer==nil)
                    departed=true
                    break
                }
            }
            try expect(departed && strokes.count==Conductor.scoopsNeeded)
        }
        print("PASS snowman in front of station, synchronized shoveling and departure in both directions")
    }

    private static func checkSnowballFight(_ look:Look) throws {
        let frame=CGRect(x:0,y:0,width:1200,height:800)
        let world=LivingWorld(frame:frame),snow=SnowCanvas(frame:frame),lights=Lights(frame:frame)
        let rail=makeRails(look)[0]
        world.apply(look)
        snow.step(0.05,settings:look.snow)
        let target=CGPoint(x:900,y:450)
        func step(_ point:CGPoint,_ frames:Int=1) {
            world.observe(pointer:point)
            for _ in 0..<frames { world.step(0.02,snow:snow,rail:rail,lights:lights,weather:look.snow) }
        }
        step(target)
        world.trigger(.snowball)
        let scene=rail.layer!.sublayers!.first { $0.name=="Snowman scene" }!
        let elf=scene.sublayers!.first { $0.name=="fighter" }!
        func ball()->CALayer? { scene.sublayers!.first { $0.name=="Snowball" } }
        step(target,212)
        try expect(ball() != nil)
        // A distant flick leaves the ball to fall, bounce and scatter into the snow.
        step(CGPoint(x:1100,y:560))
        step(target,60)
        try expect(ball() != nil && ball()!.position.y<target.y)
        var rose=false
        for _ in 0..<82 {
            let previous=ball()?.position.y
            step(target)
            if let previous,let y=ball()?.position.y,y>previous { rose=true }
        }
        try expect(rose && ball()==nil && elf.superlayer != nil && !snow.model.airborne.isEmpty)
        step(target,98)
        try expect(ball() != nil)
        step(CGPoint(x:975,y:450))
        step(target,8)
        try expect(ball()!.position.x>target.x+80)
        step(target,100)
        try expect(ball()==nil && elf.superlayer != nil)
        step(target,108)
        try expect(ball() != nil && ball()!.position.y<target.y)
        let aimed=CGPoint(x:target.x-14,y:target.y-9)
        step(CGPoint(x:target.x-5,y:target.y))
        step(aimed)
        try expect(elf.superlayer != nil)
        step(aimed,40)
        try expect(elf.superlayer==nil && ball()==nil)
        print("PASS snowball fall, bounce, snow deposits, misdirected return and assisted late hit")
    }

    private static func checkIcicles(_ look:Look) throws {
        let frame=CGRect(x:0,y:0,width:1800,height:900)
        let world=LivingWorld(frame:frame),snow=SnowCanvas(frame:frame),lights=Lights(frame:frame)
        let rail=makeRails(look)[1]
        world.apply(Look(look.values.merging(["lightsEdgeMask":15]) { _,new in new }))
        func move(_ p:CGPoint?,tool:Bool=false) {
            world.observe(pointer:tool ? nil:p)
            world.step(0.04,snow:snow,rail:rail,lights:lights,weather:look.snow,toolPointer:tool ? p:nil)
        }
        for parent in [world.layer!,rail.layer!] {
            move(nil)
            let row=parent.sublayers!.filter { $0.name=="Icicle" }
            try expect(row.count>=2)
            let item=row[0],bridge=parent===rail.layer
            let x=item.frame.midX+(bridge ? rail.frame.minX:0)
            let left=CGPoint(x:x-10,y:item.frame.midY),right=CGPoint(x:x+10,y:item.frame.midY)
            move(left,tool:bridge)
            move(right,tool:bridge)
            try expect(item.animation(forKey:"drop")==nil)
            move(left,tool:bridge)
            try expect(item.animation(forKey:"drop") != nil && row[1].animation(forKey:"drop")==nil)
        }
        print("PASS cursor reversal drops only the shaken icicle on the upper edge and second display bridge")
    }

    private static func checkRollingSnow() throws {
        var field = SnowField()
        field.layout(CGSize(width: 1200, height: 800))
        var settings = SnowSettings()
        settings.values[0] = 0
        settings.values[1] = 0
        settings.values[4] = 120
        func advance(_ frames: Int) {
            for _ in 0..<frames { field.tick(0.05, settings: settings, pointer: nil, prior: nil) }
        }
        advance(1)
        for i in field.heights.indices {
            for _ in 0..<20 { field.add(2, to: i, cap: 48) }
        }
        advance(2)
        let mass = field.mass
        for x in stride(from: 100, to: 460, by: 20) {
            field.rollSnow(from: CGFloat(x), to: CGFloat(x + 20))
        }
        try expect(field.ballRadius > 30 && field.surface(200) < 50 && field.mass == mass)
        advance(20)
        try expect(!field.crumbling && field.ballRadius > 0)
        advance(22)
        try expect(field.ballRadius == 0 && field.surface(460) > 55 && field.mass == mass)
        for x in stride(from: 1150, to: 10, by: -20) {
            field.rollSnow(from: CGFloat(x), to: CGFloat(x - 20))
        }
        try expect(field.crumbling && field.ballRadius >= 52)
        advance(12)
        try expect(field.ballRadius == 0 && field.mass == mass)
        print("PASS rolling beyond 250 points, picking up snow and returning it after a pause or collapse")
    }

    private static func checkCursorGust() throws {
        var settings=SnowSettings()
        var calm=SnowField()
        calm.layout(CGSize(width:1200,height:800))
        calm.tick(0,settings:settings,pointer:nil,prior:nil)
        let i=calm.flakes.firstIndex { (250...950).contains($0.x) && (300...500).contains($0.y) }!
        let flake=calm.flakes[i]
        let start=CGPoint(x:flake.x-180,y:flake.y-180)
        let end=CGPoint(x:flake.x+180,y:flake.y+180)
        try expect(CursorGust(from:start,to:CGPoint(x:start.x+4,y:start.y),elapsed:0.02)==nil)
        var swept=calm
        settings.cursorGust=CursorGust(from:start,to:end,elapsed:0.05)
        swept.tick(0.05,settings:settings,pointer:nil,prior:nil)
        settings.cursorGust=nil
        calm.tick(0.05,settings:settings,pointer:nil,prior:nil)
        try expect(swept.flakes[i].x>calm.flakes[i].x+5 && swept.flakes[i].y>flake.y)
        try expect(swept.flakes.contains { $0.lift==0 })
        for _ in 0..<40 { swept.tick(0.05,settings:settings,pointer:nil,prior:nil) }
        try expect(swept.flakes[i].lift<1)
        print("PASS fast swipe lifts nearby flakes along the path, then fades")
    }

    private static func checkWeather(_ look:Look,_ left:RailwayView) throws {
        var storms=0,previous=false, sunny=false
        for time in stride(from:0.0,to:86400.0,by:5) {
            let weather=DesktopWeather(look.snow,time:time,automatic:true,manualStart:nil)
            if weather.snow.sunshine>0 {
                let hour=Calendar.current.component(.hour,from:Date(timeIntervalSinceReferenceDate:time))
                try expect((7..<17).contains(hour) && weather.snow.storm==0)
                sunny=true
            }
            if weather.snow.storm>0 && !previous { storms+=1 }
            previous=weather.snow.storm>0
        }
        try expect(storms==16 && sunny)
        var forecast=StationForecast()
        for (time,index) in [(0.0,2),(180.0,1),(280.0,0)] {
            forecast.update(look.snow,time:time,automatic:false,manualStart:260)
            try expect(forecast.icons[index] == .blizzard)
            left.forecastImage=forecast.image
            let signs=left.layer!.sublayers!.filter { $0.name=="Station forecast" && $0.contents != nil }
            try expect(signs.count==2)
        }
        print("PASS blizzard forecast advances across both station signs")
        let peak=DesktopWeather(look.snow,time:20,automatic:false,manualStart:0)
        try expect(peak.snow.storm==1 && abs(peak.snow.values[3])>200)
        print("PASS manual storm and simulated 24-hour cycle")
        var bank=SnowField()
        bank.layout(CGSize(width:1920,height:1050))
        var heavy=peak.snow
        heavy.values[4]=120
        heavy.terrain=true
        bank.tick(0,settings:heavy,pointer:nil,prior:nil)
        bank.clear()
        for _ in 0..<300 { bank.tick(1.0/60,settings:heavy,pointer:nil,prior:nil) }
        let depth=Double(bank.heights.reduce(0,+))*SnowField.cell/Double(bank.heights.count)
        try expect(depth>50 && bank.flakes.count>2500 && bank.heights.max()!<=SnowField.rows)
        print("PASS peak storm after 5s from bare ground:",bank.flakes.count,"flakes, mean depth",depth)
        var calm=look.snow
        calm.values[4]=120
        calm.terrain=true
        forecast.update(calm,time:20,automatic:false,manualStart:nil,sunStart:0)
        try expect(forecast.icons.first == .sun)
        var thawed=bank
        for i in 0..<1500 {
            let weather=DesktopWeather(calm,time:Double(i)/20,automatic:false,manualStart:nil,sunStart:0)
            thawed.tick(0.05,settings:weather.snow,pointer:nil,prior:nil)
            if i==600 { try expect(thawed.flakes.isEmpty) }
        }
        let loss=Double(bank.mass-thawed.mass)*SnowField.cell/Double(bank.heights.count)
        try expect(loss>15 && loss<36 && !thawed.flakes.isEmpty)
        print("PASS sunny spell, daylight scheduling, station sign and snowfall returning, mean depth lost",loss)
        let center=bank.surface(960,radius:10)
        heavy.tool = .melt
        for _ in 0..<60 { bank.tick(1.0/60,settings:heavy,pointer:CGPoint(x:960,y:center),prior:nil) }
        try expect(bank.surface(960,radius:10)<center)
        heavy.values[4]=0
        bank.tick(1.0/60,settings:heavy,pointer:nil,prior:nil)
        try expect(bank.mass==0)
        print("PASS storm heat lamp and zero drift depth")
    }
}
