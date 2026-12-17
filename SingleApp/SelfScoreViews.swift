import ExperimentCore
import SingleCore
import SwiftUI

// 自己実験の S の、計算の画面の得点の表示と演出 (研究計画 5.2、single_decisions S63、S65、S66、S68)。
// 問題とテンキー (2台版と共通の ProblemView) はそのまま使い、得点、正解の数、連続正答、ベストを問題のすぐ上に1行で出す。
// P と本番 (S01〜) ではこの画面は使わない。制限時間、速さのボーナス、レベルは出さない。
//
// 演出の決まり (2026-12-16、S66。演出が頭の動きを生まないようにするため):
// - 派手さは、視線がもともとある所 (問題の数字と、押したキー) に集める。問題とテンキーの列 (幅約 480 pt) の外では何も動かさない。
//   視線の先から離れた所 (周辺視野) で急に動くものは、目を跳ばせ、角度が大きいと頭も動かすため
// - 演出は位置を大きく動かさない (その場で光る、はねる、消える)。輪のように広がるものは出さない
// - テンキーは動かさない (押す位置がずれないように)。演出はタッチを受けない
//
// 演出:
// - 正解: 押したキーが光り、キーのすぐまわりに星が散る。問題の数字のうしろが光り、問題の右に「+10」。
//   連続正答の数で色が変わり (1〜4 青、5〜9 橙、10〜19 赤、20〜 紫)、「+10」と星が大きくなる。
//   2026-12-17 (S68) に、範囲は変えずに、星の数と大きさ、散る範囲、「+10」の大きさ、光の濃さを強めた
// - 5連続ごと: 得点の行に重ねて「5 連続! +60」の帯を出し、列の幅の中に紙吹雪を落とす
// - ベストを超えた瞬間 (この回の始めのベストが 0 より大きいときだけ、区間に1回): 同じ所に金色の「ベスト更新!」と紙吹雪
// - 誤答: 押したキーが赤く光り、問題の右に「×」、低い2音を鳴らす。連続が切れたときは得点の行に「連続ストップ」

/// 得点を出す計算の画面 (S の計算のみの区間と自由区間)。interactive が false のときは、ポップアップの背景 (押せない、演出なし)
struct SelfScoreProblemView: View {
    let controller: SingleController
    let problem: Problem
    var interactive = true
    let onTouchDown: (Int) -> Void

    @State private var bursts: [SelfBurst] = []

