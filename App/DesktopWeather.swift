import AppKit

struct DesktopWeather {
    var snow:SnowSettings
    private let eastbound:Bool
    func frontDelay(x:Double,width:Double,screen:Double)->Double {
        let distance=eastbound ? -x:width+x-screen
        return min(12,max(0,distance/360))
    }

    init(_ base:SnowSettings, time:Double, automatic:Bool, manualStart:Double?, sunStart:Double?=nil) {
        // One continuous forecast for all displays, independent of frame rate and sleep.
        let period=90.0*60
        var random=WinterRandom(Int(time/period))
        let center=random.range(21*60,69*60)
        func envelope(_ age:Double, duration:Double=48)->Double {
            let t=max(0,min(1,min(age/10,(duration-age)/16)))
            return t*t*(3-2*t)
        }
        eastbound=random.next()>=0.5
        let scheduled=automatic ? envelope(time.truncatingRemainder(dividingBy:period)-center) : 0
        let manualSun=sunStart.map { envelope(time-$0,duration:75) } ?? 0
        let storm=manualSun>0 ? 0:max(scheduled,manualStart.map { envelope(time-$0) } ?? 0)
        var s=base
        s.storm=storm
        s.sunshine=manualSun
        if automatic {
            // Keep the thaw on its own clock so it cannot change the blizzard schedule.
            var sun=WinterRandom(Int(time/600))
            let age=time.truncatingRemainder(dividingBy:600)-sun.range(120,420)
            if age>0 && age<75 && storm==0 {
                let date=Date(timeIntervalSinceReferenceDate:time)
                let hour=Calendar.current.component(.hour,from:date)
                if (7..<17).contains(hour) { s.sunshine=max(manualSun,envelope(age,duration:75)) }
            }
            let front=0.55*sin(time/653)+0.3*sin(time/173)+0.15*cos(time/53)
            s.values[0]=min(3,base.values[0]*(0.9+0.76*front))
            s.values[1]=min(2.5,base.values[1]*(0.93+0.31*front))
            s.values[3]+=36*sin(time/417)+15*cos(time/93)+5*sin(time/7)
            s.gust+=15*(1+front)
            s.spindrift=max(s.spindrift,0.34*abs(front))
        }
        if s.sunshine>0 {
            s.values[0] *= 1-s.sunshine
            s.values[3] *= 1-0.8*s.sunshine
            s.gust *= 1-s.sunshine
            s.spindrift *= 1-s.sunshine
        }
        if storm>0 {
            let wind=(eastbound ? 1.0:-1.0)*(256+38*sin(time*1.7))
            s.values[0]+=(19-s.values[0])*storm
            s.values[1]+=(3.3-s.values[1])*storm
            s.values[3]+=(wind-s.values[3])*storm
            s.streaks+=(1-s.streaks)*storm
            s.gust+=(80-s.gust)*storm
            s.spindrift+=(1-s.spindrift)*storm
        }
        snow=s
    }
}
