// CatLock for macOS - press Control+Esc to lock keyboard, mouse & trackpad, press it again to unlock.
// While locked, an orange tabby wanders the screen. Menu bar app, no Dock icon.
// Build: bash build.sh   (needs the Xcode Command Line Tools: xcode-select --install)
import AppKit
import ApplicationServices

// MARK: - Settings

let comboKeyCode: Int64 = 53          // Esc, pressed while holding Control
let comboText = "Control+Esc"
let failsafeMinutes: Double = 30      // auto-unlock after this long, just in case (0 = never)

// MARK: - Drawing helpers
// All cat drawing uses a y-down coordinate system (like the Windows version), 260x200 canvas,
// with the cat's paws on the ground at y = 130 (before the TopPad shift).

let CW: CGFloat = 260, CH: CGFloat = 200
let TopPad: CGFloat = 50                // extra room above the head (for the fly)
let Ground: CGFloat = 130

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: Int = 255) -> CGColor {
    CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
}

// Coat: orange tabby (default) or black cat - remembered between runs. Takes effect on the next frame.
var blackCat = UserDefaults.standard.bool(forKey: "BlackCat")

let orangeFur = rgb(240, 150, 60), orangeFurDark = rgb(196, 106, 36), orangeSock = rgb(255, 235, 215)
let blackFur = rgb(48, 46, 54), blackFurDark = rgb(30, 29, 34), blackSock = rgb(70, 68, 78)

var Fur: CGColor { blackCat ? blackFur : orangeFur }
var FurDark: CGColor { blackCat ? blackFurDark : orangeFurDark }
var SockC: CGColor { blackCat ? blackSock : orangeSock }
var EyeLine: CGColor { blackCat ? rgb(185, 185, 195) : rgb(0, 0, 0) }        // closed eyes
var MouthC: CGColor { blackCat ? rgb(165, 155, 160) : rgb(90, 50, 20) }
let IrisC = rgb(225, 200, 60)                                                // black cat's yellow eyes
let HaloC = rgb(205, 210, 222, 235)                                          // soft outline around the black cat
let PinkC = rgb(245, 160, 170)
let TongueC = rgb(232, 92, 112)
let BlackC = rgb(0, 0, 0)
let WhiteC = rgb(255, 255, 255)

// Draws `body` with a soft light glow around it when the cat is black (so it shows on dark backgrounds).
func withHalo(_ g: CGContext, blur: CGFloat, _ body: () -> Void) {
    guard blackCat else { body(); return }
    g.saveGState()
    g.setShadow(offset: .zero, blur: blur, color: HaloC)
    g.beginTransparencyLayer(auxiliaryInfo: nil)
    body()
    g.endTransparencyLayer()
    g.restoreGState()
}

func sn(_ x: CGFloat) -> CGFloat { CGFloat(sin(Double(x))) }
func cs(_ x: CGFloat) -> CGFloat { CGFloat(cos(Double(x))) }
func smooth(_ t: CGFloat) -> CGFloat { let t = max(0, min(1, t)); return t * t * (3 - 2 * t) }
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

struct Painter {
    let g: CGContext

    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGColor) {
        g.setFillColor(c)
        g.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }
    func ovalStroke(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGColor, _ width: CGFloat) {
        g.setStrokeColor(c)
        g.setLineWidth(width)
        g.strokeEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGColor) {
        g.setFillColor(c)
        g.fill(CGRect(x: x, y: y, width: w, height: h))
    }
    func line(_ c: CGColor, _ w: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
        g.setStrokeColor(c)
        g.setLineWidth(w)
        g.setLineCap(.round)
        g.beginPath()
        g.move(to: pt(x1, y1))
        g.addLine(to: pt(x2, y2))
        g.strokePath()
    }
    func bezier(_ c: CGColor, _ w: CGFloat, _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) {
        g.setStrokeColor(c)
        g.setLineWidth(w)
        g.setLineCap(.round)
        g.beginPath()
        g.move(to: p0)
        g.addCurve(to: p3, control1: p1, control2: p2)
        g.strokePath()
    }
    func bezier(_ c: CGColor, _ w: CGFloat, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat,
                _ x2: CGFloat, _ y2: CGFloat, _ x3: CGFloat, _ y3: CGFloat) {
        bezier(c, w, pt(x0, y0), pt(x1, y1), pt(x2, y2), pt(x3, y3))
    }
    func poly(_ c: CGColor, _ pts: [CGPoint]) {
        g.setFillColor(c)
        g.beginPath()
        g.addLines(between: pts)
        g.closePath()
        g.fillPath()
    }
    // Elliptical arc in the bounding box (x, y, w, h); angles in degrees, increasing clockwise on screen.
    func arc(_ c: CGColor, _ w: CGFloat, _ x: CGFloat, _ y: CGFloat, _ rw: CGFloat, _ rh: CGFloat,
             _ startDeg: CGFloat, _ sweepDeg: CGFloat) {
        let t = CGAffineTransform(translationX: x + rw / 2, y: y + rh / 2).scaledBy(x: rw / 2, y: rh / 2)
        let path = CGMutablePath()
        path.addArc(center: .zero, radius: 1, startAngle: startDeg * .pi / 180,
                    endAngle: (startDeg + sweepDeg) * .pi / 180, clockwise: false, transform: t)
        g.setStrokeColor(c)
        g.setLineWidth(w)
        g.setLineCap(.round)
        g.addPath(path)
        g.strokePath()
    }
    func save() { g.saveGState() }
    func restore() { g.restoreGState() }
    func translate(_ x: CGFloat, _ y: CGFloat) { g.translateBy(x: x, y: y) }
    func rotate(_ deg: CGFloat) { g.rotate(by: deg * .pi / 180) }
    func scale(_ sx: CGFloat, _ sy: CGFloat) { g.scaleBy(x: sx, y: sy) }
}

enum Eyes { case open, blink, content, wide, lookUp, sleep }