    var body: some View {
        let score = controller.selfScore ?? SelfScoreState()
        let feedback = controller.config.selfExperiment?.feedback ?? .standard
        let event = interactive ? controller.lastSelfScoreEvent : nil
        let bestAtStart = self.bestAtStart
        GeometryReader { geo in
            let layout = SelfKeypadLayout(size: geo.size)
            ZStack {
                // 問題の数字のうしろの光 (ProblemView の下)
                if let event, event.correct {
                    SelfProblemGlow(color: SelfScoreStyle.tier(event.combo).color)
                        .frame(width: 460, height: 200)
                        .position(layout.problemCenter)
                        .id("glow_\(event.answerIndex)")
                }

                ProblemView(problem: problem, onTouchDown: onTouchDown)

                // 押したキーの光 (正解はその色、誤答は赤)
                if let event, let digit = event.digit {
                    SelfKeyFlash(color: event.correct ? SelfScoreStyle.tier(event.combo).color : SelfScoreStyle.wrong)
                        .frame(width: SelfKeypadLayout.keySize.width, height: SelfKeypadLayout.keySize.height)
                        .position(layout.keyCenter(digit))
                        .id("key_\(event.answerIndex)")
                }

                // 星と紙吹雪 (問題とテンキーの列の中に切り取る)
                SelfParticleLayer(bursts: bursts)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .mask(Rectangle().frame(width: layout.effectArea.width, height: layout.effectArea.height)
                            .position(x: layout.effectArea.midX, y: layout.effectArea.midY))

                // 問題の右の「+10」と「×」(その場で出て、少しだけ上がって消える)
                if let event {
                    Group {
                        if event.correct {
                            SelfScorePop(text: "+\(event.points + event.bonus)", color: SelfScoreStyle.tier(event.combo).color,
                                         size: 60 * SelfScoreStyle.tier(event.combo).scale,
                                         durationMs: event.bonus > 0 ? feedback.milestonePopMs : feedback.correctPopMs)
                        } else {
                            SelfScorePop(text: "×", color: SelfScoreStyle.wrong, size: 56, durationMs: feedback.correctPopMs)
                        }
                    }
                    .position(x: layout.problemCenter.x + 200, y: layout.problemCenter.y - 10)
                    .id("pop_\(event.answerIndex)")
                }

                // 得点の行 (問題のすぐ上)。区切りとベスト更新のときは、帯をこの行に重ねる
                SelfScoreLine(score: score.score, nCorrect: score.nCorrect, best: controller.selfBest ?? score.score,
                              combo: score.combo,
                              isNewBest: score.score > bestAtStart,
                              comboBroken: event.map { !$0.correct && $0.comboBefore >= 2 } ?? false,
                              eventIndex: event?.answerIndex)
                    .position(layout.scoreLineCenter)
                    .allowsHitTesting(false)

                if let event, event.correct, event.bonus > 0 || crossedBest(event, bestAtStart) {
                    Group {
                        if crossedBest(event, bestAtStart) {
                            SelfBanner(text: "ベスト更新!", icon: "crown.fill", color: SelfScoreTier.gold.color,
                                       durationMs: feedback.milestonePopMs + 300)
                        } else {
                            SelfBanner(text: "\(event.combo) 連続!  +\(event.points + event.bonus)", icon: "flame.fill",
                                       color: SelfScoreStyle.tier(event.combo).color, durationMs: feedback.milestonePopMs)
                        }
                    }
                    .position(layout.scoreLineCenter)
                    .id("banner_\(event.answerIndex)")
                }
            }
            .onChange(of: controller.lastSelfScoreEvent) { _, event in
                guard interactive, let event else { return }
                react(to: event, layout: layout)
            }
        }
    }

    private var bestAtStart: Int {
        controller.currentSegment.map { controller.config.selfExperiment?.bestAtStart[$0.id] ?? 0 } ?? 0
    }

    /// この回答で、この回の始めのベストを初めて超えたか (始めのベストが 0 のとき、つまり最初の S の回は出さない)
    private func crossedBest(_ event: SelfScoreEvent, _ bestAtStart: Int) -> Bool {
        guard bestAtStart > 0, event.correct else { return false }
        let before = event.scoreAfter - event.points - event.bonus
        return before <= bestAtStart && event.scoreAfter > bestAtStart
    }

    /// 回答ごとの星、紙吹雪、音
    private func react(to event: SelfScoreEvent, layout: SelfKeypadLayout) {
        guard event.correct else {
            SelfScoreSound.shared.play(.wrong)
            return
        }
        let tier = SelfScoreStyle.tier(event.combo)
        let best = crossedBest(event, bestAtStart)
        if let digit = event.digit {
            add(.sparkles(at: layout.keyCenter(digit), tier: tier, combo: event.combo))
        }
        if best {
            add(.confetti(from: layout.scoreLineCenter, colors: SelfScoreTier.gold.confetti, count: 90))
        } else if event.bonus > 0 {
            add(.confetti(from: layout.scoreLineCenter, colors: tier.confetti, count: 70))
        }
        SelfScoreSound.shared.play(best ? .bestUpdate : (event.bonus > 0 ? .milestone : .correct))
    }

    private func add(_ burst: SelfBurst) {
        bursts.append(burst)
        let id = burst.id
        DispatchQueue.main.asyncAfter(deadline: .now() + burst.lifetime + 0.1) {
            bursts.removeAll { $0.id == id }
        }
    }
}

// MARK: - 置き場所

/// 問題とテンキー (ProblemView) の置き場所。ProblemView は画面の中央に、問題 (高さ 150) と、28 空けてテンキー
/// (128 × 112 のキーを 12 空けて 3列4段、0 は4段目の中央) を縦に並べる。その大きさから、キーの中心を計算する
struct SelfKeypadLayout {
    static let keySize = CGSize(width: 128, height: 112)
    static let keyGap: CGFloat = 12
    static let problemHeight: CGFloat = 150
    static let problemGap: CGFloat = 28

