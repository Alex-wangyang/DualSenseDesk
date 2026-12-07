import SwiftUI

struct PadDiagram: View {
    let input: PadInput?
    @Environment(\.colorScheme) private var scheme
    private let lightInk = Color(red:0.27, green:0.32, blue:0.29)
    private let edge = Color(red:0.55, green:0.59, blue:0.56)
    private let active = Color(red:0.0, green:0.50, blue:0.44)

    var body: some View {
        let ink = scheme == .dark ? Color(white:0.9) : lightInk
        return Canvas { context, size in
            let scale = min(size.width / 640, size.height / 360)
            context.translateBy(x:(size.width-640*scale)/2,y:(size.height-360*scale)/2)
            context.scaleBy(x:scale,y:scale)
            func point(_ x:CGFloat,_ y:CGFloat)->CGPoint { CGPoint(x:x,y:y) }
            func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat) -> Path {
                Path(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerRadius:r)
            }
            func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat)->Path {
                Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
            }
            func down(_ id:Int)->Bool { (input?.buttons ?? 0) & (1 << id) != 0 }
            func fill(_ p:Path,_ color:Color) {
                context.fill(p,with:.color(color)); context.stroke(p,with:.color(edge),lineWidth:1.4)
            }
            func label(_ x:CGFloat,_ y:CGFloat,_ text:String,_ color:Color,_ size:CGFloat=11) {
                context.draw(Text(LocalizedStringKey(text)).font(.system(size:size,weight:.medium)).foregroundColor(color),at:point(x,y))
            }
            func key(_ id:Int,_ path:Path,_ x:CGFloat,_ y:CGFloat,_ name:String,_ font:CGFloat=11) {
                fill(path, down(id) ? active : (scheme == .dark ? Color(white:0.23) : .white))
                label(x,y,name,down(id) ? .white : ink,font)
            }
            func lead(_ points:[CGPoint],_ x:CGFloat,_ y:CGFloat,_ name:String) {
                var path=Path(); path.addLines(points); context.stroke(path,with:.color(edge),lineWidth:0.8)
                label(x,y,name,ink)
            }
            for (id,x,name) in [(6,158,"L2"),(7,422,"R2")] {
                key(id,box(CGFloat(x),49,60,30,12),CGFloat(x+30),64,name)
            }
            var shell=Path()
            shell.move(to:point(155,91))
            shell.addQuadCurve(to:point(197,79),control:point(167,77))
            shell.addQuadCurve(to:point(443,79),control:point(320,89))
            shell.addQuadCurve(to:point(485,91),control:point(473,77))
            shell.addCurve(to:point(533,182),control1:point(507,108),control2:point(524,143))
            shell.addCurve(to:point(544,309),control1:point(545,225),control2:point(555,286))
            shell.addQuadCurve(to:point(511,321),control:point(534,332))
            shell.addCurve(to:point(441,258),control1:point(486,310),control2:point(461,279))
            shell.addQuadCurve(to:point(407,249),control:point(428,246))
            shell.addQuadCurve(to:point(233,249),control:point(321,267))
            shell.addQuadCurve(to:point(199,258),control:point(212,246))
            shell.addCurve(to:point(129,321),control1:point(177,282),control2:point(154,311))
            shell.addQuadCurve(to:point(96,309),control:point(107,332))
            shell.addCurve(to:point(107,182),control1:point(84,284),control2:point(96,225))
            shell.addQuadCurve(to:point(155,91),control:point(122,116))
            shell.closeSubpath()
            fill(shell,scheme == .dark ? Color(white:0.19) : Color(red:0.91,green:0.92,blue:0.90))
            var panel=Path()
            panel.move(to:point(134,193)); panel.addQuadCurve(to:point(223,206),control:point(174,235))
            panel.addLine(to:point(417,206)); panel.addQuadCurve(to:point(506,193),control:point(466,235))
            panel.addQuadCurve(to:point(471,282),control:point(480,238))
            panel.addQuadCurve(to:point(407,249),control:point(433,244)); panel.addQuadCurve(to:point(233,249),control:point(320,267))
            panel.addQuadCurve(to:point(169,282),control:point(205,246)); panel.closeSubpath()
            fill(panel,scheme == .dark ? Color(white:0.26) : Color(red:0.82,green:0.85,blue:0.82))
            key(4,box(150,77,75,23,10),188,89,"L1")
            key(5,box(415,77,75,23,10),452,89,"R1")
            var touch=Path()
            touch.move(to:point(252,102));touch.addQuadCurve(to:point(389,102),control:point(320,96))
            touch.addQuadCurve(to:point(392,112),control:point(396,103));touch.addLine(to:point(382,151))
            touch.addQuadCurve(to:point(373,158),control:point(381,158));touch.addLine(to:point(267,158))
            touch.addQuadCurve(to:point(259,151),control:point(261,158));touch.addLine(to:point(248,112))
            touch.addQuadCurve(to:point(252,102),control:point(245,104))
            key(17,touch,320,130,"触摸板")
            for contact in input?.touches ?? [] { context.fill(circle(258+124*contact[0],108+42*contact[1],4),with:.color(active)) }
            key(8,box(225,112,10,20,5),230,122,"");key(9,box(405,112,10,20,5),410,122,"")
            for (id,x,y,name) in [(12,195,153,"↑"),(13,195,191,"↓"),(14,176,172,"←"),(15,214,172,"→")] {
                key(id,box(CGFloat(x-9),CGFloat(y-9),18,18,5),CGFloat(x),CGFloat(y),name)
            }
            for (id,x,y,name) in [(3,445,146,"△"),(1,471,172,"○"),(0,445,198,"×"),(2,419,172,"□")] {
                key(id,circle(CGFloat(x),CGFloat(y),13),CGFloat(x),CGFloat(y),name,18)
            }
            for (i,x) in [252.0,388.0].enumerated() {
                fill(circle(x,222,31),Color(white:0.92))
                let dx=(input?.sticks[2*i] ?? 0)*8, dy=(input?.sticks[2*i+1] ?? 0)*8
                key(i+10,circle(x+dx,222+dy,22),x+dx,222+dy,i==0 ? "L3":"R3")
                let value=input?.triggers[i] ?? 0
                if value>0 {context.fill(box(i==0 ? 163:427,70,50*value,3,1.5),with:.color(.white))}
            }
            key(16,circle(320,200,12),320,200,"PS");key(18,box(306,224,28,9,4),320,228,"")
            lead([point(230,110),point(215,38),point(174,38)],153,38,"创建")
            lead([point(410,110),point(425,38),point(466,38)],487,38,"选项")
            lead([point(167,172),point(123,172),point(106,157),point(81,157)],59,157,"方向键")
            lead([point(320,236),point(320,288),point(343,288)],371,288,"麦克风")
        }
        .aspectRatio(640/360.0,contentMode:.fit)
        .accessibilityLabel("DualSense 实时按键测试图")
        .accessibilityValue(Text(LocalizedStringKey(input == nil ? "等待输入" : "已收到手柄输入")))
    }
}