func bez(_ u: CGFloat, _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) -> CGPoint {
    let v = 1 - u
    let a = v * v * v, b = 3 * v * v * u, c = 3 * v * u * u, d = u * u * u
    return pt(a * p0.x + b * p1.x + c * p2.x + d * p3.x, a * p0.y + b * p1.y + c * p2.y + d * p3.y)
}

func leg(_ p: Painter, _ c: CGColor, _ x: CGFloat, _ y: CGFloat, _ angleDeg: CGFloat, _ len: CGFloat = 38) {
    let a = angleDeg * .pi / 180
    let ex = x + sn(a) * len, ey = y + cs(a) * len
    p.line(c, 11, x, y, ex, ey)
    p.oval(ex - 7, ey - 3, 14, 8, SockC)   // white socks
}

// Head drawn around (cx, cy), rotated by angle degrees.
func drawHead(_ p: Painter, _ cx: CGFloat, _ cy: CGFloat, _ angle: CGFloat, _ eyes: Eyes,
              yawn: CGFloat = 0, earsFlat: Bool = false) {
    p.save()
    p.translate(cx, cy)
    p.rotate(angle)

    // ears (pinned back sideways when scared)
    if earsFlat {
        p.poly(Fur, [pt(-20, -6), pt(-38, -22), pt(-8, -20)])
        p.poly(Fur, [pt(8, -20), pt(38, -22), pt(20, -6)])
        p.poly(PinkC, [pt(-19, -11), pt(-31, -20), pt(-12, -18)])
        p.poly(PinkC, [pt(12, -18), pt(31, -20), pt(19, -11)])
    } else {
        p.poly(Fur, [pt(-22, -8), pt(-16, -38), pt(-2, -20)])
        p.poly(Fur, [pt(2, -20), pt(16, -38), pt(22, -8)])
        p.poly(PinkC, [pt(-17, -14), pt(-15, -31), pt(-7, -20)])
        p.poly(PinkC, [pt(7, -20), pt(15, -31), pt(17, -14)])
    }
    p.oval(-26, -24, 52, 46, Fur)

    switch eyes {
    case .open:
        if blackCat {   // yellow eyes with slit pupils
            p.oval(-14, -10, 10, 12, IrisC)
            p.oval(4, -10, 10, 12, IrisC)
            p.oval(-10.5, -9, 3, 10, BlackC)
            p.oval(7.5, -9, 3, 10, BlackC)
            p.oval(-12.5, -8, 2.5, 2.5, WhiteC)
            p.oval(5.5, -8, 2.5, 2.5, WhiteC)
        } else {
            p.oval(-13, -9, 8, 11, BlackC)
            p.oval(5, -9, 8, 11, BlackC)
            p.oval(-11, -7, 3, 3, WhiteC)
            p.oval(7, -7, 3, 3, WhiteC)
        }
    case .blink:
        p.line(EyeLine, 2, -13, -3, -5, -3)
        p.line(EyeLine, 2, 5, -3, 13, -3)
    case .content:   // happy closed eyes
        p.arc(EyeLine, 2, -14, -6, 10, 7, 180, 180)
        p.arc(EyeLine, 2, 4, -6, 10, 7, 180, 180)
    case .sleep:     // peacefully closed
        p.arc(EyeLine, 2, -14, -7, 10, 7, 0, 180)
        p.arc(EyeLine, 2, 4, -7, 10, 7, 0, 180)
    case .lookUp:    // open, pupils raised
        p.oval(-15, -12, 11, 13, WhiteC)
        p.oval(4, -12, 11, 13, WhiteC)
        p.oval(-13, -13, 8, 9, BlackC)
        p.oval(6, -13, 8, 9, BlackC)
        p.oval(-11, -12, 3, 3, WhiteC)
        p.oval(8, -12, 3, 3, WhiteC)
    case .wide:      // big startled eyes with tiny pupils
        p.oval(-16, -12, 13, 15, WhiteC)
        p.oval(3, -12, 13, 15, WhiteC)
        p.ovalStroke(-16, -12, 13, 15, BlackC, 1.5)
        p.ovalStroke(3, -12, 13, 15, BlackC, 1.5)
        p.oval(-11, -7, 4, 5, BlackC)
        p.oval(8, -7, 4, 5, BlackC)
    }

    if yawn > 0.05 {
        // wide-open mouth with a little tongue and fangs
        let h = 3 + yawn * 13
        p.oval(-7, 7, 14, h, rgb(120, 35, 45))
        p.oval(-5, 7 + h * 0.55, 10, h * 0.45, TongueC)
        p.poly(WhiteC, [pt(-6, 9), pt(-4, 9), pt(-5, 9 + yawn * 3)])
        p.poly(WhiteC, [pt(4, 9), pt(6, 9), pt(5, 9 + yawn * 3)])
    }
    p.poly(PinkC, [pt(-4, 5), pt(4, 5), pt(0, 9)])   // nose
    if yawn <= 0.05 {
        p.arc(MouthC, 1.5, -6, 6, 6, 6, 0, 180)
        p.arc(MouthC, 1.5, 0, 6, 6, 6, 0, 180)
    }
    let whisker = rgb(255, 255, 255, 220)
    p.line(whisker, 1.2, -8, 7, -34, 3)
    p.line(whisker, 1.2, -8, 9, -34, 12)
    p.line(whisker, 1.2, 8, 7, 34, 3)
    p.line(whisker, 1.2, 8, 9, 34, 12)
    p.restore()
}

func puffedTail(_ p: Painter, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat,
                _ x2: CGFloat, _ y2: CGFloat, _ x3: CGFloat, _ y3: CGFloat) {
    let p0 = pt(x0, y0), p1 = pt(x1, y1), p2 = pt(x2, y2), p3 = pt(x3, y3)
    p.bezier(Fur, 18, p0, p1, p2, p3)
    // fluffy tufts sticking out on both sides
    for i in 2..<12 {
        let c = bez(CGFloat(i) / 12, p0, p1, p2, p3)
        let side: CGFloat = i % 2 == 0 ? 1 : -1
        p.poly(Fur, [pt(c.x - 4, c.y - 4), pt(c.x + side * 13, c.y - 2), pt(c.x - 4, c.y + 4)])
    }
    for i in 0..<3 {
        let c = bez(0.3 + CGFloat(i) * 0.2, p0, p1, p2, p3)
        p.line(FurDark, 4, c.x - 6, c.y, c.x + 6, c.y - 2)
    }
}

