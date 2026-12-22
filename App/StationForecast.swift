import AppKit

struct StationForecast {
    enum Icon {
        case flurries, snow, heavy, wind, blizzard, sun

        init(_ snow:SnowSettings) {
            if snow.storm>0.1 { self = .blizzard }
            else if snow.sunshine>0.1 { self = .sun }
            else if abs(snow.values[3])>38 { self = .wind }
            else if snow.values[0]>1.95 { self = .heavy }
            else if snow.values[0]>1.05 { self = .snow }
            else { self = .flurries }
        }

        // Nine LED columns per glyph, top row first.
        var rows:[Int] {
            switch self {
            case .sun: return [0x010,0x092,0x038,0x07C,0x17D,0x07C,0x038,0x092,0x010]
            case .flurries: return [0,0,0x010,0x054,0x038,0x054,0x010,0,0]
            case .snow: return [0x010,0x054,0x092,0x038,0x1FF,0x038,0x092,0x054,0x010]
            case .heavy: return [0x038,0x07C,0x0FE,0x1FF,0,0x092,0,0x124,0x049]
            case .wind: return [0x00C,0x002,0x0FC,0,0x1FF,0,0x07C,0x002,0x00C]
            case .blizzard: return [0x0FE,0x1FF,0,0x066,0x0CC,0x198,0x033,0x066,0x0CC]
            }
        }
    }
    private var lastSecond:Double?
    private(set) var icons=[Icon]()
    private(set) var image:CGImage?

    mutating func update(_ base:SnowSettings,time:Double,automatic:Bool,manualStart:Double?,sunStart:Double?=nil) {
        guard lastSecond != floor(time) else { return }
        lastSecond=floor(time)
        func icon(_ offset:Int)->Icon {
            Icon(DesktopWeather(base,time:time+Double(offset),automatic:automatic,manualStart:manualStart,sunStart:sunStart).snow)
        }
        // Catch short events between readings, prioritizing blizzard warnings.
        func forecast(_ start:Int,_ end:Int)->Icon {
            var result=icon(end)
            for offset in stride(from:start,through:end,by:20) {
                let condition=icon(offset)
                if condition == .blizzard { return .blizzard }
                if condition == .sun { result = .sun }
            }
            return result
        }
        let next=[icon(0),forecast(20,120),forecast(140,300)]
        guard icons != next else { return }
        icons=next
        image=Ink.bitmap(56,40,scale:3) { p in
            for x:CGFloat in [18,35] { p.rect(x,0,3,21,p.rgb(0x49393A)) }
            p.c.translateBy(x:0,y:16)
            p.rect(0,4,56,20,p.rgb(0xCF9552),3)
            p.rect(1,5,54,18,p.rgb(0x081929),2)
            p.rect(20,7,0.7,14,p.rgb(0x467387))
            for (i,symbol) in next.enumerated() {
                let x=CGFloat([10,29,46][i])
                let pitch:CGFloat=i==0 ? 1.65:1.32
                let color:UInt32
                switch symbol {
                case .blizzard: color=0xFF6533
                case .wind: color=0x62FFB5
                case .sun: color=0xFFEA54
                case .heavy: color=0xFFCE62
                default: color=0x9EEBFF
                }
                p.glow(x,14,9,p.rgb(color,i==0 ? 0.36:0.16))
                for (row,bits) in symbol.rows.enumerated() {
                    for column in 0..<9 where bits & (1 << (8-column)) != 0 {
                        p.dot(x+CGFloat(column-4)*pitch,14+CGFloat(4-row)*pitch,pitch*0.46,p.rgb(color,i==0 ? 1:0.8))
                    }
                }
            }
        }
    }
}