    let size: CGSize

    private var columnHeight: CGFloat {
        Self.problemHeight + Self.problemGap + 4 * Self.keySize.height + 3 * Self.keyGap
    }
    private var top: CGFloat { size.height / 2 - columnHeight / 2 }
    private var cx: CGFloat { size.width / 2 }

    var problemCenter: CGPoint { CGPoint(x: cx, y: top + Self.problemHeight / 2) }

    /// 得点の行の中心 (問題の上)。問題の数字の上端 (問題の枠の上から約 31 pt) と行の間を約 40 pt 空ける
    /// (2026-12-16、行と問題が近く詰まって見えたため。問題とテンキーの位置は P と同じにするので動かさない)
    var scoreLineCenter: CGPoint { CGPoint(x: cx, y: max(top - 30, 26)) }

    /// 数字 d のキーの中心
    func keyCenter(_ d: Int) -> CGPoint {
        let row = d == 0 ? 3 : (d - 1) / 3
        let col = d == 0 ? 1 : (d - 1) % 3
        let keysTop = top + Self.problemHeight + Self.problemGap
        return CGPoint(x: cx + CGFloat(col - 1) * (Self.keySize.width + Self.keyGap),
                       y: keysTop + Self.keySize.height / 2 + CGFloat(row) * (Self.keySize.height + Self.keyGap))
    }

    /// 星と紙吹雪を出してよい範囲 (問題とテンキーの列。テンキーの幅 404 pt に左右 38 pt ずつ足した幅)
    var effectArea: CGRect {
        CGRect(x: cx - 240, y: top - 50, width: 480, height: columnHeight + 70)
    }
}

// MARK: - 色

/// 連続正答の数の段階。段階が上がるほど色が強くなり、「+10」と星が大きくなる
enum SelfScoreTier {
    case none, blue, orange, red, purple, gold

    var color: Color {
        switch self {
        case .none: return Color(white: 0.6)
        case .blue: return Color(red: 0.10, green: 0.48, blue: 0.95)
        case .orange: return Color(red: 1.00, green: 0.55, blue: 0.05)
        case .red: return Color(red: 0.96, green: 0.18, blue: 0.38)
        case .purple: return Color(red: 0.62, green: 0.24, blue: 0.98)
        case .gold: return Color(red: 0.98, green: 0.74, blue: 0.08)
        }
    }

    /// 紙吹雪の色
    var confetti: [Color] {
        switch self {
        case .gold:
            return [color, Color(red: 1, green: 0.9, blue: 0.4), Color(red: 1, green: 0.6, blue: 0.1), .white]
        default:
            return [color, Color(red: 0.10, green: 0.48, blue: 0.95), Color(red: 1.00, green: 0.55, blue: 0.05),
                    Color(red: 0.96, green: 0.18, blue: 0.38), Color(red: 0.20, green: 0.80, blue: 0.45),
                    Color(red: 0.62, green: 0.24, blue: 0.98)]
        }
    }

    /// 「+10」と星の大きさの倍率
    var scale: CGFloat {
        switch self {
        case .none, .blue: return 1
        case .orange: return 1.15
        case .red: return 1.3
        case .purple, .gold: return 1.45
        }
    }
}

enum SelfScoreStyle {
    static let accent = SelfScoreTier.blue.color
    static let wrong = Color(red: 0.88, green: 0.20, blue: 0.20)
    /// 得点の行の正解の数の色
    static let correct = Color(red: 0.13, green: 0.66, blue: 0.36)
    static let line = Color(red: 0.94, green: 0.96, blue: 0.99)

    /// 連続正答の数の段階 (1〜4 青、5〜9 橙、10〜19 赤、20〜 紫)
    static func tier(_ combo: Int) -> SelfScoreTier {
        switch combo {
        case ..<1: return .none
        case 1..<5: return .blue
        case 5..<10: return .orange
        case 10..<20: return .red
        default: return .purple
        }
    }
}

