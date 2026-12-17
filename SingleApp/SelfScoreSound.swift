import AVFoundation
import SingleCore

/// 自己実験の S の、計算の正解の効果音 (研究計画 5.2、single_decisions S63)。
/// 2台版と共有の GameApp/GameSound.swift には足さず、1台版の側に別に置く (研究計画 5.2 の決まり)。
/// 作り方はゲームの効果音と同じ (正弦波に2倍音を少し足し、立ち上がり 5 ms と指数的な減衰。既存のゲームの音を真似ない)。
/// 正解ごとに短い2音をはっきり鳴らし、連続正答の区切り (5、10、15…) では上がる4音を大きめに鳴らす。
/// この回の始めのベストを超えた瞬間は、短いファンファーレ (6音) を鳴らす (2026-12-16 追加、S65)。
/// 誤答では、低い2音 (下がる) を鳴らす (2026-12-16 追加、S66)。
/// 鳴った時刻は items.csv の answered_* と同じ (回答の直後に鳴らす) なので、記録には書かない。
/// 2026-12-17 から、P の回でゲームの演出を使う版では、ゲームの節目の音もここで鳴らす (single_decisions S69)。
/// ゲームのもとの効果音 (GameSound) はそのまま鳴り、これは重ねて鳴らす。鳴った時刻は touches.csv の操作と同じ。
/// 音声の設定 (AVAudioSession) は起動時の Chime.shared.prepare() のものをそのまま使う
@MainActor
final class SelfScoreSound {
    static let shared = SelfScoreSound()

    enum Effect: Hashable {
        /// 正解した
        case correct
        /// 連続正答の区切りに達した (ボーナス)
        case milestone
        /// この回の始めのベストを超えた
        case bestUpdate
        /// 誤答した
        case wrong
        /// P のゲーム: つみあげでぴったり置けた、2048 で大きな数ができた (きらめく短い3音)
        case gameSparkle
        /// P のゲーム: 節目 (つみあげの5段ごと、2048 でこの回の最大の数を更新した) (上がる5音)
        case gameMilestone
        /// P のゲーム: 2048 で合体のあるスワイプが続いた。step (1〜) が増えるほど高い短い2音 (single_decisions S70)
        case gameCombo(step: Int)
    }

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var enabled = false

    /// 音の大きさを渡して鳴らせる状態にする。S の回は計算の演出の大きさ、P でゲームの演出を使う回はゲームの演出の大きさを渡す。
    /// どちらもない回 (本番と、ゲームの演出を使わない P) では nil を渡し、鳴らさない
    func prepare(volume: Double?) {
        enabled = volume != nil
        guard let volume else { return }
        if players.isEmpty {
            // 速く答えて音が重なっても切れないよう、鳴らす口を4つ用意して順に使う
            for _ in 0..<4 {
                let p = AVAudioPlayerNode()
                engine.attach(p)
                engine.connect(p, to: engine.mainMixerNode, format: format)
                players.append(p)
            }
        }
        engine.mainMixerNode.outputVolume = Float(volume)
        if !engine.isRunning { try? engine.start() }
    }

    func play(_ effect: Effect) {
        guard enabled, !players.isEmpty else { return }
        // 音の出先が変わる (AirPods のつながり直しなど) と engine は止まるので、そのつど動かし直す
        if !engine.isRunning { try? engine.start() }
        let buffer = buffers[effect] ?? Self.render(effect, format: format)
        buffers[effect] = buffer
        guard let buffer else { return }
        let p = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        p.scheduleBuffer(buffer, at: nil, options: .interrupts)
        p.play()
    }

    // MARK: - 音を作る

    /// 音の並び (高さ Hz、長さ 秒) と大きさ
    private static func notes(_ effect: Effect) -> (notes: [(Double, Double)], gain: Double) {
        switch effect {
        case .correct:
            return ([(1_319, 0.05), (1_760, 0.1)], 0.55)
        case .milestone:
            return ([(1_047, 0.07), (1_319, 0.07), (1_568, 0.07), (2_093, 0.24)], 0.85)
        case .wrong:
            return ([(220, 0.12), (165, 0.26)], 0.8)
        case .gameSparkle:
            return ([(2_093, 0.04), (2_637, 0.04), (3_136, 0.1)], 0.45)
        case .gameCombo(let step):
            // 1段ごとに全音 (2 半音) 上げる。8段で止める
            let f = 880 * pow(2, Double((min(max(step, 1), 8) - 1) * 2) / 12)
            return ([(f, 0.05), (f * 1.5, 0.09)], 0.5)
        case .gameMilestone:
            return ([(784, 0.06), (988, 0.06), (1_175, 0.06), (1_568, 0.06), (1_976, 0.22)], 0.8)
        case .bestUpdate:
            return ([(1_047, 0.09), (1_319, 0.09), (1_568, 0.09), (2_093, 0.14), (1_568, 0.09), (2_093, 0.36)], 0.9)
        }
    }

    private static func render(_ effect: Effect, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let (notes, gain) = notes(effect)
        let rate = format.sampleRate
        // 確保する大きさは、書き込む各音のサンプル数の合計にする (秒で足してから丸めると、小数の誤差で
        // 足りなくなり落ちることがある。single_decisions S61)
        let counts = notes.map { Int($0.1 * rate) }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(counts.reduce(0, +))),
              let data = buffer.floatChannelData?[0] else { return nil }
        var i = 0
        for ((freq, seconds), n) in zip(notes, counts) {
            for k in 0..<n {
                let t = Double(k) / rate
                let attack = min(1, t / 0.005)
                let decay = exp(-t / (seconds * 0.35))
                let wave = sin(2 * .pi * freq * t) + 0.25 * sin(4 * .pi * freq * t)
                data[i] = Float(gain * attack * decay * wave / 1.25)
                i += 1
            }
        }
        buffer.frameLength = AVAudioFrameCount(i)
        return buffer
    }
}