// Sitting pose minus the head and the "busy" front paw: tail, haunch, upright body, back foot, one front leg.
func drawSitting(_ p: Painter, _ tailSway: CGFloat) {
    p.bezier(Fur, 11, 92, 128, 60, 136, 34, 134, 30 + tailSway, 116)   // tail curled along the ground
    p.oval(76, 88, 58, 46, Fur)                                         // haunch
    p.arc(FurDark, 3, 84, 94, 42, 36, 200, 120)
    p.save()                                                            // upright body, leaning toward the head
    p.translate(118, 92)
    p.rotate(25)
    p.oval(-28, -42, 56, 84, Fur)
    for i in 0..<3 {
        let k = CGFloat(i)
        p.line(FurDark, 5, -27, -18 + k * 15, -16, -14 + k * 15)
    }
    p.restore()
    p.oval(112, 128, 22, 8, SockC)                                      // back foot
    p.line(Fur, 11, 142, 84, 145, 128)                                  // standing front leg
    p.oval(138, 125, 15, 8, SockC)
}

// The cat's face in a size x size square, with a padlock badge when locked (menu bar + app icon).
func renderFace(_ p: Painter, size: CGFloat, locked: Bool) {
    withHalo(p.g, blur: max(1, size / 24)) {
        p.save()
        p.scale(size / 32, size / 32)   // everything below is in 32x32 units
        p.save()
        p.translate(16, 19)
        p.scale(0.5, 0.5)
        drawHead(p, 0, 0, 0, .open)
        p.restore()
        if locked {
            let lockColor = blackCat ? rgb(215, 215, 222) : rgb(60, 60, 60)
            p.arc(lockColor, 2.5, 21, 15, 8, 9, 180, 180)   // shackle
            p.rect(19, 20, 12, 10, lockColor)               // body
            p.rect(24, 23, 2, 4, rgb(250, 210, 80))         // keyhole
        }
        p.restore()
    }
}

// MARK: - The cat

enum Activity { case walk, lick, stretch, scared, flee, swat, jump, nap }

final class CatView: NSView {
    // timings in frames (~30 fps, so 30 = 1 second)
    let speed: CGFloat = 4
    let walkMin = 300, walkMax = 750            // walk 10-25 s between activities
    let lickMin = 120, lickMax = 210            // groom 4-7 s
    let stretchMin = 100, stretchMax = 150      // stretch (and yawn) 3-5 s
    let swatMin = 100, swatMax = 170            // swat at a fly 3-6 s
    let napMin = 750, napMax = 1050             // nap 25-35 s
    let scaredFrames = 75, fleeFrames = 50      // jump + hiss 2.5 s, then bolt ~1.7 s
    let scaredOdds = 12                         // 1 in 12 breaks is a fright instead
    let fleeSpeed: CGFloat = 15
    let jumpFrames = 45                         // crouch, leap, land: 1.5 s
    let jumpMinRise = 120, jumpMaxRise = 320    // how much higher it lands (points)
    let jumpSpeed: CGFloat = 7, jumpArc: CGFloat = 60

    // state; positions are in "top-down" coordinates relative to the screen's visible area
    var x: CGFloat = 0
    var phase: CGFloat = 0, lickPhase: CGFloat = 0, hop: CGFloat = 0
    var laneTop: CGFloat = 0                    // window top while standing; new random height each re-entry
    var jumpFrom: CGFloat = 0, jumpTo: CGFloat = 0
    var dir: CGFloat = 1
    var activity: Activity = .walk
    var framesLeft = 1, activityFrames = 1
    var area = CGSize(width: 1440, height: 900)

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    // window top, measured down from the top of the visible area
    var windowTop: CGFloat { laneTop - hop - TopPad }
    var progress: CGFloat { 1 - CGFloat(framesLeft) / CGFloat(max(1, activityFrames)) }
    var airborne: Bool { activity == .jump && progress >= 0.2 && progress <= 0.85 }

    func rnd(_ a: Int, _ b: Int) -> Int { Int.random(in: a..<max(a + 1, b)) }

    func start(area: CGSize) {
        self.area = area
        dir = 1
        hop = 0
        begin(.walk, rnd(walkMin / 2, walkMax / 2))   // first break comes a bit sooner
        x = -CW
        pickLane()
    }

    func begin(_ a: Activity, _ frames: Int) {
        activity = a
        framesLeft = frames
        activityFrames = frames
        lickPhase = 0
    }

    func step(area: CGSize) {
        self.area = area
        framesLeft -= 1

        switch activity {
        case .walk:
            x += dir * speed
            phase += 0.28
            turnAtEdges()
            // Time for a break - but only once fully on screen. Pick one at random;
            // once in a while something spooks the cat instead.
            let onScreen = x >= 0 && x + CW <= area.width
            if framesLeft <= 0 && onScreen {
                if Int.random(in: 0..<scaredOdds) == 0 {
                    begin(.scared, scaredFrames)
                } else {
                    var choice = Int.random(in: 0..<5)
                    if choice == 3 && !tryBeginJump() { choice = Int.random(in: 0..<3) }   // no room above
                    switch choice {
                    case 0: begin(.lick, rnd(lickMin, lickMax))
                    case 1: begin(.stretch, rnd(stretchMin, stretchMax))
                    case 2: begin(.swat, rnd(swatMin, swatMax))
                    case 4: begin(.nap, rnd(napMin, napMax))
                    default: break   // 3 = jump, already started
                    }
                }
            }

        case .jump:
            // crouch (0-20%), leap in an arc up to the new height (20-85%), land (85-100%)
            let t = progress
            if t >= 0.2 && t <= 0.85 {
                let u = (t - 0.2) / 0.65
                x += dir * jumpSpeed
                laneTop = jumpFrom + (jumpTo - jumpFrom) * u - jumpArc * sn(.pi * u)
            } else if t > 0.85 {
                laneTop = jumpTo
            }
            if framesLeft <= 0 { begin(.walk, rnd(walkMin, walkMax)) }

        case .scared:
            // startled hop straight up, then frozen in an arched hiss
            let t = progress
            hop = t < 0.25 ? sn(t / 0.25 * .pi) * 32 : 0
            if framesLeft <= 0 {
                hop = 0
                dir = -dir                 // spin around and bolt the other way
                begin(.flee, fleeFrames)
            }

        case .flee:
            x += dir * fleeSpeed
            phase += 0.65
            turnAtEdges()
            if framesLeft <= 0 { begin(.walk, rnd(walkMin, walkMax)) }

        case .lick:
            lickPhase += 0.45
            if framesLeft <= 0 { begin(.walk, rnd(walkMin, walkMax)) }

        case .stretch:
            if framesLeft <= 0 { begin(.walk, rnd(walkMin, walkMax)) }

        case .swat, .nap:
            lickPhase += 1
            if framesLeft <= 0 { begin(.walk, rnd(walkMin, walkMax)) }
        }
        needsDisplay = true
    }