// MARK: - 得点の行

/// 得点、正解の数、連続、ベストの1行。数字が変わるだけで、行そのものは動かない (光る、ふくらむ、揺れるはしない)
private struct SelfScoreLine: View {
    let score: Int
    /// この区間の正解の数 (2026-12-17、S68)
    let nCorrect: Int
    let best: Int
    let combo: Int
    /// この回の始めのベストを超えた
    let isNewBest: Bool
    /// この回答 (誤答) で、2問以上の連続が切れた
    let comboBroken: Bool
    /// 回答の番号 (「連続ストップ」を回答ごとに出し直す)
    let eventIndex: Int?
    @State private var showBreak = false

    var body: some View {
        let tier = SelfScoreStyle.tier(combo)
        HStack(alignment: .firstTextBaseline, spacing: 22) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("得点").font(.system(size: 20, weight: .semibold)).foregroundStyle(.secondary)
                Text("\(score)")
                    .font(.system(size: 32, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(SelfScoreStyle.accent)
                    .contentTransition(.numericText(value: Double(score)))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(SelfScoreStyle.correct)
                Text("正解").font(.system(size: 20, weight: .semibold)).foregroundStyle(.secondary)
                Text("\(nCorrect)")
                    .font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(SelfScoreStyle.correct)
                    .contentTransition(.numericText(value: Double(nCorrect)))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if showBreak {
                    Text("連続ストップ").font(.system(size: 22, weight: .bold)).foregroundStyle(SelfScoreStyle.wrong)
                } else {
                    Image(systemName: combo > 0 ? "flame.fill" : "flame")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(tier.color)
                    Text("\(combo) 連続").font(.system(size: 24, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(tier.color)
                        .contentTransition(.numericText(value: Double(combo)))
                }
            }
            .frame(minWidth: 130)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if isNewBest {
                    Image(systemName: "crown.fill").font(.system(size: 18)).foregroundStyle(SelfScoreTier.gold.color)
                }
                Text("ベスト").font(.system(size: 18, weight: .semibold)).foregroundStyle(.secondary)
                Text("\(best)").font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: Double(best)))
            }
        }
        // 中の文字は1つずつ見せない (下で行全体を1つの要素にする)
        .accessibilityHidden(true)
        .padding(.horizontal, 24)
        .padding(.vertical, 4)
        .background(Capsule().fill(SelfScoreStyle.line))
        .fixedSize()
        // 行の中の数字を1つの要素にまとめる (UI テストがテンキーの数字と取り違えないように)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("得点 \(score)、正解 \(nCorrect)、ベスト \(best)、連続 \(combo)")
        .accessibilityIdentifier("self_score_panel")
        .animation(.snappy(duration: 0.2), value: score)
        .animation(.snappy(duration: 0.2), value: combo)
        .animation(.snappy(duration: 0.2), value: nCorrect)
        .onChange(of: eventIndex) { _, _ in
            guard comboBroken else { return }
            showBreak = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { showBreak = false }
        }
        .onChange(of: combo) { _, new in
            // 正解して連続が始まったら、すぐに連続の表示に戻す
            if new > 0 { showBreak = false }
        }
    }
}

// MARK: - 一度だけ動く部品

/// 問題の数字のうしろで、ぱっと光って消える
private struct SelfProblemGlow: View {
    let color: Color
    @State private var t = false

    var body: some View {
        RoundedRectangle(cornerRadius: 48)
            .fill(RadialGradient(colors: [color.opacity(0.75), color.opacity(0)], center: .center,
                                 startRadius: 10, endRadius: 230))
            .scaleEffect(t ? 1.1 : 0.9)
            .opacity(t ? 0 : 1)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.55)) { t = true } }
    }
}

/// 押したキーに重ねて光らせる
private struct SelfKeyFlash: View {
    let color: Color
    @State private var t = false

    var body: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(color.opacity(t ? 0 : 0.7))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(color.opacity(t ? 0 : 1), lineWidth: 8))
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.45)) { t = true } }
    }
}

