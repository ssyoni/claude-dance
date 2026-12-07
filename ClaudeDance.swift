import Cocoa

// 사용법: ClaudeDance [메시지] [--style bounce|wiggle|spin|jump|windmill|drive|snowman|dragon|roar|xmas|swim] [--species 종|all] [--position top|top-left|top-right|bottom|bottom-left|bottom-right|center] [--duration 초]
//        ClaudeDance species [종 이름|번호|all]   ← 평소에 쓸 종을 고르거나 바꿈 (인자 없으면 미리보기 메뉴)
//        ClaudeDance species preview [종 이름|번호|all]   ← 그 종의 춤을 잠깐 띄워봄
// --duration 으로 지정하지 않으면 10초, 1초에서 60초 사이로 제한
let duration: Double = {
    if let i = CommandLine.arguments.firstIndex(of: "--duration"),
       i + 1 < CommandLine.arguments.count,
       let d = Double(CommandLine.arguments[i + 1]) { return min(max(d, 1), 60) }
    return 10
}()

enum DanceStyle: String, CaseIterable {
    case bounce, wiggle, spin, jump, windmill, drive, snowman, dragon, swim
    // 드래곤 잠옷 Claw'd 의 다른 모션, 캐릭터는 dragon 과 같음
    case roar, xmas
    // 안전모를 쓴 블록 세계 Claw'd
    case mine, build, torch, boom

    // 춤마다 어느 종에 속하는지, 새 춤을 추가하면 여기서 종을 정해야 컴파일됨
    var species: Species {
        switch self {
        case .bounce, .wiggle, .spin, .jump, .windmill, .drive, .snowman: return .basic
        case .dragon, .roar, .xmas: return .dragon
        case .swim: return .swimming
        case .mine, .build, .torch, .boom: return .blocky
        }
    }
}

// 종(캐릭터 분류), 새 종은 case 와 label 만 추가하면 설치 메뉴와 `species` 커맨드에 자동으로 나옴
enum Species: String, CaseIterable {
    case basic = "default", dragon, swimming, blocky

    var label: String {
        switch self {
        case .basic: return "default claude fan art"
        case .dragon: return "dragon claude fan art"
        case .swimming: return "swimming claude fan art"
        case .blocky: return "blocky claude fan art"
        }
    }
    var styles: [DanceStyle] { DanceStyle.allCases.filter { $0.species == self } }
}

// 고른 종은 실행 파일 옆 species 파일에 저장, 훅을 건드리지 않으므로 재시작 없이 바로 적용됨
let speciesFile = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]))
    .deletingLastPathComponent().appendingPathComponent("species")
// 저장된 종, 없거나 all 이면 nil (모든 종에서 무작위)
func savedSpecies() -> Species? {
    guard let raw = try? String(contentsOf: speciesFile, encoding: .utf8) else { return nil }
    return Species(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines))
}

// 시그널 핸들러에서 쓰려고 전역에 둠: 미리보기 프로세스와 메뉴 전 터미널 설정
var previewPID: pid_t = 0
var savedTermios = termios()