    // Once fully off one side, come back from that side at a new random height.
    func turnAtEdges() {
        if (dir > 0 && x > area.width) || (dir < 0 && x < -CW) {
            dir = -dir
            pickLane()
        }
    }

    // Anywhere from near the top of the screen down to just above the "Locked" banner.
    func pickLane() {
        let lowest = Int(area.height) - 150 - 95, highest = 10
        laneTop = CGFloat(lowest > highest ? Int.random(in: highest...lowest) : lowest)
    }

    func tryBeginJump() -> Bool {
        let target = max(laneTop - CGFloat(Int.random(in: jumpMinRise...jumpMaxRise)), 10)
        if laneTop - target < CGFloat(jumpMinRise) * 0.75 { return false }   // already near the top
        jumpFrom = laneTop
        jumpTo = target
        begin(.jump, jumpFrames)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.clear(bounds)
        let p = Painter(g: g)
        withHalo(g, blur: 4) {
            p.save()
            if dir < 0 { p.translate(CW, 0); p.scale(-1, 1) }   // face left
            p.translate(0, TopPad)
            switch activity {
            case .walk: drawWalking(p, scared: false)
            case .flee: drawWalking(p, scared: true)
            case .scared: drawScared(p)
            case .lick: drawLicking(p)
            case .stretch: drawStretching(p)
            case .swat: drawSwatting(p)
            case .jump: drawJumping(p)
            case .nap: drawNapping(p)
            }
            p.restore()
        }
    }

    // Normal walk, or (scared) a flat-out run with a puffed-up tail and wide eyes.
    func drawWalking(_ p: Painter, scared: Bool) {
        let bob = abs(sn(phase)) * (scared ? 6 : 3)
        let swing = sn(phase) * (scared ? 40 : 28)
        let sway = sn(phase * 0.5) * 12

        leg(p, FurDark, 72, 92 - bob, -swing)      // far legs (darker, behind the body)
        leg(p, FurDark, 142, 92 - bob, swing)

        if scared {
            puffedTail(p, 55, 80 - bob, 30, 66 - bob, 16, 40, 22, 18)
        } else {
            p.bezier(Fur, 11, 55, 80 - bob, 28, 72 - bob, 22 + sway, 42, 38 + sway, 24)
        }

        p.oval(45, 62 - bob, 118, 45, Fur)          // body + stripes
        for i in 0..<3 {
            let k = CGFloat(i)
            p.line(FurDark, 5, 82 + k * 20, 64 - bob, 76 + k * 20, 79 - bob)
        }

        leg(p, Fur, 82, 92 - bob, swing)            // near legs
        leg(p, Fur, 152, 92 - bob, -swing)

        if scared {
            drawHead(p, 168, 62 - bob, 6, .wide, earsFlat: true)
            return
        }
        let blink = Int(phase * 10) % 90 < 4
        drawHead(p, 168, 58 - bob, 0, blink ? .blink : .open)
    }

    // Halloween-cat pose: back arched high, fur bristling, legs stiff, tail puffed straight up, hissing.
    func drawScared(_ p: Painter) {
        let t = progress
        let jitter: CGFloat = t > 0.25 ? sn(CGFloat(framesLeft) * 2.7) * 1.5 : 0   // trembling
        p.translate(jitter, 0)

        leg(p, FurDark, 74, 94, -7, Ground - 94)
        leg(p, FurDark, 140, 94, 7, Ground - 94)
        puffedTail(p, 58, 80, 44, 60, 40, 36, 50, 12)

        // arched back
        let a0 = pt(48, 98), a1 = pt(54, 18), a2 = pt(152, 18), a3 = pt(160, 94)
        p.g.beginPath()
        p.g.move(to: a0)
        p.g.addCurve(to: a3, control1: a1, control2: a2)
        p.g.addCurve(to: a0, control1: pt(140, 112), control2: pt(80, 114))
        p.g.closePath()
        p.g.setFillColor(Fur)
        p.g.fillPath()
        // bristling fur along the arch
        for i in 1..<14 {
            let q = bez(CGFloat(i) / 14, a0, a1, a2, a3)
            p.poly(Fur, [pt(q.x - 5, q.y + 3), pt(q.x + 1, q.y - 7), pt(q.x + 5, q.y + 3)])
        }
        for i in 0..<3 {
            let s = bez(0.36 + CGFloat(i) * 0.12, a0, a1, a2, a3)
            p.line(FurDark, 5, s.x, s.y + 4, s.x - 3, s.y + 17)
        }

        leg(p, Fur, 86, 96, -7, Ground - 96)
        leg(p, Fur, 152, 96, 7, Ground - 96)
        drawHead(p, 172, 70, 8, .wide, yawn: 0.6, earsFlat: true)   // head low, ears pinned, hissing
    }

