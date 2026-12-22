import AppKit

enum DesktopEvent:Int,CaseIterable {
    case train,passengers,story,breakdown,conductor,crash,repairs
    case deer,plow,fallenTree,robbers,goldTrain
    case blizzard,sunshine,gust,lightning,avalanche,trees,globes
    case fox,snowmen,santa,star,aurora,fire,elves
    case santaCrash,yeti,ufo,penguin,snowball

    var label:(String,String) {
        switch self {
        case .train: return ("Call train","tram.fill")
        case .story: return ("Platform story","text.bubble")
        case .passengers: return ("Passenger train","person.2.fill")
        case .breakdown: return ("Breakdown","wrench.fill")
        case .conductor: return ("Angry conductor","exclamationmark.bubble")
        case .crash: return ("Trigger crash","flame.fill")
        case .repairs: return ("Station repairs","hammer.fill")
        case .snowball: return ("Snowball fight","snowflake")
        case .deer: return ("Deer crossing","hare.fill")
        case .plow: return ("Dispatch plow","train.side.front.car")
        case .fallenTree: return ("Tree on track","tree.fill")
        case .robbers: return ("Present robbers","figure.climbing")
        case .goldTrain: return ("Golden special","star.circle.fill")
        case .blizzard: return ("Trigger blizzard","wind.snow")
        case .sunshine: return ("Sunny spell","sun.max.fill")
        case .gust: return ("Wind gust","wind")
        case .lightning: return ("Lightning strike","bolt.fill")
        case .avalanche: return ("Avalanche","mountain.2.fill")
        case .trees: return ("Shake trees","leaf.fill")
        case .globes: return ("Shake globes","snowflake")
        case .santa: return ("Santa flyby","gift.fill")
        case .star: return ("Shooting star","sparkles")
        case .aurora: return ("Northern lights","moon.stars.fill")
        case .elves: return ("Parachute elves","wind")
        case .fire: return ("Stoke fire","flame")
        case .fox: return ("Fox visit","pawprint.fill")
        case .snowmen: return ("Build snowmen","snowman")
        case .santaCrash: return ("Santa crash landing","cross.case.fill")
        case .yeti: return ("Yeti visit","figure.hiking")
        case .ufo: return ("UFO abduction","airplane.circle.fill")
        case .penguin: return ("Giant penguin","bird.fill")
        }
    }

    func available(_ look:Look)->Bool {
        switch self {
        case .train,.breakdown,.conductor,.crash,.deer,.plow,.fallenTree,.robbers,.goldTrain: return look.flag("railway")
        case .repairs: return look.flag("railway") && look.flag("trainStation")
        case .passengers,.story: return look.flag("railway") && look.flag("trainStation") && look.int("trainCars")>0 && look.number("stationWait")>0
        case .snowball,.blizzard,.sunshine,.gust,.lightning,.avalanche,.fox,.snowmen,.santaCrash,.yeti,.ufo,.penguin: return look.flag("snowfall")
        case .elves: return look.flag("snowfall") && look.flag("forest") && look.number("snowDriftDepth")>0
        case .trees: return look.flag("snowfall") && look.flag("forest") && look.flag("branchSnow") && look.number("snowDriftDepth")>0
        default: return true
        }
    }
}

// Temporary effects use the current artwork without changing the saved scene.
struct EventPreview {
    private var flight=false
    private var sky=0.0,fire=0.0
    private var nextElves=Double.random(in:900...1800)
    private var nextSanta=Double.random(in:7200...14400)
    var gust=0.0

    mutating func show(_ event:DesktopEvent,on stages:[HolidayStage]) {
        if event == .elves {
            guard !stages.contains(where:{ $0.snow.hillside.visiting }) else { return }
            for stage in stages.shuffled() where event.available(stage.look) {
                if stage.snow.hillside.sendElves(on:stage.snow.model) {
                    nextElves=Double.random(in:900...1800)
                    return
                }
            }
            nextElves=30
            return
        }
        if event == .santa { nextSanta=Double.random(in:7200...14400) }
        for stage in stages {
            let look=stage.look
            func preview(_ patch:Object)->Look { Look(look.values.merging(patch) { _,new in new }) }
            switch event {
            case .santa:
                if !look.flag("santa") {
                    stage.sleigh.apply(preview(["santa":true]))
                    flight=true
                }
                stage.sleigh.call()
            case .star:
                if !stage.northern.enabled {
                    stage.northern.apply(preview(["skyOverlay":0.45,"moon":false,"aurora":false,"meteorRate":1]))
                    sky=4
                }
                stage.northern.wish()
            case .aurora:
                stage.northern.apply(preview(["skyOverlay":0.45,"aurora":true,"auroraGlow":1.2]))
                sky=16
            case .fire:
                if !look.flag("hearth") {
                    stage.hearth.apply(preview(["hearth":true]))
                    fire=12
                }
                stage.hearth.stoke()
            case .gust: gust=6
            case .trees: stage.snow.hillside.boughs.jostle()
            case .globes: stage.globes.shake()
            default: break
            }
        }
    }

    mutating func step(_ dt:Double,stages:[HolidayStage]) {
        nextElves-=dt
        nextSanta-=dt
        if nextElves<=0 { show(.elves,on:stages) }
        if nextSanta<=0,let stage=stages.randomElement() {
            // Workshop's regular sleigh has its own schedule.
            if stage.look.flag("santa") { nextSanta=Double.random(in:7200...14400) }
            else { show(.santa,on:stages.filter { $0.rail.segments == stage.rail.segments }) }
        }
        if gust>0 { gust=max(0,gust-dt) }
        if flight && stages.allSatisfy({ !$0.sleigh.inFlight }) {
            for stage in stages { stage.sleigh.apply(stage.look) }
            flight=false
        }
        if sky>0 {
            sky-=dt
            if sky<=0 { for stage in stages { stage.northern.apply(stage.look) } }
        }
        if fire>0 {
            fire-=dt
            if fire<=0 { for stage in stages { stage.hearth.apply(stage.look) } }
        }
    }
}