// `ClaudeDance species [preview] [선택]`: 종을 고르거나 미리보기를 띄우고 끝냄
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "species" {
    let current = savedSpecies()
    // 메뉴 0번은 all, 1번부터 종
    let choices: [Species?] = [nil] + Species.allCases
    func name(_ sp: Species?) -> String { sp?.label ?? "all (random from every species)" }
    func line(_ i: Int) -> String {
        let sp = choices[i]
        let styles = sp.map { " [\($0.rawValue)]: " + $0.styles.map(\.rawValue).joined(separator: ", ") } ?? ""
        return "\(i). \(name(sp))\(styles)\(sp == current ? "  ← current" : "")"
    }
    func printMenu() {
        print("🎭 Which Claude species should dance?")
        for i in choices.indices { print("  " + line(i)) }
    }
    // 번호, 이름, all 을 메뉴 번호로 바꿈
    func parse(_ s: String) -> Int? {
        let input = s.lowercased()
        if input == "all" { return 0 }
        if let n = Int(input), choices.indices.contains(n) { return n }
        return Species.allCases.firstIndex { $0.rawValue == input }.map { $0 + 1 }
    }
    // 실제 춤 창을 띄워 미리보기, 말풍선에는 종 이름을 씀
    func preview(_ sp: Species?, seconds: Int) -> Process {
        let p = Process()
        p.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        p.arguments = [sp?.label ?? "all", "--species", sp?.rawValue ?? "all", "--duration", "\(seconds)"]
        // 출력을 물려주지 않아야 /dance 처럼 출력을 기다리는 쪽이 미리보기가 끝날 때까지 멈추지 않음
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        return p
    }
    func fail(_ s: String) -> Never {
        print("❌ Unknown species: \(s)")
        printMenu()
        exit(1)
    }

    let args = Array(CommandLine.arguments.dropFirst(2))
    // `species preview [선택]`: 6초 동안 미리보기만 띄움, 선택이 없으면 현재 종
    if args.first == "preview" {
        var target = current
        if args.count > 1 {
            guard let n = parse(args[1]) else { fail(args[1]) }
            target = choices[n]
        }
        _ = preview(target, seconds: 6)
        print("👀 Previewing \(name(target)) on screen.")
        exit(0)
    }

    var picked: Int
    if let arg = args.first {
        guard let n = parse(arg) else { fail(arg) }
        picked = n
    } else {
        // 터미널이 아니면(예: /dance 커맨드) 메뉴만 보여줌
        guard isatty(0) != 0, isatty(1) != 0 else {
            printMenu()
            print("To switch: ClaudeDance species <number|name>  ·  To preview: ClaudeDance species preview <number|name>")
            exit(0)
        }
        // 화살표로 고르는 메뉴, 커서가 간 종의 춤을 화면에 바로 띄움
        func out(_ s: String) { fputs(s, stdout); fflush(stdout) }
        func readByte(_ timeoutMs: Int32) -> UInt8? {
            var pfd = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
            guard poll(&pfd, 1, timeoutMs) > 0 else { return nil }
            var c: UInt8 = 0
            return read(0, &c, 1) == 1 ? c : nil
        }
        print("🎭 Which Claude species should dance?")
        print("   ↑↓ move · Enter select · q cancel (the highlighted species dances on screen as a preview)")
        var saved = termios(), raw = termios()
        tcgetattr(0, &saved)
        savedTermios = saved
        raw = saved
        cfmakeraw(&raw)
        tcsetattr(0, TCSANOW, &raw)
        var sel = choices.firstIndex(of: current) ?? 0
        var running: Process?
        // 터미널을 닫거나 프로세스가 죽어도 미리보기 창이 남지 않게 함
        for sig in [SIGHUP, SIGTERM, SIGINT] {
            signal(sig) { _ in
                if previewPID > 0 { kill(previewPID, SIGTERM) }
                tcsetattr(0, TCSANOW, &savedTermios)
                _exit(1)
            }
        }
        func draw(redraw: Bool) {
            var s = redraw ? "\u{1B}[\(choices.count)A" : ""
            for i in choices.indices {
                s += "\r\u{1B}[2K" + (i == sel ? "\u{1B}[1;38;5;173m▶ \(line(i))\u{1B}[0m" : "  \(line(i))") + "\r\n"
            }
            out(s)
        }
        func move(to n: Int) {
            sel = (n + choices.count) % choices.count
            draw(redraw: true)
            running?.terminate()
            running = preview(choices[sel], seconds: 60)
            previewPID = running?.processIdentifier ?? 0
        }
        out("\u{1B}[?25l")
        draw(redraw: false)
        running = preview(choices[sel], seconds: 60)
        previewPID = running?.processIdentifier ?? 0
        var result: Int?
        loop: while let c = readByte(-1) {
            switch c {
            case 13, 10: result = sel; break loop
            case 3, UInt8(ascii: "q"): break loop
            case UInt8(ascii: "k"): move(to: sel - 1)
            case UInt8(ascii: "j"): move(to: sel + 1)
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                let n = Int(c - UInt8(ascii: "0"))
                if choices.indices.contains(n) { move(to: n) }
            case 27:
                // ESC [ A/B 는 화살표, ESC 만 누르면 취소
                guard readByte(50) == UInt8(ascii: "[") else { break loop }
                switch readByte(50) {
                case UInt8(ascii: "A"): move(to: sel - 1)
                case UInt8(ascii: "B"): move(to: sel + 1)
                default: break
                }
            default: break
            }
        }
        running?.terminate()
        out("\u{1B}[?25h")
        tcsetattr(0, TCSANOW, &saved)
        guard let r = result else { print("ℹ️  Kept the current species."); exit(0) }
        picked = r
    }

    let sp = choices[picked]
    do {
        try FileManager.default.createDirectory(at: speciesFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ((sp?.rawValue ?? "all") + "\n").write(to: speciesFile, atomically: true, encoding: .utf8)
    } catch {
        print("❌ Could not save: \(speciesFile.path) (\(error.localizedDescription))")
        exit(1)
    }
    print("✅ Species set to \(name(sp)). It applies from the next reply.")
    exit(0)
}

// --style 로 지정하지 않으면 종 안에서 매번 무작위
// 종은 --species 로 주거나, 없으면 저장된 종을 씀
let style: DanceStyle = {
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--style"), i + 1 < args.count,
       let s = DanceStyle(rawValue: args[i + 1]) { return s }
    let species: Species?
    if let i = args.firstIndex(of: "--species"), i + 1 < args.count {
        species = Species(rawValue: args[i + 1])
    } else {
        species = savedSpecies()
    }
    return (species?.styles ?? DanceStyle.allCases).randomElement()!
}()

// 메시지를 주지 않으면 무작위 문구, 전용 문구가 있는 춤은 그 문구를 씀
let phrases: [String] = {
    switch style {
    case .dragon:
        return ["오늘도 활활 불태웠용", "답변 배달 왔용", "분노의 불뿜기"]
    case .swim:
        return ["답변 건져 왔어요", "물 만난 Claude", "오늘도 완영!"]
    case .roar:
        return ["우와와왕", "불기둥 발사했용", "분노의 불뿜기"]
    case .xmas:
        return ["메리 크리스마스용", "눈사람 배달 왔용", "호호 불어 만들었용"]
    case .mine:
        return ["답변 채굴 완료", "한 블록 더 캤어요", "곡괭이질 끝"]
    case .build:
        return ["답변 한 채 지었어요", "블록 쌓기 완료", "튼튼하게 지었어요"]
    case .torch:
        return ["불 밝혔어요", "광석 찾았다!", "동굴 탐험 완료"]
    case .boom:
        return ["펑!", "답변이 폭발했어요", "다시 조립 완료"]
    default:
        return ["답변완료", "기쁨의 댄스", "집에 가고싶은 댄스"]
    }
}()
let message = CommandLine.arguments.count > 1 && !CommandLine.arguments[1].hasPrefix("--") ? CommandLine.arguments[1] : phrases.randomElement()!

// 수영 영법, 무작위 영법에서 시작해 순서대로 바꿔 가며 헤엄침
enum SwimStroke: CaseIterable {
    case freestyle, backstroke, butterfly, breaststroke, kickboard
    var name: String {
        switch self {
        case .freestyle: return "자유형"
        case .backstroke: return "배영"
        case .butterfly: return "접영"
        case .breaststroke: return "평영"
        case .kickboard: return "킥판차기"
        }
    }
}
let swimStart = Int.random(in: 0..<SwimStroke.allCases.count)
// 10초면 3종, 15초 이상이면 5종을 모두 보여줌
let swimCount = min(SwimStroke.allCases.count, max(3, Int(duration / 3)))

enum DancePosition: String {
    case top, topLeft = "top-left", topRight = "top-right"
    case bottom, bottomLeft = "bottom-left", bottomRight = "bottom-right"
    case center
}
// --position 으로 지정하지 않으면 화면 위쪽 가운데
let position: DancePosition = {
    if let i = CommandLine.arguments.firstIndex(of: "--position"),
       i + 1 < CommandLine.arguments.count,
       let p = DancePosition(rawValue: CommandLine.arguments[i + 1]) { return p }
    return .top
}()

final class DanceView: NSView {
    var t: Double = 0
    let orange = NSColor(calibratedRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)   // Claude 오렌지 #D97757

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let w = bounds.width
        let beat = t * 2 * .pi * 2.2                       // 초당 2.2번 들썩
        let step = floor(t * 2.2 * 4).truncatingRemainder(dividingBy: 4)  // 픽셀 느낌 4프레임
        let s: CGFloat = 3                                  // 픽셀 1칸 크기
        let cols = 42.0, top: CGFloat = 52 + 28 * s
        let left = (w - CGFloat(cols) * s) / 2

        // 춤 종류별 움직임
        var hop: CGFloat = 0, tilt: CGFloat = 0, flip: CGFloat = 1
        var armL = 0, armR = 0, legUp = false
        // 회전 중심과 크기, 좌우 이동량
        var pivotY: CGFloat = 52, scale: CGFloat = 1, dx: CGFloat = 0
        switch style {
        case .bounce:
            // 통통 튀며 팔 번갈아 흔들기
            hop = CGFloat(round(abs(sin(beat)) * 6)) * s
            tilt = sin(beat) * 0.12
            armL = step < 2 ? -2 : 0; armR = step < 2 ? 0 : -2
            legUp = Int(step) % 2 == 0
        case .wiggle:
            // 제자리에서 만세하고 좌우로 크게 흔들기
            tilt = sin(beat) * 0.28
            armL = -4; armR = -4
            legUp = tilt > 0
        case .spin:
            // 제자리에서 빙글빙글 돌기
            flip = CGFloat(cos(t * 2 * .pi * 0.9))
            hop = CGFloat(round(abs(sin(beat)) * 2)) * s
            armL = -1; armR = -1
            legUp = Int(step) % 2 == 0
        case .jump:
            // 크게 점프하며 공중에서 만세
            hop = CGFloat(round(max(sin(beat / 2), 0) * 7)) * s
            armL = hop > 0 ? -6 : 0; armR = armL
            legUp = hop > 0
        case .windmill:
            // 몸통 전체가 굴러가듯 360도 돌면서 오른쪽으로 사라졌다가 왼쪽에서 다시 나옴
            // 창 밖으로 완전히 나간 뒤에 반대편에서 들어오도록 이동 구간을 창 너비보다 넓게 잡음
            let span = w + 140
            let dist = CGFloat(t) * 180
            dx = (dist + span / 2).truncatingRemainder(dividingBy: span) - span / 2
            tilt = -dist / 40
            pivotY = top - 14 * s
            scale = 0.7
            armL = -2; armR = -2
            legUp = Int(step) % 2 == 0
        case .drive:
            // 회색 스파크를 타고 왼쪽에서 오른쪽으로 달리다가 창 밖으로 완전히 나가면 왼쪽에서 다시 들어옴
            let span: CGFloat = 450
            dx = (CGFloat(t) * 120 + span / 2).truncatingRemainder(dividingBy: span) - span / 2
            // 노면 따라 덜컹거림
            hop = step == 0 ? s : 0
            pivotY = 104
            scale = 0.5
            // 한 손은 핸들, 한 손은 흔들기
            armL = -1; armR = Int(step) % 2 == 0 ? -6 : -5
        case .snowman:
            // 산타모자를 쓰고 옆에서 눈사람을 만들다가, 다 만들면 만세하며 점프
            dx = -52
            scale = 0.6
            if snowmanBuild < 1 {
                // 눈을 굴리고 토닥토닥
                hop = CGFloat(round(abs(sin(beat)) * 2)) * s
                tilt = -0.08 + sin(beat) * 0.05
                armL = step < 2 ? -1 : 0; armR = step < 2 ? 0 : -3
                legUp = Int(step) % 2 == 0
            } else {
                hop = CGFloat(round(max(sin(beat / 2), 0) * 7)) * s
                armL = hop > 0 ? -6 : 0; armR = armL
                legUp = hop > 0
            }
        case .dragon:
            // 검은 드래곤 잠옷을 입고 날갯짓하며 8자를 그리듯 날아다님, 가는 쪽으로 살짝 기울임
            let fly = t * 0.9
            dx = CGFloat(sin(fly)) * 50
            hop = CGFloat(round((sin(fly * 2) + 1) * 3 + abs(sin(beat / 2)) * 2)) * s
            tilt = -CGFloat(cos(fly)) * 0.08 + sin(beat / 2) * 0.03
            scale = 0.7
            armL = -1; armR = -1
        case .swim:
            // 수경을 쓰고 좌우를 오가며 헤엄침, 영법은 일정 시간마다 바뀜
            scale = 0.8
            legUp = Int(step) % 2 == 0
            switch swimStroke {
            case .freestyle:
                // 팔을 번갈아 크게 저으며 물결 따라 둥실둥실
                dx = CGFloat(sin(t * 0.8)) * 45
                hop = CGFloat(round((sin(beat) + 1) * 1.5)) * s
                tilt = sin(beat) * 0.06
                armL = step < 2 ? -7 : 1; armR = step < 2 ? 1 : -7
            case .backstroke:
                // 하늘을 보며 가슴까지 잠긴 채, 팔을 번갈아 머리 위로 넘김
                dx = CGFloat(sin(t * 0.6)) * 30
                hop = CGFloat(round(sin(beat / 2)) - 2) * s
                tilt = sin(beat / 2) * 0.05
                armL = step < 2 ? -10 : 4; armR = step < 2 ? 4 : -10
            case .butterfly:
                // 두 팔을 함께 크게 돌리며 돌고래처럼 솟았다 잠김
                let wave = sin(beat / 2)
                dx = CGFloat(sin(t * 0.8)) * 40
                hop = CGFloat(round(wave * 4)) * s
                tilt = -cos(beat / 2) * 0.1
                armL = wave > 0 ? -8 : 2; armR = armL
            case .breaststroke:
                // 물속에서 팔을 모아 젓고, 숨 쉴 때 고개를 쏙 내밈
                let wave = sin(beat / 3)
                dx = CGFloat(sin(t * 0.6)) * 40
                hop = CGFloat(round(wave * 5) - 2) * s
                armL = wave > 0.3 ? -3 : 3; armR = armL
            case .kickboard:
                // 킥판을 잡고 발차기만 열심히
                dx = CGFloat(sin(t * 0.7)) * 45
                hop = CGFloat(round((sin(beat * 1.5) + 1) * 0.5) + 3) * s
                armL = -3; armR = -3
            }
        case .roar:
            // 3초 주기: 볼을 부풀리며 숨 들이마시기 → 화난 얼굴로 앞으로 불기둥 → 뿌듯하게 폴짝
            dx = -45
            scale = 0.7
            let ph = roarPhase
            if ph < 0.9 {
                // 숨을 들이마시며 뒤로 젖히고 몸이 부풂
                let q = CGFloat(ph / 0.9)
                tilt = 0.14 * q
                scale = 0.7 + 0.06 * q
                dx -= 4 * q
            } else if ph < 2.2 {
                // 뿜는 순간 반동으로 뒤로 밀렸다가 버팀, 내내 부들부들 떪
                let q = CGFloat((ph - 0.9) / 1.3)
                tilt = -0.06 + CGFloat(sin(t * 60)) * 0.025
                dx += -8 * max(1 - q * 4, 0) + CGFloat(sin(t * 47)) * 1.5
                armL = -4; armR = -4
                legUp = Int(step) % 2 == 0
            } else {
                hop = CGFloat(round(sin((ph - 2.2) / 0.8 * .pi) * 6)) * s
                armL = -6; armR = -6
                legUp = hop > 0
            }
        case .xmas:
            // 산타모자를 쓰고 내려앉아 입으로 눈을 뿜어 눈사람을 만들고, 다 만들면 만세하며 점프
            dx = -52
            scale = 0.6
            armL = -1; armR = -1
            if snowmanBuild < 1 {
                hop = CGFloat(round(abs(sin(beat / 2)) * 1)) * s
                tilt = -0.05 + sin(beat / 2) * 0.02
            } else {
                hop = CGFloat(round(max(sin(beat / 2), 0) * 7)) * s
                armL = hop > 0 ? -6 : 0; armR = armL
                legUp = hop > 0
            }
        case .mine:
            // 곡괭이를 치켜들었다가 오른쪽 블록을 내리침, 블록이 부서지는 동안은 숨 고르기
            dx = -35
            scale = 0.6
            if let hit = mineHitPhase {
                let strike = hit > 0.65
                armR = strike ? 0 : -6
                tilt = strike ? -0.1 : 0.05
                legUp = strike
            } else {
                armR = -2
                hop = CGFloat(round(abs(sin(beat)) * 2)) * s
            }
        case .build:
            // 블록을 하나씩 놓아 오른쪽에 작은 집을 짓고, 다 지으면 만세하며 점프
            dx = -62
            scale = 0.6
            if snowmanBuild < 1 {
                hop = CGFloat(round(abs(sin(beat)) * 2)) * s
                armR = step < 2 ? -4 : -1
                legUp = Int(step) % 2 == 0
            } else {
                hop = CGFloat(round(max(sin(beat / 2), 0) * 7)) * s
                armL = hop > 0 ? -6 : 0; armR = armL
                legUp = hop > 0
            }
        case .torch:
            // 어두운 동굴에서 두리번거리다 횃불을 꽂고, 밝아지면 찾아낸 광석을 들고 폴짝폴짝
            dx = -40
            scale = 0.6
            let p = t / duration
            if p < 0.2 {
                tilt = sin(t * 3) * 0.1
                legUp = Int(step) % 2 == 0
            } else if p < 0.45 {
                armR = -1
            } else {
                hop = CGFloat(round(max(sin(beat / 2), 0) * 5)) * s
                armL = -6; armR = -6
                legUp = hop > 0
            }
        case .boom:
            // 하얗게 깜빡이며 부풀다가 펑 터져 블록 조각으로 흩어지고, 다시 모여 머쓱하게 돌아옴
            let ph = boomPhase
            scale = boomScale
            if ph < 0.45 {
                let q = ph / 0.45
                scale = boomScale * (1 + CGFloat(q) * 0.15)
                dx = CGFloat(sin(t * 60) * q) * 2
                armL = -2; armR = -2
            } else if ph >= 0.9 {
                hop = CGFloat(round(sin((ph - 0.9) / 0.1 * .pi) * 3)) * s
                armR = -3
            }
        }

        if style == .snowman || style == .xmas { drawSnowman(ctx, cx: w / 2 + 55, progress: snowmanBuild) }
        let boomHidden = style == .boom && boomPhase >= 0.45 && boomPhase < 0.9
        switch style {
        case .mine:
            // 캐는 블록은 흙 → 돌 → 광석 순서, 부서지는 동안은 그리지 않음
            if mineHitPhase != nil {
                drawBlock(ctx, x: w / 2 + 30, y: 44, size: 30, kind: mineKind, crack: mineCracks)
            }
        case .build:
            drawHouse(ctx, x: w / 2 + 18, progress: snowmanBuild)
        case .torch:
            drawCave(ctx, w: w)
        default:
            break
        }

        // 운전석에 앉은 Claw'd 가 차 중앙보다 조금 앞쪽에 오도록 차 위치를 잡음
        let carLeft = w / 2 + dx - 30.5 * s
        var glass: [CGRect] = []
        if style == .drive {
            glass = drawCar(ctx, left: carLeft, bump: hop, s: s)
        } else if style != .swim && !boomHidden {
            // 그림자
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.2 - hop / 150).cgColor)
            let shadowW = (32 * s - hop) * scale
            ctx.fill(CGRect(x: w / 2 + dx - shadowW / 2, y: 44, width: shadowW, height: s * 1.5))
        }

        ctx.saveGState()
        // 차에 탄 경우 유리창 안쪽만 보이게 함
        if style == .drive { ctx.clip(to: glass) }
        ctx.translateBy(x: w / 2 + dx, y: pivotY + hop)
        ctx.rotate(by: tilt)
        ctx.scaleBy(x: flip * scale, y: scale)
        ctx.translateBy(x: -w / 2, y: -pivotY)
        // 터져서 흩어진 동안은 몸을 그리지 않음
        if boomHidden { ctx.clip(to: CGRect.zero) }

        func cell(_ c: Int, _ r: Int, _ cw: Int, _ rh: Int) -> CGRect {
            CGRect(x: left + CGFloat(c) * s, y: top - CGFloat(r + rh) * s, width: CGFloat(cw) * s, height: CGFloat(rh) * s)
        }
        func px(_ c: Int, _ r: Int, _ cw: Int = 1, _ rh: Int = 1) { ctx.fill(cell(c, r, cw, rh)) }

        // 드래곤 날개와 꼬리는 몸통 뒤에 그림
        if (style.species == .dragon) { drawDragonBack(cell, wingUp: step < 2, tailUp: Int(step) % 2 == 0) }

        ctx.setFillColor((boomFlash ? NSColor.white : orange).cgColor)
        px(5, 0, 32, 23)                                    // 몸통
        // 팔
        px(0, 11 + armL, 5, 6)
        px(37, 11 + armR, 5, 6)
        // 다리
        for (c, lifted) in [(5, legUp), (10, !legUp), (30, legUp), (35, !legUp)] {
            px(c, 23, 2, lifted ? 3 : 5)
        }
        // 수영할 때는 파란 끈에 하늘색 렌즈 수경을 씀
        if style == .swim {
            ctx.setFillColor(NSColor(calibratedRed: 0.12, green: 0.36, blue: 0.75, alpha: 1).cgColor)
            px(5, 7, 32, 2)
            px(8, 3, 6, 10); px(28, 3, 6, 10)
            ctx.setFillColor(NSColor(calibratedRed: 0.7, green: 0.92, blue: 1, alpha: 1).cgColor)
            px(9, 4, 4, 8); px(29, 4, 4, 8)
            // 킥판은 몸 앞에 들고 두 손을 위에 올림
            if swimStroke == .kickboard {
                ctx.setFillColor(NSColor(calibratedRed: 0.62, green: 0.68, blue: 0.76, alpha: 1).cgColor)
                px(1, 11, 40, 8)
                ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.85, blue: 0.25, alpha: 1).cgColor)
                px(2, 12, 38, 6)
                ctx.setFillColor(orange.cgColor)
                px(0, 10, 5, 3); px(37, 10, 5, 3)
            }
        }
        // 눈 (가끔 깜빡)
        ctx.setFillColor(NSColor.black.cgColor)
        let blink = t.truncatingRemainder(dividingBy: 1.6) < 0.12
        if blink { px(10, 9, 2, 1); px(30, 9, 2, 1) }
        else if style == .swim && swimStroke == .backstroke { px(10, 5, 2, 3); px(30, 5, 2, 3) }   // 배영은 하늘을 봄
        else { px(10, 5, 2, 6); px(30, 5, 2, 6) }
        // 차를 탈 때는 아이코스를 물고 있음
        if style == .drive {
            // 히츠 필터, 홀더, 홀더 끝 캡, 가열 중 LED
            ctx.setFillColor(NSColor(calibratedRed: 0.93, green: 0.87, blue: 0.74, alpha: 1).cgColor)
            px(22, 12, 4, 2)
            ctx.setFillColor(NSColor(calibratedWhite: 0.93, alpha: 1).cgColor)
            px(26, 12, 13, 2)
            ctx.setFillColor(NSColor(calibratedWhite: 0.3, alpha: 1).cgColor)
            px(39, 12, 2, 2)
            ctx.setFillColor(NSColor(calibratedRed: 0.55, green: 0.85, blue: 1, alpha: 1).cgColor)
            px(33, 12, 2, 1)
            // 3초마다 한 번씩 증기를 내뿜음
            let puff = t.truncatingRemainder(dividingBy: 3)
            if puff > 2 {
                let p = puff - 2
                ctx.setFillColor(NSColor.white.withAlphaComponent(0.85 * (1 - p)).cgColor)
                for i in 0..<3 {
                    px(19 - i * 2, 10 - Int(p * 8) - i * 2, 2 + i, 1)
                }
            }
        }
        // 드래곤은 후드를 쓰고 초록 눈을 뜸, 브레스를 쏠 때는 입을 벌림
        if (style.species == .dragon) { drawDragonHood(cell, px, face: dragonFace(blink: blink)) }
        // 눈사람 만들 때는 산타모자를 씀
        if style == .snowman || style == .xmas {
            let red = NSColor(calibratedRed: 0.84, green: 0.13, blue: 0.16, alpha: 1)
            ctx.setFillColor(red.cgColor)
            let line = NSColor(calibratedRed: 0.62, green: 0.68, blue: 0.76, alpha: 1)
            // 위로 갈수록 좁아지며 오른쪽으로 기울어지는 모자
            ctx.setFillColor(red.cgColor)
            for k in 0..<7 { px(6 + k * 3, -4 - k * 2, 30 - k * 4, 3) }
            // 끝이 오른쪽으로 축 늘어짐
            px(28, -17, 7, 3)
            px(33, -15, 3, 2)
            // 흰 털 테두리와 방울, 흰 화면에서도 보이도록 외곽선을 둠
            ctx.setFillColor(line.cgColor)
            px(2, -5, 38, 6)
            px(33, -14, 8, 8)
            ctx.setFillColor(NSColor.white.cgColor)
            px(3, -4, 36, 4)
            px(34, -13, 6, 6)
        }
        // 크리스마스 드래곤은 빨간 목도리를 두름
        if style == .xmas {
            ctx.setFillColor(NSColor(calibratedRed: 0.84, green: 0.13, blue: 0.16, alpha: 1).cgColor)
            px(5, 15, 32, 3)
            px(28, 18, 4, 5)
            ctx.setFillColor(NSColor(calibratedRed: 0.2, green: 0.55, blue: 0.3, alpha: 1).cgColor)
            px(5, 16, 32, 1)
        }
        if style.species == .blocky { drawBlockyGear(ctx, px, armR: armR) }
        ctx.restoreGState()

        if style == .swim { drawWater(ctx, w: w, cx: w / 2 + dx, step: step, s: s) }

        // 눈 내림
        if style == .snowman || style == .xmas {
            for i in 0..<16 {
                let fi = Double(i)
                let fall = (t * (0.18 + 0.04 * Double(i % 3)) + fi * 0.137).truncatingRemainder(dividingBy: 1)
                let x = (fi * 0.618).truncatingRemainder(dividingBy: 1) * Double(w) + sin(t * 1.5 + fi) * 8
                let y = 160 - fall * 125
                let r: CGFloat = i % 3 == 0 ? 2.5 : 1.8
                let a = CGFloat(min(fall * 6, 1) * min((1 - fall) * 6, 1))
                ctx.setFillColor(NSColor.white.withAlphaComponent(0.95 * a).cgColor)
                ctx.setStrokeColor(NSColor(calibratedRed: 0.6, green: 0.7, blue: 0.82, alpha: 0.7 * a).cgColor)
                ctx.setLineWidth(0.8)
                let rect = CGRect(x: CGFloat(x) - r, y: CGFloat(y) - r, width: r * 2, height: r * 2)
                ctx.fillEllipse(in: rect)
                ctx.strokeEllipse(in: rect)
            }
        }

        // 차를 탄 경우 반짝이 대신 담배 연기와 배기 연기
        if style == .drive {
            // 입가에서 피어오른 담배 연기가 달리는 반대쪽 위로 흩날림, 내뿜는 순간에는 더 짙고 크게
            let mouthX = w / 2 + dx + 1.5
            let mouthY = pivotY + hop + (top - 13 * s - pivotY) * scale
            let exhale: CGFloat = t.truncatingRemainder(dividingBy: 3) > 2 ? 1.6 : 1
            for i in 0..<6 {
                let p = CGFloat((t * 0.8 + Double(i) / 6).truncatingRemainder(dividingBy: 1))
                let r = (2 + 7 * p) * exhale
                let fadeIn = min(p * 8, 1)
                ctx.setFillColor(NSColor(calibratedWhite: 0.88, alpha: min(0.5 * exhale * (1 - p) * fadeIn, 0.85)).cgColor)
                ctx.fillEllipse(in: CGRect(x: mouthX - p * 70 - r, y: mouthY + 2 + p * 32 + sin(p * 9 + CGFloat(i)) * 3 - r, width: r * 2, height: r * 2))
            }
            for i in 0..<3 {
                let p = CGFloat((t * 1.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
                let r = 3 + 5 * p
                ctx.setFillColor(NSColor(calibratedWhite: 0.6, alpha: 0.5 * (1 - p)).cgColor)
                ctx.fillEllipse(in: CGRect(x: carLeft - 2 - p * 36 - r, y: 58 + p * 12 - r, width: r * 2, height: r * 2))
            }
        }
        // 드래곤 브레스, 모션마다 방향과 재료(불·눈)가 다름
        if let p = breath {
            // 입 가운데(21칸, 14.5줄)를 몸과 같은 변환으로 창 좌표로 옮김
            let vx = (left + 21 * s - w / 2) * flip * scale, vy = (top - 14.5 * s - pivotY) * scale
            let mouth = CGPoint(x: w / 2 + dx + vx * cos(tilt) - vy * sin(tilt),
                                y: pivotY + hop + vx * sin(tilt) + vy * cos(tilt))
            switch style {
            case .dragon:
                // 날아가는 쪽으로 뿜음
                drawBreath(ctx, from: mouth, angle: cos(t * 0.9) >= 0 ? 0 : .pi, p: p, length: 100, snow: false)
            case .roar:
                // 앞으로 쭉 뻗는 굵은 불기둥
                drawBreath(ctx, from: mouth, angle: 0.08, p: p, length: 150, snow: false, thickness: 1.6)
            case .xmas:
                // 오른쪽 아래 눈사람 쪽으로 눈을 뿜음
                drawBreath(ctx, from: mouth, angle: -0.25, p: p, length: 95, snow: true)
            default: break
            }
        }
        // 포효 뒤에는 콧구멍에서 연기가 몽글몽글 올라와 양옆으로 퍼짐
        if style == .roar && roarPhase >= 2.2 {
            let q = CGFloat((roarPhase - 2.2) / 0.8)
            let nose = CGPoint(x: w / 2 + dx, y: pivotY + hop + (top - 12 * s - pivotY) * scale)
            for side: CGFloat in [-1, 1] {
                for k in 0..<3 {
                    let qk = min(max(q * 1.4 - CGFloat(k) * 0.2, 0), 1)
                    guard qk > 0 else { continue }
                    let r = 2.5 + qk * 4
                    let rect = CGRect(x: nose.x + side * (36 + qk * 16) - r, y: nose.y - 4 + qk * 12 - r, width: r * 2, height: r * 2)
                    ctx.setFillColor(NSColor(calibratedWhite: 0.92, alpha: 0.9 * (1 - qk)).cgColor)
                    ctx.fillEllipse(in: rect)
                    ctx.setStrokeColor(NSColor(calibratedWhite: 0.55, alpha: 0.7 * (1 - qk)).cgColor)
                    ctx.setLineWidth(1)
                    ctx.strokeEllipse(in: rect)
                }
            }
        }
        switch style {
        case .mine:
            drawMineChips(ctx, cx: w / 2 + 45)
        case .torch:
            drawCaveLight(ctx, w: w, lamp: CGPoint(x: w / 2 + dx, y: pivotY + hop + (top + 4.5 * s - pivotY) * scale))
        case .boom:
            drawBoom(ctx, left: left, top: top, s: s, cx: w / 2)
        default:
            break
        }
        // 반짝이
        for i in 0..<5 where ![.drive, .snowman, .swim].contains(style) && ![.dragon, .blocky].contains(style.species) {
            let ph = t * 3 + Double(i) * 1.3
            let a = (sin(ph) + 1) / 2
            let sx = w / 2 + cos(Double(i) * 1.26 + t) * 95
            let sy = 100 + sin(Double(i) * 1.26 + t) * 45
            NSAttributedString(string: "✦", attributes: [
                .font: NSFont.systemFont(ofSize: 10 + 6 * a),
                .foregroundColor: orange.withAlphaComponent(0.4 + 0.6 * a)
            ]).draw(at: CGPoint(x: sx - 6, y: sy - 8))
        }

        // 말풍선
        let font = NSFont.systemFont(ofSize: 15, weight: .bold)
        let str = NSAttributedString(string: message, attributes: [.font: font, .foregroundColor: NSColor.white])
        let sz = str.size()
        let bw = sz.width + 28, bh: CGFloat = 30
        let bubble = CGRect(x: (w - bw) / 2, y: 6, width: bw, height: bh)
        ctx.setFillColor(NSColor(calibratedWhite: 0.13, alpha: 0.92).cgColor)
        ctx.addPath(CGPath(roundedRect: bubble, cornerWidth: 15, cornerHeight: 15, transform: nil))
        ctx.fillPath()
        str.draw(at: CGPoint(x: bubble.midX - sz.width / 2, y: bubble.midY - sz.height / 2))
    }

    // 드래곤 잠옷 색, 어두운 배경에서도 보이도록 밝은 외곽선을 둠
    let dragonSkin = NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.19, alpha: 1)
    let dragonWing = NSColor(calibratedRed: 0.24, green: 0.26, blue: 0.34, alpha: 1)
    let dragonLine = NSColor(calibratedRed: 0.55, green: 0.6, blue: 0.72, alpha: 1)

    // 브레스를 뿜는 중이면 진행도(0~1), 아니면 nil
    var breath: CGFloat? {
        switch style {
        case .dragon:
            // 2.5초마다 1.2초 동안
            let c = t.truncatingRemainder(dividingBy: 2.5)
            return c > 1.3 ? CGFloat((c - 1.3) / 1.2) : nil
        case .roar:
            // 포효 주기의 0.8~2.2초
            let ph = roarPhase
            return ph >= 0.9 && ph < 2.2 ? CGFloat((ph - 0.9) / 1.3) : nil
        case .xmas:
            // 눈사람 한 부분마다 한 번씩 뿜음
            return xmasPuff.flatMap { $0.p > 0 ? $0.p : nil }
        default:
            return nil
        }
    }

    // 포효 주기 안에서의 시간 (0~3초)
    var roarPhase: Double { t.truncatingRemainder(dividingBy: 3) }

    // 입에서 angle 방향으로 뿜는 픽셀 입자
    // 불은 하얗고 노란 불이 멀어질수록 주황·빨강으로 식으며 위로 피어오르고, 끝나면 검은 연기가 남음
    // 눈은 하얀 눈송이가 퍼지며 살짝 가라앉음, 흰 화면에서도 보이도록 하늘색 외곽선을 둠
    func drawBreath(_ ctx: CGContext, from mouth: CGPoint, angle: CGFloat, p: CGFloat, length: CGFloat, snow: Bool, thickness: CGFloat = 1) {
        let ux = cos(angle), uy = sin(angle)
        let start = CGPoint(x: mouth.x + ux * 4, y: mouth.y + uy * 4)
        let power = min(p * 6, 1) * min((1 - p) * 5, 1)
        let reach = min(p * 5, 1) * length
        let n = 70
        for i in (0..<n).reversed() {
            // 입자마다 한 번 날아갈 때 정해진 방향으로 퍼지고, 살짝 일렁임
            let life = t * 2.4 + Double(i) / Double(n)
            let k = CGFloat(life.truncatingRemainder(dividingBy: 1))
            let seed = Double(i) * 78.233 + floor(life) * 12.9898
            let jitter = CGFloat((sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1))
            let d = k * length + CGFloat(sin(seed * 3)) * 4
            guard d < reach else { continue }
            let side = jitter * (1.5 + k * 18) * thickness + CGFloat(sin(t * 20 + Double(i))) * 1.5
            let drift = snow ? -k * k * 8 : k * k * 12
            let x = start.x + ux * d - uy * side
            let y = start.y + uy * d + ux * side + drift
            let alpha = power * min((1 - k) * 2.2, 1)
            if snow {
                let size = (2 + round(k * 3)) * 1.5
                ctx.setFillColor(NSColor(calibratedRed: 0.6, green: 0.72, blue: 0.86, alpha: alpha).cgColor)
                ctx.fill(CGRect(x: x - size / 2 - 1, y: y - size / 2 - 1, width: size + 2, height: size + 2))
                ctx.setFillColor(NSColor.white.withAlphaComponent(alpha).cgColor)
                ctx.fill(CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
                continue
            }
            let size = (2 + round(k * 5 * thickness)) * 1.5
            let color: NSColor
            switch k {
            case ..<0.15: color = NSColor(calibratedRed: 1, green: 0.97, blue: 0.8, alpha: 1)
            case ..<0.4: color = NSColor(calibratedRed: 1, green: 0.82, blue: 0.2, alpha: 1)
            case ..<0.7: color = NSColor(calibratedRed: 1, green: 0.47, blue: 0.1, alpha: 1)
            default: color = NSColor(calibratedRed: 0.82, green: 0.16, blue: 0.08, alpha: 1)
            }
            ctx.setFillColor(color.withAlphaComponent(alpha).cgColor)
            ctx.fill(CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
        }
        // 불을 다 뿜고 나면 입가에 검은 연기가 조금 남음
        if !snow && p > 0.75 {
            let q = (p - 0.75) / 0.25
            ctx.setFillColor(NSColor(calibratedWhite: 0.35, alpha: 0.6 * (1 - q)).cgColor)
            for i in 0..<3 {
                let r = 2 + q * 4 + CGFloat(i)
                let d = 6 + CGFloat(i) * 6
                ctx.fillEllipse(in: CGRect(x: start.x + ux * d - r, y: start.y + uy * d + 4 + q * 14 + CGFloat(i) * 3 - r, width: r * 2, height: r * 2))
            }
        }
    }

    // 픽셀 행 목록을 외곽선 → 채움 순으로 그림, mirror 면 좌우 대칭으로 한 벌 더 그림
    // 축소하면 행 경계에 틈이 보이므로 행을 한 경로로 묶어 한 번에 칠함
    func dragonRows(_ cell: (Int, Int, Int, Int) -> CGRect, _ rows: [(Int, Int, Int)], fill: NSColor, mirror: Bool) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let all = mirror ? rows + rows.map { ($0.0, 41 - $0.1 - $0.2 + 1, $0.2) } : rows
        ctx.addRects(all.map { cell($0.1 - 1, $0.0 - 1, $0.2 + 2, 3) })
        ctx.setFillColor(dragonLine.cgColor)
        ctx.fillPath()
        ctx.addRects(all.map { cell($0.1, $0.0, $0.2, 1) })
        ctx.setFillColor(fill.cgColor)
        ctx.fillPath()
    }

    // 몸통 뒤에 가려지는 날개와 꼬리, 행은 (r, 시작 칸, 길이)
    func drawDragonBack(_ cell: (Int, Int, Int, Int) -> CGRect, wingUp: Bool, tailUp: Bool) {
        let up = [(-6, 44, 4), (-5, 41, 8), (-4, 39, 11), (-3, 34, 17), (-2, 34, 17), (-1, 34, 16),
                  (0, 34, 15), (1, 34, 13), (2, 34, 10), (3, 34, 7), (4, 34, 5)]
        let down = [(4, 34, 6), (5, 34, 9), (6, 34, 12), (7, 34, 15), (8, 34, 17), (9, 34, 18),
                    (10, 34, 16), (11, 34, 13), (12, 34, 11), (13, 34, 9)]
        dragonRows(cell, wingUp ? up : down, fill: dragonWing, mirror: true)
        // 왼쪽 아래로 뻗었다가 위로 말려 올라가는 꼬리, 끝에 지느러미
        let lift = tailUp ? -1 : 0
        dragonRows(cell, [(20, -4, 12), (19, -8, 6), (18 + lift, -11, 5), (17 + lift, -13, 4),
                        (14 + lift, -17, 5), (15 + lift, -17, 6), (16 + lift, -16, 5)],
                   fill: dragonSkin, mirror: false)
    }

    // 머리 후드와 귀, 뿔, 초록 눈
    // 드래곤 표정, 포효할 때는 단계마다 바뀜
    enum DragonFace { case normal, blink, open, puff, angry, happy }

    func dragonFace(blink: Bool) -> DragonFace {
        if style == .roar {
            let ph = roarPhase
            if ph < 0.9 { return .puff }
            if ph < 2.2 { return .angry }
            return .happy
        }
        if breath != nil { return .open }
        return blink ? .blink : .normal
    }

    // 머리 후드와 귀, 뿔, 초록 눈과 표정
    func drawDragonHood(_ cell: (Int, Int, Int, Int) -> CGRect, _ px: (Int, Int, Int, Int) -> Void, face: DragonFace) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        var hood = [(0, 5, 32), (1, 5, 32), (2, 5, 32), (3, 5, 32)]
        for r in 4...12 { hood.append((r, 5, 3)) }
        // 귀는 바깥 위로 비스듬히, 가운데는 작은 뿔 두 개
        hood += [(-1, 6, 6), (-2, 4, 5), (-3, 3, 3), (-4, 2, 2), (-1, 16, 2), (-2, 16, 1)]
        dragonRows(cell, hood, fill: dragonSkin, mirror: true)

        let green = NSColor(calibratedRed: 0.45, green: 0.9, blue: 0.35, alpha: 1)
        let red = NSColor(calibratedRed: 0.85, green: 0.22, blue: 0.25, alpha: 1)
        let pink = NSColor(calibratedRed: 1, green: 0.55, blue: 0.62, alpha: 1)
        func fill(_ c: NSColor, _ rects: [(Int, Int, Int, Int)]) {
            ctx.setFillColor(c.cgColor)
            for r in rects { px(r.0, r.1, r.2, r.3) }
        }
        // 몸통에 그린 기본 눈을 지우고 표정마다 새로 그림
        fill(orange, [(9, 5, 4, 6), (29, 5, 4, 6)])
        switch face {
        case .normal, .open:
            fill(green, [(9, 5, 4, 6), (29, 5, 4, 6)])
            fill(.black, [(10, 6, 2, 4), (30, 6, 2, 4)])
            if face == .open { fill(.black, [(18, 13, 6, 3)]) }
        case .blink:
            fill(.black, [(10, 9, 2, 1), (30, 9, 2, 1)])
        case .puff:
            // 동그랗게 뜬 눈, 꾹 다문 입, 빵빵한 볼
            fill(green, [(9, 5, 4, 6), (29, 5, 4, 6)])
            fill(.black, [(10, 7, 2, 2), (30, 7, 2, 2)])
            fill(.black, [(19, 14, 4, 1)])
            fill(pink, [(6, 12, 5, 3), (31, 12, 5, 3)])
        case .angry:
            // 안쪽으로 치켜올린 눈썹 아래 가늘게 뜬 눈, 송곳니가 보이게 크게 벌린 입
            fill(green, [(9, 7, 4, 3), (29, 7, 4, 3)])
            fill(.black, [(10, 8, 2, 2), (30, 8, 2, 2)])
            fill(dragonSkin, [(8, 4, 2, 1), (10, 5, 2, 1), (12, 6, 2, 1),
                              (32, 4, 2, 1), (30, 5, 2, 1), (28, 6, 2, 1)])
            fill(.black, [(16, 12, 10, 6)])
            fill(.white, [(17, 12, 2, 2), (23, 12, 2, 2)])
            fill(red, [(19, 15, 4, 2)])
            // 후드 위에 빨간 화남 표시
            fill(red, [(34, -6, 1, 3), (33, -5, 3, 1), (37, -4, 1, 3), (36, -3, 3, 1)])
        case .happy:
            // 웃는 ^ ^ 눈과 활짝 웃는 입, 발그레한 볼
            fill(.black, [(9, 8, 1, 2), (10, 7, 2, 1), (12, 8, 1, 2),
                          (29, 8, 1, 2), (30, 7, 2, 1), (32, 8, 1, 2)])
            fill(.black, [(18, 13, 1, 1), (19, 14, 4, 1), (23, 13, 1, 1)])
            fill(pink, [(7, 12, 3, 1), (32, 12, 3, 1)])
        }
    }

    // 몸 아래쪽을 덮는 픽셀 물결과 팔을 저을 때 튀는 물보라, 물속에서 올라오는 공기방울
    func drawWater(_ ctx: CGContext, w: CGFloat, cx: CGFloat, step: Double, s: CGFloat) {
        let bottom: CGFloat = 40, level: CGFloat = 84
        let deep = NSColor(calibratedRed: 0.16, green: 0.52, blue: 0.86, alpha: 0.78)
        let crest = NSColor(calibratedRed: 0.62, green: 0.88, blue: 1, alpha: 0.95)
        // 물결은 3px 칸 단위로 끊어 그려 픽셀 느낌을 냄
        let n = Int(ceil(w / s))
        var body: [CGRect] = [], foam: [CGRect] = []
        for i in 0..<n {
            let x = CGFloat(i) * s
            let y = level + CGFloat(round(sin(Double(x) / 16 + t * 3) * 1.5 + sin(Double(x) / 7 - t * 2))) * s
            body.append(CGRect(x: x, y: bottom, width: s, height: y - bottom))
            foam.append(CGRect(x: x, y: y - s, width: s, height: s))
        }
        ctx.setFillColor(deep.cgColor); ctx.fill(body)
        ctx.setFillColor(crest.cgColor); ctx.fill(foam)

        // 물보라, p 는 튀어 오르는 진행도(0~1), height 는 높이
        func splash(_ x: CGFloat, _ p: CGFloat, _ height: CGFloat) {
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.9 * (1 - p)).cgColor)
            for i in 0..<5 {
                let spread = CGFloat(i - 2) * 5
                let y = level + 2 + p * (height - abs(spread)) * 1.2 - p * p * height * 0.8
                ctx.fill(CGRect(x: x + spread * (0.5 + p) - s / 2, y: y, width: s, height: s))
            }
        }
        // 팔 한 번 젓는 주기와 발차기 주기
        let arm = CGFloat((t * 2.2 * 4).truncatingRemainder(dividingBy: 2) / 2)
        let kick = CGFloat((t * 5).truncatingRemainder(dividingBy: 1))
        switch swimStroke {
        case .freestyle:
            // 물에 들어가는 팔 쪽으로 튐, 한 번 저을 때마다 반대쪽으로 번갈아
            splash(cx + (step < 2 ? 44 : -44), arm, 18)
        case .backstroke:
            // 머리 위로 넘긴 팔이 물에 닿는 곳과 발끝에서 튐
            splash(cx + 40, arm, 14)
            splash(cx - 44, kick, 8)
        case .butterfly:
            // 두 팔이 함께 들어가 양쪽에서 크게 튐
            let p = CGFloat((t * 2.2 / 2).truncatingRemainder(dividingBy: 1))
            splash(cx - 44, p, 22); splash(cx + 44, p, 22)
        case .breaststroke:
            // 팔을 모을 때 앞쪽에서 잔물결
            let p = CGFloat((t * 2.2 / 3).truncatingRemainder(dividingBy: 1))
            splash(cx - 20, p, 8); splash(cx + 20, p, 8)
        case .kickboard:
            // 발차기 물보라가 쉬지 않고 튐
            splash(cx - 16, kick, 12)
            splash(cx + 16, (kick + 0.5).truncatingRemainder(dividingBy: 1), 12)
        }

        // 공기방울이 물속에서 떠올라 수면에서 사라짐
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(1)
        for i in 0..<6 {
            let fi = Double(i)
            let k = CGFloat((t * 0.6 + fi / 6).truncatingRemainder(dividingBy: 1))
            let bx = (fi * 0.618 + 0.1).truncatingRemainder(dividingBy: 1) * Double(w) + sin(t * 2 + fi) * 3
            let by = bottom + 2 + k * (level - bottom - 4)
            let r: CGFloat = i % 2 == 0 ? 2.5 : 1.6
            ctx.strokeEllipse(in: CGRect(x: CGFloat(bx) - r, y: by - r, width: r * 2, height: r * 2))
        }

        // 지금 영법 이름을 왼쪽 위에 작게 띄움
        let label = NSAttributedString(string: "🏊 " + swimStroke.name, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.white
        ])
        let lsz = label.size()
        let tag = CGRect(x: 6, y: 136, width: lsz.width + 14, height: 20)
        ctx.setFillColor(NSColor(calibratedRed: 0.12, green: 0.36, blue: 0.75, alpha: 0.9).cgColor)
        ctx.addPath(CGPath(roundedRect: tag, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.fillPath()
        label.draw(at: CGPoint(x: tag.minX + 7, y: tag.midY - lsz.height / 2))
    }

    // 지금 헤엄치는 영법, 전체 시간을 swimCount 구간으로 나눔
    var swimStroke: SwimStroke {
        let i = min(Int(t / (duration / Double(swimCount))), swimCount - 1)
        return SwimStroke.allCases[(swimStart + i) % SwimStroke.allCases.count]
    }

    // 눈사람 완성도 (0~1), 만드는 동안이 끝나면 나머지는 축하
    // 손으로 만들 때는 전체 시간의 70%, 드래곤이 눈을 뿜어 만들 때는 50%
    var snowmanBuild: CGFloat {
        guard style == .xmas else { return CGFloat(min(t / (duration * 0.7), 1)) }
        // 눈이 눈사람에 닿아 있는 동안에만 그 부분이 자람
        guard let puff = xmasPuff else { return 1 }
        let bounds = snowmanStages
        let grow = min(max((puff.p - 0.2) / 0.7, 0), 1)
        return bounds[puff.index] + (bounds[puff.index + 1] - bounds[puff.index]) * grow
    }

    // drawSnowman 이 아래 몸통 → 윗 몸통 → 머리 → 얼굴 순으로 그리는 구간 경계
    let snowmanStages: [CGFloat] = [0, 0.4, 0.65, 0.85, 1]

    // 크리스마스 드래곤은 전체 시간의 절반 동안 눈사람 한 부분마다 한 번씩 눈을 뿜음
    // 각 회차의 앞 20% 는 숨 고르기, 나머지가 뿜는 시간, 다 만들면 nil
    var xmasPuff: (index: Int, p: CGFloat)? {
        let total = duration * 0.5
        guard t < total else { return nil }
        let round = total / Double(snowmanStages.count - 1)
        let index = Int(t / round)
        let c = t - Double(index) * round
        return (index, CGFloat(max((c - round * 0.2) / (round * 0.8), 0)))
    }

    // 눈 더미 위에 완성도에 따라 아래 몸통 → 윗 몸통 → 머리 → 얼굴·팔·목도리 순으로 그림
    func drawSnowman(_ ctx: CGContext, cx: CGFloat, progress p: CGFloat) {
        let ground: CGFloat = 44
        let snow = NSColor(calibratedWhite: 0.99, alpha: 1)
        let edge = NSColor(calibratedRed: 0.62, green: 0.72, blue: 0.84, alpha: 1)
        func stage(_ a: CGFloat, _ b: CGFloat) -> CGFloat { min(max((p - a) / (b - a), 0), 1) }
        func ball(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            guard r > 0.5 else { return }
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            ctx.setFillColor(snow.cgColor)
            ctx.fillEllipse(in: rect)
            ctx.setStrokeColor(edge.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: rect)
        }

        // 바닥에 쌓인 눈
        ctx.setFillColor(snow.cgColor)
        let drift = CGRect(x: cx - 42, y: ground - 4, width: 84, height: 8)
        ctx.fillEllipse(in: drift)
        ctx.setStrokeColor(edge.withAlphaComponent(0.6).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: drift)

        let r1 = 18 * stage(0, 0.4), r2 = 12 * stage(0.4, 0.65), r3 = 9 * stage(0.65, 0.85)
        let y1 = ground + r1, y2 = ground + 32 + 12, y3 = y2 + 12 + 6
        // 아래 몸통은 굴러오며 커지고, 위쪽은 위에서 살짝 떨어지며 얹힘
        ball(cx - (1 - stage(0, 0.4)) * 20, y1, r1)
        ball(cx, y2 + (1 - stage(0.4, 0.65)) * 10, r2)
        ball(cx, y3 + (1 - stage(0.65, 0.85)) * 10, r3)

        let f = stage(0.85, 1)
        guard f > 0 else { return }
        ctx.setAlpha(f)
        // 나뭇가지 팔
        ctx.setStrokeColor(NSColor(calibratedRed: 0.45, green: 0.3, blue: 0.18, alpha: 1).cgColor)
        ctx.setLineWidth(2)
        ctx.setLineCap(.round)
        ctx.strokeLineSegments(between: [
            CGPoint(x: cx - 11, y: y2 + 3), CGPoint(x: cx - 26, y: y2 + 13),
            CGPoint(x: cx - 21, y: y2 + 10), CGPoint(x: cx - 25, y: y2 + 17),
            CGPoint(x: cx + 11, y: y2 + 3), CGPoint(x: cx + 26, y: y2 + 13),
            CGPoint(x: cx + 21, y: y2 + 10), CGPoint(x: cx + 27, y: y2 + 8),
        ])
        // 단추와 눈
        ctx.setFillColor(NSColor(calibratedWhite: 0.15, alpha: 1).cgColor)
        for by in [y2 - 4, y2 + 3, y1 + 2] { ctx.fillEllipse(in: CGRect(x: cx - 1.5, y: by - 1.5, width: 3, height: 3)) }
        ctx.fill([CGRect(x: cx - 4.5, y: y3 + 1, width: 2.5, height: 2.5), CGRect(x: cx + 2, y: y3 + 1, width: 2.5, height: 2.5)])
        // 당근 코
        ctx.setFillColor(NSColor(calibratedRed: 0.97, green: 0.55, blue: 0.15, alpha: 1).cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx, y: y3 - 0.5))
        ctx.addLine(to: CGPoint(x: cx + 9, y: y3 - 2))
        ctx.addLine(to: CGPoint(x: cx, y: y3 - 3.5))
        ctx.fillPath()
        // Claude 오렌지 목도리
        ctx.setFillColor(orange.cgColor)
        ctx.fill(CGRect(x: cx - 10, y: y3 - 11, width: 20, height: 4))
        ctx.fill(CGRect(x: cx + 4, y: y3 - 20, width: 4, height: 10))
        ctx.setAlpha(1)
    }

    // 블록 세계 블록 종류
    enum BlockKind { case dirt, stone, ore, plank, glass }

    // 블록 색, shade 0 기본 · 1 어두운 얼룩 · 2 밝은 얼룩
    func blockColor(_ kind: BlockKind, _ shade: Int) -> NSColor {
        let rgb: [(CGFloat, CGFloat, CGFloat)]
        switch kind {
        case .dirt: rgb = [(0.55, 0.38, 0.24), (0.42, 0.28, 0.17), (0.64, 0.46, 0.3)]
        case .stone, .ore: rgb = [(0.56, 0.57, 0.59), (0.45, 0.46, 0.48), (0.66, 0.67, 0.69)]
        case .plank: rgb = [(0.74, 0.55, 0.32), (0.5, 0.34, 0.18), (0.66, 0.48, 0.27)]
        case .glass: rgb = [(0.6, 0.82, 0.95), (0.85, 0.93, 1), (1, 1, 1)]
        }
        let c = rgb[shade]
        return NSColor(calibratedRed: c.0, green: c.1, blue: c.2, alpha: 1)
    }

    // 8×8 픽셀 블록, (x, y) 는 왼쪽 아래, crack 은 금 간 정도(0~4)
    func drawBlock(_ ctx: CGContext, x: CGFloat, y: CGFloat, size: CGFloat, kind: BlockKind, crack: Int = 0, alpha: CGFloat = 1) {
        let u = size / 8
        func dot(_ i: Int, _ j: Int, _ color: NSColor) {
            ctx.setFillColor(color.withAlphaComponent(color.alphaComponent * alpha).cgColor)
            ctx.fill(CGRect(x: x + CGFloat(i) * u, y: y + CGFloat(7 - j) * u, width: u, height: u))
        }
        // 광석 알갱이 자리, j * 8 + i
        let oreDots: Set<Int> = [9, 10, 17, 21, 22, 29, 42, 43, 51, 54]
        for j in 0..<8 {
            for i in 0..<8 {
                let n = (i * 7 + j * 13 + i * j * 3) % 5
                var shade = n == 0 ? 1 : (n == 1 ? 2 : 0)
                if kind == .plank {
                    // 가로 판자 이음새와 엇갈린 세로 이음새
                    shade = j % 4 == 3 || i == (j < 4 ? 2 : 6) ? 1 : (n == 0 ? 2 : 0)
                } else if kind == .glass {
                    // 테두리와 비스듬한 반사광
                    shade = i == 0 || i == 7 || j == 0 || j == 7 ? 1 : (j < 5 && (i == j + 1 || i == j + 2) ? 2 : 0)
                }
                var color = blockColor(kind, shade)
                if kind == .glass && shade == 0 { color = color.withAlphaComponent(0.45) }
                if kind == .ore && oreDots.contains(j * 8 + i) {
                    color = (i + j) % 2 == 0 ? NSColor(calibratedRed: 1, green: 0.78, blue: 0.3, alpha: 1) : orange
                }
                dot(i, j, color)
            }
        }
        // 금은 가운데에서 바깥으로 번짐
        let cracks: [[(Int, Int)]] = [[(3, 3), (4, 4)], [(2, 2), (5, 4), (4, 5)],
                                      [(1, 1), (6, 5), (3, 6), (5, 1)], [(2, 4), (6, 3), (1, 6), (4, 1), (6, 6)]]
        for level in cracks.prefix(crack) {
            for (i, j) in level { dot(i, j, NSColor(calibratedWhite: 0.1, alpha: 0.8)) }
        }
        // 흰 화면에서도 보이도록 어두운 테두리
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.1, alpha: 0.5 * alpha).cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(CGRect(x: x, y: y, width: size, height: size).insetBy(dx: 0.5, dy: 0.5))
    }

    // 블록 세계 소품: 안전모, 곡괭이, 집 지을 때 손에 든 블록, 찾아낸 광석, 터진 뒤의 그을음
    func drawBlockyGear(_ ctx: CGContext, _ px: (Int, Int, Int, Int) -> Void, armR: Int) {
        func fill(_ c: NSColor, _ rects: [(Int, Int, Int, Int)]) {
            ctx.setFillColor(c.cgColor)
            for r in rects { px(r.0, r.1, r.2, r.3) }
        }
        let wood = blockColor(.plank, 1), woodLight = blockColor(.plank, 0)
        let gold = NSColor(calibratedRed: 1, green: 0.78, blue: 0.3, alpha: 1)
        let goldLine = NSColor(calibratedRed: 0.6, green: 0.42, blue: 0.05, alpha: 1)
        // 노란 안전모와 헤드램프, 흰 화면에서도 보이도록 진한 테두리를 둠
        fill(goldLine, [(9, -9, 24, 2), (7, -7, 28, 5), (3, -2, 36, 3)])
        fill(NSColor(calibratedRed: 1, green: 0.8, blue: 0.15, alpha: 1), [(10, -8, 22, 2), (8, -6, 26, 4), (4, -1, 34, 1)])
        fill(NSColor(calibratedRed: 1, green: 0.97, blue: 0.75, alpha: 1), [(19, -6, 4, 3)])
        switch style {
        case .mine:
            let iron = NSColor(calibratedRed: 0.7, green: 0.72, blue: 0.78, alpha: 1)
            let ironLine = NSColor(calibratedRed: 0.3, green: 0.32, blue: 0.38, alpha: 1)
            if armR == 0 {
                // 내리친 자세: 손에서 오른쪽 아래로 뻗은 자루 끝에 곡괭이 머리
                fill(wood, (0..<9).map { (41 + $0 * 2, 13 + $0, 2, 2) })
                fill(ironLine, (-4...4).map { (59 - $0, 21 + $0 * 2, 3, 3) })
                fill(iron, (-4...4).map { (60 - $0, 22 + $0 * 2, 2, 2) })
            } else {
                // 치켜든 자세: 손에서 머리 위로 넘어간 자루 끝에 곡괭이 머리
                fill(wood, (0..<8).map { (39 - $0, 4 - $0 * 2, 2, 2) })
                fill(ironLine, (-4...4).map { (31 + $0 * 2, -12 - $0, 3, 3) })
                fill(iron, (-4...4).map { (32 + $0 * 2, -11 - $0, 2, 2) })
            }
        case .build where snowmanBuild < 1:
            // 다음에 놓을 나무 블록을 오른손에 듦
            fill(wood, [(37, 4 + armR, 8, 8)])
            fill(woodLight, [(38, 5 + armR, 6, 6)])
        case .torch where t / duration >= 0.45:
            // 찾아낸 광석을 오른손으로 치켜듦
            fill(goldLine, [(36, -3, 7, 7)])
            fill(gold, [(37, -2, 5, 5)])
            fill(orange, [(39, 0, 3, 2)])
            fill(.white, [(38, -1, 1, 1)])
        case .boom where boomPhase >= 0.9:
            // 그을음, 발그레한 볼, 식은땀
            fill(NSColor(calibratedWhite: 0.25, alpha: 1), [(8, 2, 3, 2), (26, 3, 4, 2), (14, 18, 3, 2), (31, 19, 2, 2)])
            fill(NSColor(calibratedRed: 1, green: 0.6, blue: 0.6, alpha: 1), [(7, 12, 3, 2), (32, 12, 3, 2)])
            fill(NSColor(calibratedRed: 0.55, green: 0.8, blue: 1, alpha: 1), [(38, 2, 2, 2), (38, 4, 3, 2)])
        default:
            break
        }
    }

    // 채굴: 4번 내리치고(한 번 0.55초) 0.45초 동안 부서짐
    let mineHit = 0.55
    var mineCycle: Double { mineHit * 4 + 0.45 }
    // 이번 내리치기의 진행도(0~1), 블록이 부서지는 중이면 nil
    var mineHitPhase: Double? {
        let c = t.truncatingRemainder(dividingBy: mineCycle)
        return c < mineHit * 4 ? c.truncatingRemainder(dividingBy: mineHit) / mineHit : nil
    }
    // 흙 → 돌 → 광석 순서로 캠
    var mineKind: BlockKind { [.dirt, .stone, .ore][Int(t / mineCycle) % 3] }
    // 곡괭이가 닿을 때마다 금이 하나씩 늘어남
    var mineCracks: Int {
        let c = t.truncatingRemainder(dividingBy: mineCycle)
        return min(Int(c / mineHit) + (c.truncatingRemainder(dividingBy: mineHit) / mineHit > 0.7 ? 1 : 0), 4)
    }

    // 곡괭이가 닿을 때 튀는 부스러기, 다 부서지면 조각이 사방으로 튀어 떨어짐
    func drawMineChips(_ ctx: CGContext, cx: CGFloat) {
        let colors = [blockColor(mineKind, 0), blockColor(mineKind, 1), mineKind == .ore ? orange : blockColor(mineKind, 2)]
        if let hit = mineHitPhase {
            guard hit > 0.7 else { return }
            let q = CGFloat((hit - 0.7) / 0.3)
            for i in 0..<5 {
                let a = 1.9 + CGFloat(i) * 0.45
                let r = 4 + q * 18
                ctx.setFillColor(colors[i % 3].withAlphaComponent(1 - q).cgColor)
                ctx.fill(CGRect(x: cx - 16 + cos(a) * r, y: 62 + sin(a) * r - q * q * 10, width: 3, height: 3))
            }
        } else {
            let q = CGFloat((t.truncatingRemainder(dividingBy: mineCycle) - mineHit * 4) / 0.45)
            for i in 0..<12 {
                let fi = CGFloat(i)
                let vx = cos(fi * 2.4) * 50, vy = 40 + abs(sin(fi * 1.7)) * 60
                ctx.setFillColor(colors[i % 3].withAlphaComponent(1 - q * q).cgColor)
                ctx.fill(CGRect(x: cx - 2.5 + vx * q, y: 56 + vy * q - 160 * q * q, width: 5, height: 5))
            }
        }
    }

    // 집 짓기: 아래 줄 돌 → 가운데 줄 나무판·유리창 → 윗줄 나무판 → 지붕 순서로 한 칸씩 내려앉음
    func drawHouse(_ ctx: CGContext, x: CGFloat, progress p: CGFloat) {
        let size: CGFloat = 18
        let blocks: [(Int, Int, BlockKind)] = [(0, 0, .stone), (1, 0, .stone), (2, 0, .stone),
                                               (0, 1, .plank), (1, 1, .glass), (2, 1, .plank),
                                               (0, 2, .plank), (1, 2, .plank), (2, 2, .plank), (1, 3, .plank)]
        let placed = p * CGFloat(blocks.count)
        for (k, b) in blocks.enumerated() where CGFloat(k) < placed {
            let f = min(placed - CGFloat(k), 1)
            let drop = (1 - f) * (1 - f) * 30
            drawBlock(ctx, x: x + CGFloat(b.0) * size, y: 44 + CGFloat(b.1) * size + drop, size: size, kind: b.2, alpha: min(f * 3, 1))
        }
    }

    // 동굴 영역
    let caveRect = CGRect(x: 8, y: 22, width: 244, height: 134)
    var caveShape: CGPath { CGPath(roundedRect: caveRect, cornerWidth: 16, cornerHeight: 16, transform: nil) }
    // 횃불을 꽂은 뒤 빛이 퍼지는 진행도, 전체의 20~45%
    var torchLight: CGFloat { CGFloat(min(max((t / duration - 0.2) / 0.25, 0), 1)) }

    // 동굴 벽과 바닥 돌, 벽에 박힌 광석, 꽂아 둔 횃불
    func drawCave(_ ctx: CGContext, w: CGFloat) {
        ctx.saveGState()
        ctx.addPath(caveShape)
        ctx.clip()
        ctx.setFillColor(NSColor(calibratedRed: 0.24, green: 0.23, blue: 0.25, alpha: 0.96).cgColor)
        ctx.fill(caveRect)
        ctx.setFillColor(NSColor(calibratedWhite: 0.15, alpha: 0.6).cgColor)
        for i in 0..<14 {
            let fi = CGFloat(i)
            ctx.fill(CGRect(x: 12 + (fi * 67).truncatingRemainder(dividingBy: 236), y: 50 + (fi * 41).truncatingRemainder(dividingBy: 100), width: 6, height: 6))
        }
        for i in 0..<12 { drawBlock(ctx, x: caveRect.minX + CGFloat(i) * 22, y: 22, size: 22, kind: .stone) }
        drawBlock(ctx, x: 22, y: 76, size: 22, kind: .ore)
        drawBlock(ctx, x: 188, y: 104, size: 22, kind: .stone)
        drawBlock(ctx, x: 210, y: 104, size: 22, kind: .ore)
        ctx.restoreGState()
        guard t / duration >= 0.2 else { return }
        // 나무 막대 위에서 일렁이는 불꽃
        let tx = w / 2 + 12, flick = CGFloat(Int(t * 10) % 2)
        ctx.setFillColor(blockColor(.plank, 1).cgColor)
        ctx.fill(CGRect(x: tx - 1.5, y: 44, width: 3, height: 15))
        ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.55, blue: 0.1, alpha: 1).cgColor)
        ctx.fill(CGRect(x: tx - 3, y: 59, width: 6, height: 5 + flick))
        ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.9, blue: 0.4, alpha: 1).cgColor)
        ctx.fill(CGRect(x: tx - 1.5, y: 60, width: 3, height: 3 + flick))
    }

    // 동굴 어둠, 헤드램프 주변과 횃불 빛이 닿는 곳만 밝고, 다 밝아지면 광석이 반짝임
    func drawCaveLight(_ ctx: CGContext, w: CGFloat, lamp: CGPoint) {
        ctx.saveGState()
        ctx.addPath(caveShape)
        ctx.clip()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setFillColor(NSColor(calibratedWhite: 0, alpha: 0.85).cgColor)
        ctx.fill(caveRect)
        // 어둠을 빛 모양으로 지움
        ctx.setBlendMode(.destinationOut)
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                                  locations: [0, 1])!
        for (c, r) in [(lamp, CGFloat(34)), (CGPoint(x: w / 2 + 12, y: 62), torchLight * 150 * (1 + 0.03 * CGFloat(sin(t * 20))))] where r > 0 {
            ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        guard torchLight >= 1 else { return }
        for (i, p) in [CGPoint(x: 33, y: 87), CGPoint(x: 221, y: 115)].enumerated() {
            let a = (sin(t * 4 + Double(i) * 2) + 1) / 2
            NSAttributedString(string: "✦", attributes: [
                .font: NSFont.systemFont(ofSize: 8 + 6 * a),
                .foregroundColor: NSColor(calibratedRed: 1, green: 0.9, blue: 0.5, alpha: 0.5 + 0.5 * a)
            ]).draw(at: CGPoint(x: p.x + 6, y: p.y + 4))
        }
    }

    // 폭발은 안전모까지 창 안에 들어오도록 조금 작게 그림
    let boomScale: CGFloat = 0.75
    // 폭발 주기(최대 5초)와 그 안에서의 진행도(0~1)
    var boomLength: Double { min(5, duration) }
    var boomPhase: Double { t.truncatingRemainder(dividingBy: boomLength) / boomLength }
    // 터지기 전 깜빡임, 갈수록 빨라짐
    var boomFlash: Bool {
        guard style == .boom, boomPhase < 0.45 else { return false }
        let q = boomPhase / 0.45
        return Int(q * q * 24) % 2 == 1
    }

    // 몸이 블록 조각으로 흩어져 떨어졌다가 다시 모이고, 터지는 순간에는 섬광과 연기
    func drawBoom(_ ctx: CGContext, left: CGFloat, top: CGFloat, s: CGFloat, cx: CGFloat) {
        let ph = boomPhase
        guard ph >= 0.45 && ph < 0.9 else { return }
        let since = CGFloat((ph - 0.45) * boomLength)
        let fly = CGFloat((min(ph, 0.75) - 0.45) * boomLength)
        let back = CGFloat(ph < 0.75 ? 0 : (ph - 0.75) / 0.15)
        let ease = back * back * (3 - 2 * back)
        let g: CGFloat = 260, size = 4 * s * boomScale
        var k = 0
        for r in stride(from: 0, to: 23, by: 4) {
            for c in stride(from: 5, to: 37, by: 4) {
                // 몸과 같은 크기로 줄인 자리에서 출발
                let x0 = cx + (left + CGFloat(c) * s - cx) * boomScale
                let y0 = 52 + (top - CGFloat(r + 4) * s - 52) * boomScale
                let seed = CGFloat(k) * 1.37
                let vx = (x0 + size / 2 - cx) * 2 + sin(seed * 3.1) * 30
                let vy = 60 + abs(sin(seed * 2.3)) * 90
                // 땅에 닿으면 그 자리에 멈춤, 조각마다 높이를 달리해 쌓인 것처럼 보이게 함
                let ground = 44 + CGFloat(k % 3) * size * 0.6
                let land = (vy + sqrt(vy * vy + 2 * g * max(y0 - ground, 0))) / g
                let tt = min(fly, land)
                var x = min(max(x0 + vx * tt, 0), 260 - size)
                var y = max(y0 + vy * tt - g * tt * tt / 2, ground)
                x += (x0 - x) * ease
                y += (y0 - y) * ease
                let piece = CGRect(x: x, y: y, width: size, height: size)
                ctx.setFillColor((k % 5 == 0 ? NSColor(calibratedRed: 0.45, green: 0.25, blue: 0.2, alpha: 1) : orange).cgColor)
                ctx.fill(piece)
                ctx.setStrokeColor(NSColor(calibratedRed: 0.5, green: 0.25, blue: 0.17, alpha: 0.8).cgColor)
                ctx.setLineWidth(1)
                ctx.stroke(piece.insetBy(dx: 0.5, dy: 0.5))
                k += 1
            }
        }
        // 연기는 사방으로 퍼지며 옅어짐
        if since < 1.2 {
            let q = since / 1.2
            for i in 0..<8 {
                let a = CGFloat(i) / 8 * 2 * .pi
                let rr = 6 + q * 14
                let rect = CGRect(x: cx + cos(a) * (20 + q * 45) - rr, y: 100 + sin(a) * (14 + q * 30) + q * 15 - rr, width: rr * 2, height: rr * 2)
                ctx.setFillColor(NSColor(calibratedWhite: 0.88, alpha: 0.85 * (1 - q)).cgColor)
                ctx.fillEllipse(in: rect)
                ctx.setStrokeColor(NSColor(calibratedWhite: 0.55, alpha: 0.7 * (1 - q)).cgColor)
                ctx.strokeEllipse(in: rect)
            }
        }
        // 터지는 순간의 섬광
        if since < 0.25 {
            let q = since / 0.25, r = 20 + q * 70
            ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.97, blue: 0.8, alpha: 0.9 * (1 - q)).cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - r, y: 100 - r, width: r * 2, height: r * 2))
        }
    }

    // 회색 스파크 차량을 그리고 Claw'd 가 보일 유리창 영역을 돌려줌
    func drawCar(_ ctx: CGContext, left: CGFloat, bump: CGFloat, s: CGFloat) -> [CGRect] {
        let ground: CGFloat = 44
        let gray = NSColor(calibratedRed: 0.62, green: 0.64, blue: 0.67, alpha: 1)
        let dark = NSColor(calibratedRed: 0.33, green: 0.35, blue: 0.38, alpha: 1)
        let tire = NSColor(calibratedWhite: 0.13, alpha: 1)
        let hub = NSColor(calibratedWhite: 0.78, alpha: 1)
        let glassColor = NSColor(calibratedRed: 0.72, green: 0.84, blue: 0.9, alpha: 1)
        let lamp = NSColor(calibratedRed: 1, green: 0.95, blue: 0.7, alpha: 1)
        let tail = NSColor(calibratedRed: 0.85, green: 0.2, blue: 0.2, alpha: 1)

        // 차는 가로 48칸, 세로 26칸이고 r 은 맨 위에서부터 셈, 바퀴를 뺀 차체만 덜컹거림
        func rect(_ c: Int, _ r: Int, _ cw: Int, _ rh: Int, _ lift: CGFloat) -> CGRect {
            CGRect(x: left + CGFloat(c) * s, y: ground + lift + CGFloat(26 - r - rh) * s, width: CGFloat(cw) * s, height: CGFloat(rh) * s)
        }
        func fill(_ color: NSColor, _ c: Int, _ r: Int, _ cw: Int = 1, _ rh: Int = 1, body: Bool = true) {
            ctx.setFillColor(color.cgColor)
            ctx.fill(rect(c, r, cw, rh, body ? bump : 0))
        }

        // 그림자
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.2).cgColor)
        ctx.fill(CGRect(x: left + 2 * s, y: ground - 3, width: 44 * s, height: s * 1.5))

        // 지붕
        fill(gray, 9, 0, 25)
        fill(gray, 8, 1, 28)
        // 실내, 뒤는 거의 수직이고 앞유리는 비스듬하게 누움
        var glass: [CGRect] = []
        for r in 2...9 {
            let lc = r < 6 ? 8 : 7, rc = 35 + (r - 2)
            fill(gray, lc, r, rc - lc + 1)
            // 뒷유리와 앞유리 사이는 B필러
            let back = rect(lc + 3, r, 17 - lc - 3, 1, bump)
            let front = rect(19, r, rc - 20, 1, bump)
            ctx.setFillColor(glassColor.cgColor)
            ctx.fill([back, front])
            glass += [back, front]
        }
        // 차체
        fill(gray, 3, 10, 42)
        fill(gray, 1, 11, 46, 9)
        // 문 경계선과 손잡이
        fill(dark, 18, 10, 1, 8)
        fill(dark, 32, 10, 1, 8)
        fill(dark, 14, 12, 2)
        fill(dark, 28, 12, 2)
        // 큰 헤드램프, 그릴, 후미등
        fill(lamp, 41, 11, 6, 2)
        fill(lamp, 44, 13, 3)
        fill(dark, 44, 15, 3, 2)
        fill(tail, 1, 11, 2, 4)
        // 하단 몰딩
        fill(dark, 1, 19, 46)
        // 바퀴, 휠 무늬를 번갈아 그려 굴러가는 느낌
        let spin = Int(t * 12) % 2 == 0
        for c in [6, 34] {
            fill(dark, c - 1, 17, 10, 3)
            fill(tire, c + 2, 18, 4, 1, body: false)
            fill(tire, c + 1, 19, 6, 1, body: false)
            fill(tire, c, 20, 8, 4, body: false)
            fill(tire, c + 1, 24, 6, 1, body: false)
            fill(tire, c + 2, 25, 4, 1, body: false)
            fill(hub, c + 2, 20, 4, 4, body: false)
            if spin { fill(tire, c + 3, 20, 2, 4, body: false) }
            else { fill(tire, c + 2, 21, 4, 2, body: false) }
        }
        return glass
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let view = DanceView(frame: NSRect(x: 0, y: 0, width: 260, height: 160))
    var start = Date()

    func applicationDidFinishLaunching(_ n: Notification) {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let size = view.frame.size
        let margin: CGFloat = 6
        let left = vf.minX + margin, midX = vf.midX - size.width / 2, right = vf.maxX - size.width - margin
        let topY = vf.maxY - size.height - margin, bottomY = vf.minY + margin, midY = vf.midY - size.height / 2
        let finalX: CGFloat, finalY: CGFloat
        switch position {
        case .top: finalX = midX; finalY = topY
        case .topLeft: finalX = left; finalY = topY
        case .topRight: finalX = right; finalY = topY
        case .bottom: finalX = midX; finalY = bottomY
        case .bottomLeft: finalX = left; finalY = bottomY
        case .bottomRight: finalX = right; finalY = bottomY
        case .center: finalX = midX; finalY = midY
        }
        // 아래쪽 위치는 아래에서 올라오고, 나머지는 위에서 내려옴
        let slide: CGFloat
        switch position {
        case .bottom, .bottomLeft, .bottomRight: slide = -40
        default: slide = 40
        }
        window = NSWindow(contentRect: NSRect(x: finalX, y: finalY + slide, width: size.width, height: size.height),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.contentView = view
        window.alphaValue = 0
        window.orderFrontRegardless()   // 포커스 뺏지 않음

        Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self = self else { return }
            let t = Date().timeIntervalSince(self.start)
            self.view.t = t
            // 화면 가장자리 쪽에서 쏙 들어왔다가 끝에 다시 빠져나감
            let inP = min(t / 0.35, 1), outP = max((t - (duration - 0.4)) / 0.4, 0)
            let ease = { (x: Double) in 1 - pow(1 - x, 3) }
            self.window.alphaValue = CGFloat(ease(inP) * (1 - outP))
            var f = self.window.frame
            f.origin.y = finalY + slide * CGFloat(1 - ease(inP)) + slide * CGFloat(outP)
            self.window.setFrame(f, display: false)
            self.view.needsDisplay = true
            if t >= duration { timer.invalidate(); NSApp.terminate(nil) }
        }
    }
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot") {
    let v = DanceView(frame: NSRect(x: 0, y: 0, width: 260, height: 160))
    let path = CommandLine.arguments[i + 1]
    for (n, tt) in [0.0, 0.12, 0.25, 3, 5, 6.5, 8].enumerated() {
        v.t = tt
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(path)-\(n).png"))
    }
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // Dock 아이콘 없음
let delegate = AppDelegate()
app.delegate = delegate
app.run()