    func drawLicking(_ p: Painter) {
        // Lick in bursts: three licks, then a short pause, repeat.
        let twoPi = CGFloat.pi * 2
        let cycle = CGFloat(fmod(Double(lickPhase), Double(twoPi * 5)))
        let lick: CGFloat = cycle < twoPi * 3 ? max(0, sn(cycle)) : 0
        let pausing = cycle >= twoPi * 3
        let tailSway = sn(lickPhase * 0.15) * 6

        drawSitting(p, tailSway)

        // head, tilted down toward the paw and nodding with each lick
        let hx: CGFloat = 163, hy = 48 + lick * 3
        let tilt: CGFloat = pausing ? 4 : 18
        drawHead(p, hx, hy, tilt, pausing ? .open : .content)

        // raised paw, coming up to the mouth on each lick
        let pawX: CGFloat = 166, pawY = 72 - lick * 5
        p.line(Fur, 11, 148, 86, 160, 98)
        p.line(Fur, 11, 160, 98, pawX, pawY + 4)
        p.oval(pawX - 7, pawY - 5, 14, 11, SockC)

        // tongue, drawn on top of the paw
        if lick > 0.35 {
            p.save()
            p.translate(hx, hy)
            p.rotate(tilt)
            p.oval(-3, 8, 7, 6 + lick * 5, TongueC)
            p.restore()
        }
    }

    // Rotate a point of the standing pose around the hips.
    func pivot(_ px: CGFloat, _ py: CGFloat, _ angleDeg: CGFloat) -> CGPoint {
        let cx: CGFloat = 66, cy: CGFloat = 88
        let r = angleDeg * .pi / 180, c = cs(r), s = sn(r)
        let dx = px - cx, dy = py - cy
        return pt(cx + dx * c - dy * s, cy + dx * s + dy * c)
    }

    // Leg angle that puts a 38pt front leg's paw on the ground from a shoulder at height y.
    func reachAngle(_ y: CGFloat) -> CGFloat {
        let c = max(-1, min(1, (Ground - y) / 38))
        return CGFloat(acos(Double(c)) * 180 / Double.pi)
    }

    // Front legs reach forward, chest drops, rear stays up, tail goes up - and a big yawn at the peak.
    func drawStretching(_ p: Painter) {
        let t = progress
        let s: CGFloat = t < 0.3 ? smooth(t / 0.3) : (t > 0.7 ? smooth((1 - t) / 0.3) : 1)
        let yawn: CGFloat = (t > 0.32 && t < 0.68) ? sn((t - 0.32) / 0.36 * .pi) : 0
        let ang = s * 22   // how far the body tips forward

        let hipFar = pivot(72, 92, ang), hipNear = pivot(82, 92, ang)
        let shFar = pivot(142, 92, ang), shNear = pivot(152, 92, ang)

        leg(p, FurDark, hipFar.x, hipFar.y, 0, Ground - hipFar.y)
        leg(p, FurDark, shFar.x, shFar.y, reachAngle(shFar.y), 38)

        // tail rises up as the cat stretches
        p.bezier(Fur, 11, 55, 80 - s * 4, 28 + s * 14, 72 - s * 22, 22 + s * 10, 42 - s * 26, 38 + s * 4, 24 - s * 18)

        // body + stripes, tipped forward around the hips
        p.save()
        p.translate(66, 88)
        p.rotate(ang)
        p.translate(-66, -88)
        p.oval(45, 62, 118, 45, Fur)
        for i in 0..<3 {
            let k = CGFloat(i)
            p.line(FurDark, 5, 82 + k * 20, 64, 76 + k * 20, 79)
        }
        p.restore()

        leg(p, Fur, hipNear.x, hipNear.y, 0, Ground - hipNear.y)
        leg(p, Fur, shNear.x, shNear.y, reachAngle(shNear.y), 38)

        let head = pivot(168, 58, ang)
        drawHead(p, head.x, head.y, -s * 12, yawn > 0.2 ? .content : .open, yawn: yawn)
    }

    // Sitting up, looking up, batting at a fly buzzing above its head.
    func drawSwatting(_ p: Painter) {
        let f = lickPhase, t = progress

        // Swat cycle (30 frames): raise the paw, swipe up fast, hold, bring it down. Every third cycle just watch.
        let cycleLen: CGFloat = 30
        let n = Int(f / cycleLen)
        let c = CGFloat(fmod(Double(f), Double(cycleLen))) / cycleLen
        var arm: CGFloat = 0
        if n % 3 != 2 {
            if c < 0.4 { arm = 110 * smooth(c / 0.4) }                       // raise paw in front of the chest
            else if c < 0.52 { arm = 110 + 50 * ((c - 0.4) / 0.12) }        // quick swipe up overhead
            else if c < 0.62 { arm = 160 }                                  // hold it up there
            else { arm = 160 * (1 - smooth((c - 0.62) / 0.38)) }            // back down
        }
        let striking = n % 3 != 2 && c >= 0.4 && c < 0.6

        drawSitting(p, sn(f * 0.5) * 8)   // twitchy tail tip
        drawHead(p, 140, 52, -20, .lookUp)

        // swatting arm: gets longer as it reaches up so the paw clears the head
        let sx: CGFloat = 146, sy: CGFloat = 86
        let len = 38 + 38 * min(1, arm / 160)
        let a = arm * .pi / 180
        let px = sx + sn(a) * len, py = sy + cs(a) * len
        p.line(Fur, 11, sx, sy, px, py)
        p.oval(px - 7, py - 5, 14, 11, SockC)
        if striking {
            for i in -1...1 {
                let k = CGFloat(i)
                p.line(rgb(255, 255, 255, 150), 2, px + 10, py + 4 + k * 6, px + 22, py + 10 + k * 6)   // motion lines
            }
        }

        // the fly: buzzes around above the cat's head, darts up when swatted, and leaves at the end
        var fx = 180 + 14 * sn(f * 0.31) + 6 * sn(f * 0.77)
        var fy = -8 + 10 * sn(f * 0.53)
        if striking { fx += 16; fy -= 14 }
        if t > 0.85 {
            let away = (t - 0.85) / 0.15
            fx += away * 60
            fy -= away * 40
        }
        let wingY: CGFloat = Int(f) % 2 == 0 ? 10 : 6
        p.oval(fx - 8, fy - wingY, 8, 7, rgb(220, 235, 255, 150))
        p.oval(fx, fy - wingY, 8, 7, rgb(220, 235, 255, 150))
        p.oval(fx - 5, fy - 4, 11, 8, rgb(30, 30, 30))
    }