/// 問題の右に出て、少しだけ上がって消える「+10」と「×」
private struct SelfScorePop: View {
    let text: String
    let color: Color
    let size: CGFloat
    let durationMs: Int
    @State private var shown = false
    @State private var fading = false

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .black, design: .rounded))
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.4), radius: 8)
            .fixedSize()
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .scaleEffect(shown ? 1 : 0.5)
            .offset(y: fading ? -12 : 0)
            .opacity(fading ? 0 : (shown ? 1 : 0))
            .onAppear {
                let total = Double(durationMs) / 1000
                withAnimation(.spring(response: 0.25, dampingFraction: 0.4)) { shown = true }
                withAnimation(.easeIn(duration: total * 0.4).delay(total * 0.6)) { fading = true }
            }
    }
}

/// 得点の行に重ねて出る「5 連続!」「ベスト更新!」。その場でふくらんで、消える
private struct SelfBanner: View {
    let text: String
    let icon: String
    let color: Color
    let durationMs: Int
    @State private var shown = false
    @State private var fading = false

    var body: some View {
        Label(text, systemImage: icon)
            .font(.system(size: 34, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 26)
            .padding(.vertical, 6)
            .background(Capsule().fill(LinearGradient(colors: [color, color.opacity(0.8)],
                                                      startPoint: .top, endPoint: .bottom)))
            .shadow(color: color.opacity(0.5), radius: 12)
            .fixedSize()
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .scaleEffect(shown ? 1 : 0.6)
            .opacity(fading ? 0 : (shown ? 1 : 0))
            .onAppear {
                let total = Double(durationMs) / 1000
                withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { shown = true }
                withAnimation(.easeIn(duration: total * 0.3).delay(total * 0.7)) { fading = true }
            }
    }
}

// MARK: - 星と紙吹雪

/// 1回の飛び散り。粒の向き、速さ、大きさは見た目だけのものなので、毎回ふつうの乱数で決める (記録には関係しない)
struct SelfBurst: Identifiable {
    enum Shape { case star, confetti, ring }

    struct Particle {
        var velocity: CGVector
        var size: CGFloat
        var color: Color
        var spin: Double
        var shape: Shape
    }

    let id = UUID()
    let origin: CGPoint
    let start = Date()
    let lifetime: Double
    let gravity: CGFloat
    /// 速さの減り方 (大きいほど早く止まる)。星はキーのすぐまわりで止まるようにする
    let drag: Double
    /// 出す位置を左右にばらす幅 (紙吹雪を列の幅に広げて落とす)
    let spread: CGFloat
    let particles: [(Particle, CGFloat)]

    /// 押したキーのまわり (半径 160 pt ほど。列の外は切り取る) に星が散る。連続が長いほど数が多く、大きい
    /// (2026-12-17、S68 で数、大きさ、範囲を強めた。それまでは 8 + 連続 (12 まで) 個、半径 100 pt ほど)
    static func sparkles(at p: CGPoint, tier: SelfScoreTier, combo: Int) -> SelfBurst {
        let n = 14 + min(combo, 16)
        let parts = (0..<n).map { _ -> (Particle, CGFloat) in
            let a = Double.random(in: 0..<(2 * .pi))
            let v = CGFloat.random(in: 450...800)
            return (Particle(velocity: CGVector(dx: cos(a) * v, dy: sin(a) * v),
                             size: CGFloat.random(in: 11...20) * tier.scale,
                             color: Bool.random() ? tier.color : SelfScoreTier.gold.color,
                             spin: Double.random(in: -8...8), shape: .star), 0)
        }
        return SelfBurst(origin: p, lifetime: 0.65, gravity: 0, drag: 5, spread: 0, particles: parts)
    }

    /// 紙吹雪 (得点の行の高さから、列の幅の中にゆっくり落ちる)。halfWidth は左右にばらす幅の半分
    /// (計算の画面は列の幅 480 pt に合わせて 220。ゲームのカードは幅 351 pt なので狭くする)
    static func confetti(from p: CGPoint, colors: [Color], count: Int, halfWidth: CGFloat = 220) -> SelfBurst {
        let parts = (0..<count).map { _ -> (Particle, CGFloat) in
            (Particle(velocity: CGVector(dx: CGFloat.random(in: -40...40), dy: CGFloat.random(in: 40...160)),
                      size: CGFloat.random(in: 9...15), color: colors.randomElement() ?? .orange,
                      spin: Double.random(in: -10...10), shape: .confetti),
             CGFloat.random(in: -halfWidth...halfWidth))
        }
        return SelfBurst(origin: p, lifetime: 1.3, gravity: 380, drag: 0, spread: 1, particles: parts)
    }

