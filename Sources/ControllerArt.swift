import SwiftUI
import SceneKit

struct Finish: Identifiable {
    var id: String { hex }
    let name: String, hex: String
    static let presets = [
        ("白色","EAEAE7"),("星尘红","AD1841"),("午夜黑","37363B"),("星光蓝","46B7ED"),
        ("银河紫","8050AA"),("新星粉","E65192"),("灰色迷彩","76786C"),("火山红","BB433C"),
        ("钴蓝","4259B8"),("纯银","B7BAC1"),("Chroma Pearl","EDCECF"),("Chroma Indigo","7369BD"),
        ("Chroma Teal","5EAFA4"),("Techno Red","EF282F"),("Rhythm Blue","2649ED"),
        ("Remix Green","70E751"),("Flare Orange","E57B32"),("Emerald Green","307D60"),("Graphite Gray","64676B")
    ].map { Finish(name:$0.0,hex:$0.1) }
    static func color(_ hex:String)->NSColor {
        let n=Int(hex,radix:16) ?? 0xeaeae7
        return NSColor(srgbRed:CGFloat(n>>16 & 255)/255,green:CGFloat(n>>8 & 255)/255,blue:CGFloat(n & 255)/255,alpha:1)
    }
    static func hex(_ color:Color)->String? {
        guard let c=NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return String(format:"%02X%02X%02X",Int(round(c.redComponent*255)),Int(round(c.greenComponent*255)),Int(round(c.blueComponent*255)))
    }
}

struct FinishPicker: View {
    @Binding var hex:String
    var body: some View {
        ScrollView {
            LazyVGrid(columns:[GridItem(.adaptive(minimum:95),spacing:6)],spacing:7) {
                ForEach(Finish.presets) { finish in
                    Button {hex=finish.hex} label:{
                        HStack(spacing:6) {
                            Circle().fill(Color(nsColor:Finish.color(finish.hex))).overlay(Circle().stroke(.black.opacity(0.12))).frame(width:16,height:16)
                            Text(LocalizedStringKey(finish.name)).font(.caption).lineLimit(2)
                            Spacer(minLength:0)
                        }.padding(7).frame(maxWidth:.infinity,minHeight:32)
                        .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).stroke(hex==finish.hex ? .teal : .gray.opacity(0.22),lineWidth:hex==finish.hex ? 2:1))
                    }.buttonStyle(.plain).accessibilityAddTraits(hex==finish.hex ? .isSelected:[])
                }
            }.padding(2)
            ColorPicker("自定义颜色",selection:Binding(get:{Color(nsColor:Finish.color(hex))},set:{if let h=Finish.hex($0){hex=h}}),supportsOpacity:false).padding(.top,8)
        }
    }
}

final class PadSceneView: SCNView {
    var activate: (() -> Void)?
    private let turntable=SCNNode()
    private var shell:[SCNMaterial]=[]
    private var markings:[SCNMaterial]=[]
    private var lastColor=""
    private var start = NSPoint.zero, angles = SCNVector3Zero
    private var dragged=false
    override init(frame:NSRect,options:[String:Any]?=nil) {
        super.init(frame:frame,options:options)
        let world=SCNScene()
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        scene=world
        world.rootNode.addChildNode(turntable)
        if let url=Bundle.main.url(forResource:"DualSense",withExtension:"scn"),let asset=try? SCNScene(url:url) {
            for node in asset.rootNode.childNodes {
                turntable.addChildNode(node)
                if let material=node.geometry?.firstMaterial,material.name=="case" {shell.append(material)}
            }
        }
        for (symbol,x,y,z) in [("△",1.64,1.11,0.885),("□",1.25,0.73,0.905),("×",1.64,0.34,0.865),("○",2.03,0.73,0.858)] {
            let text=SCNText(string:symbol,extrusionDepth:0)
            text.font = NSFont.systemFont(ofSize:1,weight:.medium);text.flatness=0.03
            let m=SCNMaterial();m.lightingModel = .constant;text.materials=[m];markings.append(m)
            let n=SCNNode(geometry:text), b=n.boundingBox
            n.pivot=SCNMatrix4MakeTranslation((b.min.x+b.max.x)/2,(b.min.y+b.max.y)/2,0)
            n.scale=SCNVector3(0.25,0.25,0.25);n.position=SCNVector3(x,y,z);turntable.addChildNode(n)
        }
        let cam=SCNNode();cam.camera=SCNCamera();cam.camera?.usesOrthographicProjection=true
        cam.camera?.orthographicScale=2.75;cam.position=SCNVector3(0,0,11)
        world.rootNode.addChildNode(cam);pointOfView=cam
        for (kind,position,intensity) in [(SCNLight.LightType.ambient,SCNVector3Zero,420.0),(.omni,SCNVector3(-4,5,7),850.0),(.omni,SCNVector3(4,3,2),380.0)] {
            let n=SCNNode();n.light=SCNLight();n.light?.type=kind;n.light?.intensity=intensity
            n.position=position;world.rootNode.addChildNode(n)
        }
        turntable.eulerAngles=SCNVector3(-0.22,-0.17,-0.06)
        setAccessibilityElement(true);setAccessibilityRole(.button);setAccessibilityLabel("PS5 DualSense")
    }
    required init?(coder:NSCoder){fatalError("Programmatic view")}
    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        pointOfView?.camera?.orthographicScale = max(2.75, 3.1 * bounds.height / bounds.width)
    }
    func apply(_ hex:String) {
        guard hex != lastColor else {return};lastColor=hex
        let c=Finish.color(hex)
        for material in shell {
            material.diffuse.contents=c
            material.shininess=Finish.presets.dropFirst(7).contains(where:{$0.hex==hex}) ? 0.70:0.22
            material.specular.contents=NSColor(white:material.shininess>0.5 ? 0.48:0.18,alpha:1)
            if hex=="76786C" {
                material.shaderModifiers=[.surface:"float3 p = floor(_surface.position * 11.0); float n = fract(sin(dot(p, float3(17.1, 43.5, 11.7))) * 43758.5); _surface.diffuse.rgb *= n < 0.34 ? 0.56 : (n < 0.7 ? 0.86 : 1.18);"]
            } else { material.shaderModifiers=nil }
        }
        for m in markings { m.diffuse.contents = c.redComponent+c.greenComponent+c.blueComponent>2.05 ? NSColor.darkGray : NSColor.white }
    }
    override func mouseDown(with event:NSEvent){start=event.locationInWindow;angles=turntable.eulerAngles;dragged=false}
    override func mouseDragged(with event:NSEvent){
        let dx=event.locationInWindow.x-start.x,dy=event.locationInWindow.y-start.y
        if hypot(dx,dy)>4 {dragged=true}
        if dragged {turntable.eulerAngles=SCNVector3(angles.x-dy*0.011,angles.y+dx*0.011,angles.z)}
    }
    override func mouseUp(with event:NSEvent){if !dragged {activate?()}}
    override func accessibilityPerformPress()->Bool { guard let activate else {return false};activate();return true }
}
struct ControllerArt: NSViewRepresentable {
    let hex:String
    var onOpen:(()->Void)?=nil
    func makeNSView(context:Context)->PadSceneView {PadSceneView(frame:.zero)}
    func updateNSView(_ view:PadSceneView, context:Context){view.activate=onOpen;view.apply(hex)}
}