    // Crouch, leap with front legs reaching and back legs pushing off, then land.
    func drawJumping(_ p: Painter) {
        let t = progress
        let air = airborne
        let crouch: CGFloat = t < 0.2 ? smooth(t / 0.2) : (t > 0.85 ? smooth((1 - t) / 0.15) : 0)
        let u: CGFloat = air ? (t - 0.2) / 0.65 : 0
        let tilt: CGFloat = air ? -20 + 40 * u : 0   // nose up on the way up, nose down coming in to land
        let dy = crouch * 10                          // body lowers into the crouch

        p.save()
        p.translate(104, 84)
        p.rotate(tilt)
        p.translate(-104, -84)

        let backAng: CGFloat = air ? -60 : 0, frontAng: CGFloat = air ? 60 : 0
        let legLen: CGFloat = air ? 38 : Ground - (92 + dy)

        leg(p, FurDark, 72, 92 + dy, backAng, legLen)
        leg(p, FurDark, 142, 92 + dy, frontAng, legLen)

        if air {
            p.bezier(Fur, 11, 55, 80, 35, 78, 20, 72, 6, 62)   // tail streaming out behind
        } else {
            p.bezier(Fur, 11, 55, 80 + dy, 28, 72 + dy, 22, 42 + dy, 38, 24 + dy * 1.5)
        }

        p.oval(45, 62 + dy, 118, 45, Fur)
        for i in 0..<3 {
            let k = CGFloat(i)
            p.line(FurDark, 5, 82 + k * 20, 64 + dy, 76 + k * 20, 79 + dy)
        }

        leg(p, Fur, 82, 92 + dy, backAng + (air ? 8 : 0), legLen)
        leg(p, Fur, 152, 92 + dy, frontAng - (air ? 8 : 0), legLen)

        drawHead(p, 168, 58 + dy, 0, .open)
        p.restore()
    }

    // Curled up asleep: lying low, head resting on its paws, tail wrapped around the front, breathing, Zzz.
    func drawNapping(_ p: Painter) {
        let f = lickPhase
        // settle down over the first second, wake up and lift the head in the last two-thirds of a second
        let down = min(smooth(f / 30), smooth(CGFloat(framesLeft) / 20))
        let awake = framesLeft < 20 || f < 15
        let breathe = sn(f * 0.1) * 2 * down
        let bodyTop = 62 + 30 * down
        let bodyH = 45 + breathe

        if down < 0.9 {   // legs only show while getting up / lying down
            let len = (Ground - 92) * (1 - down) + 4
            leg(p, FurDark, 72, Ground - len, 0, len)
            leg(p, FurDark, 142, Ground - len, 0, len)
        }

        if down > 0.6 {   // tail wraps around the front along the ground once it's lying down
            p.bezier(Fur, 11, 52, bodyTop + 30, 40, 140, 150, 140, 182, 126)
        } else {
            p.bezier(Fur, 11, 55, bodyTop + 18, 28, bodyTop + 10, 22, 42, 38, 24)
        }

        p.oval(45, bodyTop - breathe, 125, bodyH, Fur)
        for i in 0..<3 {
            let k = CGFloat(i)
            p.line(FurDark, 5, 82 + k * 20, bodyTop + 2 - breathe, 76 + k * 20, bodyTop + 17 - breathe)
        }

        if down < 0.9 {
            let len = (Ground - 92) * (1 - down) + 4
            leg(p, Fur, 82, Ground - len, 0, len)
            leg(p, Fur, 152, Ground - len, 0, len)
        }

        if down > 0.6 {   // front paws tucked under the chin
            p.oval(158, 122, 18, 9, SockC)
            p.oval(172, 125, 18, 9, SockC)
        }

        let hy = 58 + 46 * down
        drawHead(p, 172, hy, 8 * down, awake ? .open : .sleep)

        // Zzz floating up and fading out, staggered
        if !awake {
            let font = NSFont.boldSystemFont(ofSize: 10)
            for i in 0..<3 {
                let u = CGFloat(fmod(Double(f + CGFloat(i) * 25), 75)) / 75   // 0..1 over 2.5 s
                let alpha = 0.9 * sn(u * .pi)
                let size = 0.8 + u * 0.9
                p.save()
                p.translate(196 + u * 30, hy - 20 - u * 70)
                p.scale(size, size)
                if dir < 0 { p.scale(-1, 1); p.translate(-12, 0) }   // keep the letters readable
                ("z" as NSString).draw(at: .zero, withAttributes: [
                    .font: font,
                    .foregroundColor: NSColor(white: 1, alpha: alpha),
                ])
                p.restore()
            }
        }
    }
}

// MARK: - Input blocking (event tap on its own thread)

// Called by macOS for every input event while the tap is installed.
private func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                         refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let blocker = Unmanaged<InputBlocker>.fromOpaque(refcon).takeUnretainedValue()
    return blocker.handle(type, event)
}

final class TapThread: Thread {
    unowned let blocker: InputBlocker
    let ready = DispatchSemaphore(value: 0)

    init(blocker: InputBlocker) {
        self.blocker = blocker
        super.init()
    }

    override func main() {
        blocker.installTap()
        ready.signal()
        if blocker.tap != nil { CFRunLoopRun() }   // the tap's callbacks run inside this loop
    }
}

final class InputBlocker {
    weak var target: NSObject?          // gets lockStateChanged on the main thread
    fileprivate var tap: CFMachPort?
    private let stateLock = NSLock()
    private var _locked = false