    /// その場で広がって消える輪 (P のゲームの、2048 で合体したマス。S の計算の画面では使わない (S66)。single_decisions S70)。
    /// radius は広がりきったときの半径
    static func ring(at p: CGPoint, color: Color, radius: CGFloat, lifetime: Double = 0.45) -> SelfBurst {
        SelfBurst(origin: p, lifetime: lifetime, gravity: 0, drag: 0, spread: 0,
                  particles: [(Particle(velocity: .zero, size: radius, color: color, spin: 0, shape: .ring), 0)])
    }

    /// 小さな粒が少し飛んで落ちる (P のゲームの、つみあげで削れた所。single_decisions S69)
    static func dust(at p: CGPoint, color: Color, count: Int = 10) -> SelfBurst {
        let parts = (0..<count).map { _ -> (Particle, CGFloat) in
            let a = Double.random(in: (-.pi * 0.95)...(-.pi * 0.05))
            let v = CGFloat.random(in: 120...300)
            return (Particle(velocity: CGVector(dx: cos(a) * v, dy: sin(a) * v), size: CGFloat.random(in: 5...9),
                             color: color, spin: Double.random(in: -10...10), shape: .confetti), 0)
        }
        return SelfBurst(origin: p, lifetime: 0.6, gravity: 900, drag: 2, spread: 0, particles: parts)
    }
}

/// 飛び散りを描く層。出ている間だけ毎フレーム描き直す (P のゲームの演出でも使う)
struct SelfParticleLayer: View {
    let bursts: [SelfBurst]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: bursts.isEmpty)) { timeline in
            Canvas { ctx, _ in
                let now = timeline.date
                for b in bursts {
                    let t = now.timeIntervalSince(b.start)
                    guard t >= 0, t < b.lifetime else { continue }
                    let progress = t / b.lifetime
                    // 速さが指数的に減るときの、進んだ距離の係数 (drag が 0 なら t)
                    let travel = b.drag > 0 ? (1 - exp(-b.drag * t)) / b.drag : t
                    let alpha = progress < 0.6 ? 1 : 1 - (progress - 0.6) / 0.4
                    for (p, offsetX) in b.particles {
                        let x = b.origin.x + offsetX * b.spread + p.velocity.dx * travel
                        let y = b.origin.y + p.velocity.dy * travel + 0.5 * b.gravity * t * t
                        var c = ctx
                        c.opacity = alpha
                        c.translateBy(x: x, y: y)
                        c.rotate(by: .radians(p.spin * t))
                        switch p.shape {
                        case .star:
                            c.fill(Self.star(size: p.size * CGFloat(1 - 0.4 * progress)), with: .color(p.color))
                        case .confetti:
                            let w = p.size, h = p.size * 0.5 * CGFloat(abs(cos(p.spin * t)) + 0.2)
                            c.fill(Path(CGRect(x: -w / 2, y: -h / 2, width: w, height: h)), with: .color(p.color))
                        case .ring:
                            // 速く広がって、ゆっくり消える
                            let r = p.size * CGFloat(0.35 + 0.65 * (1 - pow(1 - progress, 3)))
                            var rc = ctx
                            rc.opacity = 1 - progress
                            rc.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                                      with: .color(p.color), lineWidth: CGFloat(3 + 5 * (1 - progress)))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 中心が原点の5つ星
    static func star(size: CGFloat) -> Path {
        var path = Path()
        for i in 0..<10 {
            let r = i % 2 == 0 ? size : size * 0.45
            let a = Double(i) * .pi / 5 - .pi / 2
            let pt = CGPoint(x: cos(a) * r, y: sin(a) * r)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}
