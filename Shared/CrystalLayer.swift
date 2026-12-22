import AppKit
import QuartzCore

/// Two batched strokes, regardless of the number of snowflakes.
final class CrystalLayer {
    let crystals=CAShapeLayer(), streaks=CAShapeLayer()
    private(set) var count=0
    init() {
        crystals.name="Sixfold snow crystals"
        streaks.name="Wind streaks"
        for line in [crystals,streaks] { line.fillColor=nil;line.lineCap = .round;line.lineJoin = .round }
        streaks.lineWidth=0.85
    }
    func clear() {
        count=0
        crystals.path=nil
        streaks.path=nil
    }
    func tint(_ color:NSColor) {
        crystals.strokeColor=color.withAlphaComponent(0.9).cgColor
        streaks.strokeColor=color.withAlphaComponent(0.26).cgColor
    }
    func draw(_ flakes:[SnowField.Flake],clock:Double,settings:SnowSettings,bounds:CGRect,falling:[CGMutablePath]) {
        let stroke=settings.streaks > 0 ? CGMutablePath():nil
        let stars=settings.crystals > 0 ? CGMutablePath():nil
        let size=settings.values[2]
        count=0
        for f in flakes {
            let r=f.radius*size
            guard f.y-r < bounds.height else { continue }
            let at=CGPoint(x:f.x,y:f.y)
            if let stroke {
                let trail=settings.streaks*0.075
                stroke.move(to:at)
                stroke.addLine(to:CGPoint(x:f.x-f.vx*trail,y:f.y+(f.speed*settings.values[1]-f.lift)*trail))
            }
            guard let stars,f.radius>1.3,f.phase<settings.crystals*2*CGFloat.pi,count<160 else {
                falling[f.radius > 1.25 ? 1:0].addEllipse(in:CGRect(x:f.x-r,y:f.y-r,width:2*r,height:2*r))
                continue
            }
            count+=1
            let l=min(13,max(1.35,r*2.02*settings.crystalScale))
            let angle=f.phase+clock*(f.drift*0.045+0.16)
            for j in 0..<6 {
                let a:CGFloat=angle+CGFloat(j)*CGFloat.pi/3
                let x=Darwin.cos(Double(a))*Double(l),y=Darwin.sin(Double(a))*Double(l)
                stars.move(to:at)
                stars.addLine(to:CGPoint(x:at.x+x,y:at.y+y))
                if l>3.6 {
                    stars.move(to:CGPoint(x:f.x+0.77*x-0.24*y,y:f.y+0.77*y+0.24*x))
                    stars.addLine(to:CGPoint(x:f.x+0.49*x,y:f.y+0.49*y))
                    stars.addLine(to:CGPoint(x:f.x+0.77*x+0.24*y,y:f.y+0.77*y-0.24*x))
                }
            }
        }
        if let stars {
            crystals.path=stars
            crystals.lineWidth=min(1.42,max(0.64,0.79*settings.crystalScale))
        } else if crystals.path != nil { crystals.path=nil }
        if let stroke { streaks.path=stroke }
        else if streaks.path != nil { streaks.path=nil }
    }
}