    var locked: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _locked
    }

    func setLocked(_ value: Bool) {
        stateLock.lock()
        _locked = value
        stateLock.unlock()
        target?.performSelector(onMainThread: #selector(AppDelegate.lockStateChanged), with: nil, waitUntilDone: false)
    }

    // The tap gets its own high-priority thread so the cat animation can never slow it down
    // (macOS disables a tap that's too slow to answer, and input would leak through).
    func start() -> Bool {
        if tap != nil { return true }
        let thread = TapThread(blocker: self)
        thread.qualityOfService = .userInteractive
        thread.start()
        thread.ready.wait()
        return tap != nil
    }

    fileprivate func installTap() {
        let types: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged,
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .scrollWheel, .tabletPointer, .tabletProximity,
        ]
        var mask: CGEventMask = 0
        for t in types { mask |= CGEventMask(1) << CGEventMask(t.rawValue) }
        // NSEvent types with no CGEventType case: system-defined (media/brightness keys)
        // and trackpad gestures (rotate, begin/end gesture, gesture, magnify, swipe, smart magnify, pressure).
        for raw: UInt64 in [14, 18, 19, 20, 29, 30, 31, 32, 34] { mask |= CGEventMask(1) << raw }

        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: tapCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS switches the tap off if it ever times out - switch it straight back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        // The combo: Control+Esc toggles; never let it through.
        if (type == .keyDown || type == .keyUp)
            && event.getIntegerValueField(.keyboardEventKeycode) == comboKeyCode
            && event.flags.contains(.maskControl) {
            if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                setLocked(!locked)
            }
            return nil
        }

        if locked {
            // Let modifier changes through so Control/Option/Shift/Command can't get "stuck" down.
            if type == .flagsChanged { return Unmanaged.passUnretained(event) }
            return nil   // swallow everything else
        }
        return Unmanaged.passUnretained(event)
    }
}

func accessibilityTrusted(prompt: Bool) -> Bool {
    AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
}

// MARK: - Windows

enum Levels {
    static let shield = NSWindow.Level.screenSaver
    static let cat = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    static let banner = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
}

// Practically invisible window covering a whole screen while locked. It takes focus, so if anything
// slips past the event tap it lands here and is ignored.
final class ShieldWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func keyDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
}

func makeOverlayWindow(_ rect: NSRect, level: NSWindow.Level) -> NSWindow {
    let w = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
    w.backgroundColor = .clear
    w.isOpaque = false
    w.hasShadow = false
    w.level = level
    w.ignoresMouseEvents = true
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    w.isReleasedWhenClosed = false
    return w
}

func menuBarIcon(locked: Bool) -> NSImage {
    NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
        guard let g = NSGraphicsContext.current?.cgContext else { return false }
        renderFace(Painter(g: g), size: 18, locked: locked)
        return true
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    let blocker = InputBlocker()
    var statusItem: NSStatusItem!
    var catView: CatView!
    var catWindow: NSWindow!
    var banner: NSWindow!
    var shields: [NSWindow] = []
    var animTimer: Timer?
    var permissionTimer: Timer?
    var hooked = false
    var showingLocked = false
    var lockedAt = Date()
    var previousApp: NSRunningApplication?
    var lockTimer: Timer?
    var unlockedIcon = menuBarIcon(locked: false)
    var lockedIcon = menuBarIcon(locked: true)

    // Movie mode: lock without the cat (the banner only shows for a moment). Remembered between runs.
    var movieMode = UserDefaults.standard.bool(forKey: "MovieMode")
    var bannerTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // only one copy at a time
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = unlockedIcon
        statusItem.button?.toolTip = "CatLock (\(comboText) to lock / unlock)"

        catView = CatView(frame: NSRect(x: 0, y: 0, width: CW, height: CH))
        catWindow = makeOverlayWindow(catView.frame, level: Levels.cat)
        catWindow.contentView = catView
        banner = makeBanner()

        blocker.target = self
        tryStartBlocking(prompt: true)
        rebuildMenu()
    }

    func applicationWillTerminate(_ notification: Notification) {
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    // Blocking input needs Accessibility permission. Ask once, then keep checking until it's granted.
    func tryStartBlocking(prompt: Bool) {
        if accessibilityTrusted(prompt: prompt) && blocker.start() {
            hooked = true
            permissionTimer?.invalidate()
            permissionTimer = nil
            rebuildMenu()
            return
        }
        if permissionTimer == nil {
            let t = Timer(timeInterval: 1.5, target: self, selector: #selector(checkPermission), userInfo: nil, repeats: true)
            RunLoop.main.add(t, forMode: .common)
            permissionTimer = t
        }
    }

    @objc func checkPermission() { tryStartBlocking(prompt: false) }

    func rebuildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let title = NSMenuItem(title: "CatLock \u{2014} \(comboText) locks & unlocks", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)

        if !hooked {
            let warn = NSMenuItem(title: "\u{26A0}\u{FE0F} Needs Accessibility permission", action: nil, keyEquivalent: "")
            warn.isEnabled = false
            menu.addItem(warn)
            let open = NSMenuItem(title: "Open Accessibility Settings\u{2026}", action: #selector(openAccessibilitySettings), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
        }

        menu.addItem(.separator())
        let lock = NSMenuItem(title: "Lock now", action: #selector(lockNow), keyEquivalent: "")
        lock.target = self
        lock.isEnabled = hooked
        menu.addItem(lock)

        menu.addItem(.separator())
        let colorMenu = NSMenu()
        colorMenu.autoenablesItems = false
        let orange = NSMenuItem(title: "Orange", action: #selector(chooseOrange), keyEquivalent: "")
        orange.target = self
        orange.state = blackCat ? .off : .on
        colorMenu.addItem(orange)
        let black = NSMenuItem(title: "Black", action: #selector(chooseBlack), keyEquivalent: "")
        black.target = self
        black.state = blackCat ? .on : .off
        colorMenu.addItem(black)
        let colorItem = NSMenuItem(title: "Cat color", action: nil, keyEquivalent: "")
        colorItem.submenu = colorMenu
        menu.addItem(colorItem)

        let movie = NSMenuItem(title: "Movie mode (no cat)", action: #selector(toggleMovieMode), keyEquivalent: "")
        movie.target = self
        movie.state = movieMode ? .on : .off
        menu.addItem(movie)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit CatLock", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func lockNow() { blocker.setLocked(true) }

    @objc func chooseOrange() { setBlackCat(false) }
    @objc func chooseBlack() { setBlackCat(true) }

    func setBlackCat(_ black: Bool) {
        blackCat = black   // the cat picks it up on its next frame
        UserDefaults.standard.set(black, forKey: "BlackCat")
        unlockedIcon = menuBarIcon(locked: false)
        lockedIcon = menuBarIcon(locked: true)
        statusItem.button?.image = showingLocked ? lockedIcon : unlockedIcon
        rebuildMenu()
    }

    @objc func toggleMovieMode() {
        movieMode.toggle()
        UserDefaults.standard.set(movieMode, forKey: "MovieMode")
        rebuildMenu()
        guard showingLocked else { return }
        if movieMode {
            stopCat()
            banner.orderOut(nil)
        } else {
            positionBanner()
            banner.orderFrontRegardless()
            startCat()
        }
    }

    @objc func hideBanner() {
        bannerTimer = nil
        if movieMode { banner.orderOut(nil) }
    }

    func startCat() {
        if let vf = NSScreen.screens.first?.visibleFrame { catView.start(area: vf.size) }
        catWindow.orderFrontRegardless()
        tick()
        animTimer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    func stopCat() {
        animTimer?.invalidate()
        animTimer = nil
        catWindow.orderOut(nil)
    }

    @objc func quit() {
        CGAssociateMouseAndMouseCursorPosition(1)
        NSApp.terminate(nil)
    }

    // Runs on the main thread whenever the lock is switched (by the combo, the menu or the failsafe).
    @objc func lockStateChanged() {
        let locked = blocker.locked
        if locked == showingLocked { return }
        showingLocked = locked

        if locked {
            previousApp = NSWorkspace.shared.frontmostApplication
            lockedAt = Date()
            showShields()
            positionBanner()
            banner.orderFrontRegardless()
            if movieMode {
                // just a quick "you're locked" notice, then nothing on screen
                let t = Timer(timeInterval: 3, target: self, selector: #selector(hideBanner), userInfo: nil, repeats: false)
                RunLoop.main.add(t, forMode: .common)
                bannerTimer = t
            } else {
                startCat()
            }
            let h = Timer(timeInterval: 1, target: self, selector: #selector(whileLocked), userInfo: nil, repeats: true)
            RunLoop.main.add(h, forMode: .common)
            lockTimer = h
            CGAssociateMouseAndMouseCursorPosition(0)   // freeze the pointer where it is
        } else {
            stopCat()
            bannerTimer?.invalidate()
            bannerTimer = nil
            lockTimer?.invalidate()
            lockTimer = nil
            banner.orderOut(nil)
            shields.forEach { $0.orderOut(nil) }
            shields = []
            CGAssociateMouseAndMouseCursorPosition(1)
            previousApp?.activate(options: [])
            previousApp = nil
        }
        statusItem.button?.image = locked ? lockedIcon : unlockedIcon
    }

    @objc func tick() {
        guard let vf = NSScreen.screens.first?.visibleFrame else { return }
        catView.step(area: vf.size)
        catWindow.setFrameOrigin(NSPoint(x: vf.minX + catView.x, y: vf.maxY - catView.windowTop - CH))
    }

    // Once a second while locked (with or without the cat): keep the pointer frozen, check the failsafe.
    @objc func whileLocked() {
        CGAssociateMouseAndMouseCursorPosition(0)
        if failsafeMinutes > 0 && Date().timeIntervalSince(lockedAt) > failsafeMinutes * 60 {
            blocker.setLocked(false)
        }
    }

    func showShields() {
        shields = NSScreen.screens.map { screen in
            let w = ShieldWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.backgroundColor = NSColor.black.withAlphaComponent(0.01)
            w.isOpaque = false
            w.hasShadow = false
            w.level = Levels.shield
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.isReleasedWhenClosed = false
            w.setFrame(screen.frame, display: false)
            w.orderFrontRegardless()
            return w
        }
        NSApp.activate(ignoringOtherApps: true)
        shields.first?.makeKey()
    }

    func makeBanner() -> NSWindow {
        let label = NSTextField(labelWithString: "\u{1F512}  Locked \u{2014} press \(comboText) to unlock")
        label.font = .boldSystemFont(ofSize: 16)
        label.textColor = .white
        label.sizeToFit()
        let padX: CGFloat = 18, padY: CGFloat = 10
        let size = NSSize(width: label.frame.width + padX * 2, height: label.frame.height + padY * 2)
        let box = NSView(frame: NSRect(origin: .zero, size: size))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.88).cgColor
        box.layer?.cornerRadius = 10
        label.frame.origin = NSPoint(x: padX, y: padY)
        box.addSubview(label)
        let w = makeOverlayWindow(box.frame, level: Levels.banner)
        w.contentView = box
        return w
    }

    func positionBanner() {
        guard let vf = NSScreen.screens.first?.visibleFrame else { return }
        let s = banner.frame.size
        banner.setFrameOrigin(NSPoint(x: vf.midX - s.width / 2, y: vf.minY + 40))
    }
}

// MARK: - App icon (used by build.sh: CatLock --render-icon out.png)

func renderAppIcon(to path: String) {
    blackCat = false   // the app icon is always the orange tabby
    let size = 1024
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let g = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    g.translateBy(x: 0, y: CGFloat(size))
    g.scaleBy(x: 1, y: -1)   // y-down, like the rest of the drawing code
    let bg = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                    cornerWidth: 185, cornerHeight: 185, transform: nil)
    g.addPath(bg)
    g.setFillColor(rgb(255, 241, 224))
    g.fillPath()
    let p = Painter(g: g)
    p.save()
    p.translate(132, 112)
    renderFace(p, size: 760, locked: false)
    p.restore()
    guard let image = g.makeImage(),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { exit(1) }
    do { try data.write(to: URL(fileURLWithPath: path)) } catch { exit(1) }
}

// MARK: - Main

let args = CommandLine.arguments
if args.count >= 3 && args[1] == "--render-icon" {
    renderAppIcon(to: args[2])
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    app.run()
}
