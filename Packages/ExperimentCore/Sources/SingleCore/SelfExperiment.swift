// 自己実験 E1 (研究計画 docs/research_plan_2026-12.md 5章、分析計画 docs/analysis_plan_exp2_single_v2.md 3.2、9章) の設定と得点。
//
// 1台版の流れはそのままに、次の2つの条件を、被験者 ID が SELF〜 (本番) と SELFPILOT〜 (練習) のときだけ使う。
// - P (得点なし): 計算の画面はいまの1台版と同じ。2026-12-17 から、ゲーム (ゲームのみの区間とポップアップ) に演出と効果音を足す
//   (下の SelfGameEffectsConfig。ゲームの規則と操作は変えない。同じ日にユーザーが採ると決めた。single_decisions S69、S70)
// - S (得点あり): 計算のみの区間と自由区間の計算の画面に、得点、連続正答、回をまたいで持ち越すベストスコアを出し、
//   正解ごとに効果音と演出を付ける (演出は問題とテンキーのまわりだけ。制限時間、速さのボーナス、レベルはない)
// どちらの条件も、ポップアップの待ち時間を 45〜90 秒にする (研究計画 9章 D-R4)。
// 1台版の本番 (S01〜、SPILOT01〜) の設定と出力は変えない (この設定は SingleConfig.selfExperiment が nil のとき書き出されない)。
//
// 得点は items.csv の回答の並びだけから決まる (SelfScoreState.replay)。Python 版は tools/exp2/single_self.py。
// 記録の列は増やさず、条件と、各回の始めのベストスコアを meta.json の config_snapshot.self_experiment に残す。

import ExperimentCore
import Foundation

/// 自己実験の条件
public enum SelfCondition: String, Codable, CaseIterable, Sendable {
    /// 得点なし (計算の画面はいまの1台版のまま。ゲームには演出を足す)
    case p = "P"
    /// 得点あり
    case s = "S"
}

/// 得点の付け方 (2026-12-16 ユーザー判断、single_decisions S63)。
/// 正解1問で pointsPerCorrect、連続正答が comboStep の倍数 (5、10、15…) に達するたびに comboBonus を足す。
/// 誤答は減点せず、連続を 0 に戻すだけ。ポップアップや区間の終わりで未回答のまま閉じた問題は、連続を切らない
public struct SelfScoreRule: Codable, Equatable, Sendable {
    public var pointsPerCorrect: Int
    public var comboStep: Int
    public var comboBonus: Int

    public init(pointsPerCorrect: Int, comboStep: Int, comboBonus: Int) {
        self.pointsPerCorrect = pointsPerCorrect
        self.comboStep = comboStep
        self.comboBonus = comboBonus
    }

    public static let standard = SelfScoreRule(pointsPerCorrect: 10, comboStep: 5, comboBonus: 50)
}

/// 区間ごとのベストスコア。計算のみ (3分) と自由区間 (20分) は長さが違うので別に持つ
public struct SelfBestScores: Codable, Equatable, Sendable {
    public var focus: Int
    public var free: Int

    public init(focus: Int = 0, free: Int = 0) {
        self.focus = focus
        self.free = free
    }

    public subscript(segment: SegmentID) -> Int {
        get { segment == .free ? free : (segment == .focus ? focus : 0) }
        set {
            switch segment {
            case .focus: focus = newValue
            case .free: free = newValue
            case .gameOnly: break
            }
        }
    }
}

/// S の演出と効果音の設定。音の高さや長さ、動きの形は画面側 (SingleApp/SelfScoreViews.swift、SelfScoreSound.swift) に置く
/// (ゲームの効果音と同じ扱い、single_decisions S55)
public struct SelfFeedbackConfig: Codable, Equatable, Sendable {
    /// 正解ごとの「+10」と、区切りの「5 連続 +50」を出しておく長さ (ms)
    public var correctPopMs: Int
    public var milestonePopMs: Int
    /// 効果音の大きさ (0〜1)。ゲームの効果音 (sound.volume) とは別に持つ
    public var soundVolume: Double

    public init(correctPopMs: Int, milestonePopMs: Int, soundVolume: Double) {
        self.correctPopMs = correctPopMs
        self.milestonePopMs = milestonePopMs
        self.soundVolume = soundVolume
    }

    public static let standard = SelfFeedbackConfig(correctPopMs: 600, milestonePopMs: 1_200, soundVolume: 0.6)
}

/// P のゲームの演出の設定 (2026-12-17 ユーザーの案、single_decisions S69)。演出の形と音の高さは画面側
/// (SingleApp/SingleGameViews.swift、SelfScoreSound.swift) に置く。ゲームの規則、速さ、配置、操作は変えない
public struct SelfGameEffectsConfig: Codable, Equatable, Sendable {
    /// 足した効果音の大きさ (0〜1)。ゲームのもとの効果音 (sound.volume) とは別に持つ
    public var soundVolume: Double

    public init(soundVolume: Double) {
        self.soundVolume = soundVolume
    }

    public static let standard = SelfGameEffectsConfig(soundVolume: 0.6)

    /// P の回でゲームの演出を使うか (2026-12-17 に採ると決めた)。この1か所で切り替える (使わないなら false)。
    /// 使わない回の meta.json には game_effects を書き出さない (2026-12-16 の版と同じになる)
    public static let usedInP = true
}

/// 自己実験の設定 (meta.json の config_snapshot.self_experiment)
public struct SelfExperimentConfig: Codable, Equatable, Sendable {
    public var condition: SelfCondition
    /// 得点を出す区間 (計算のみと自由区間)
    public var scoredSegments: [SegmentID]
    public var score: SelfScoreRule
    /// この回の始めのベストスコア。それまでの S の回 (練習を含む。開発用は開発用の中だけ) の、区間ごとの最高点。
    /// P の回でも同じように求めて残す (表示はしない)
    public var bestAtStart: SelfBestScores
    /// bestAtStart を求めるのに使った S の回の被験者 ID (作った順ではなく名前の順)
    public var bestSourceIds: [String]
    public var feedback: SelfFeedbackConfig
    /// ゲームの演出 (P の回だけ。SelfGameEffectsConfig.usedInP が false の版と S の回では nil で、meta.json に書き出さない)
    public var gameEffects: SelfGameEffectsConfig?

    public init(condition: SelfCondition, bestAtStart: SelfBestScores = SelfBestScores(), bestSourceIds: [String] = [],
                scoredSegments: [SegmentID] = [.focus, .free], score: SelfScoreRule = .standard,
                feedback: SelfFeedbackConfig = .standard) {
        self.condition = condition
        self.scoredSegments = scoredSegments
        self.score = score
        self.bestAtStart = bestAtStart
        self.bestSourceIds = bestSourceIds
        self.feedback = feedback
        gameEffects = condition == .p && SelfGameEffectsConfig.usedInP ? .standard : nil
    }

    /// この区間で得点を画面に出すか (S の計算のみと自由区間だけ)
    public func showsScore(in segment: SegmentID) -> Bool {
        condition == .s && scoredSegments.contains(segment)
    }
}

/// 1回の回答で得点がどう動いたか (画面の演出と効果音に使う)
public struct SelfScoreEvent: Equatable, Sendable {
    /// 区間の中の何回目の回答か (演出を回答ごとに作り直すための番号)
    public var answerIndex: Int
    public var correct: Bool
    /// この回答で足した点 (ボーナスを含まない)
    public var points: Int
    /// この回答で足したボーナス (区切りでなければ 0)
    public var bonus: Int
    /// この回答のあとの連続正答の数
    public var combo: Int
    /// この回答の前の連続正答の数 (誤答で連続が切れたかを画面で示すのに使う)
    public var comboBefore: Int = 0
    /// この回答のあとの得点 (ベストを超えた瞬間を画面で示すのに使う)
    public var scoreAfter: Int = 0
    /// 押した数字 (押したキーから演出を出すのに使う)。記録には関係しない
    public var digit: Int? = nil
}

/// 区間の中の得点の状態
public struct SelfScoreState: Equatable, Sendable {
    public var score = 0
    public var combo = 0
    public var nAnswered = 0
    /// 正解の数 (S の得点の行に出す。2026-12-17、single_decisions S68)
    public var nCorrect = 0

    public init() {}

    /// 回答を1つ足す
    @discardableResult
    public mutating func record(correct: Bool, rule: SelfScoreRule, digit: Int? = nil) -> SelfScoreEvent {
        let comboBefore = combo
        var points = 0
        var bonus = 0
        if correct {
            combo += 1
            nCorrect += 1
            points = rule.pointsPerCorrect
            if rule.comboStep > 0, combo % rule.comboStep == 0 { bonus = rule.comboBonus }
        } else {
            combo = 0
        }
        score += points + bonus
        let event = SelfScoreEvent(answerIndex: nAnswered, correct: correct, points: points, bonus: bonus, combo: combo,
                                   comboBefore: comboBefore, scoreAfter: score, digit: digit)
        nAnswered += 1
        return event
    }

    /// 区間の回答 (item_index の順に、正解かどうか) から得点を計算し直す。未回答の問題は含めない
    public static func replay(_ answers: [Bool], rule: SelfScoreRule) -> SelfScoreState {
        var s = SelfScoreState()
        for correct in answers { s.record(correct: correct, rule: rule) }
        return s
    }
}

extension SingleConfig {
    /// 自己実験の被験者 ID (本番 SELF01〜、練習 SELFPILOT01〜。研究計画 9章 D-R5)
    public static let selfIdPatterns = ["^SELF[0-9]+$", "^SELFPILOT[0-9]+$"]
    /// 自己実験のポップアップの待ち時間 (ms、研究計画 9章 D-R4)。10人は 120〜240 秒
    public static let selfPopupWaitMs = 45_000...90_000
    /// 自己実験の記録の形式の版。1台版の本番 (2) に config_snapshot.self_experiment を足したもの。
    /// 列は同じ。本番の出力を変えないよう、本番の設定の版は 2 のまま
    public static let selfSchemaVersion = 3

    /// 入力した ID (DEV_ を付ける前) が自己実験の ID か
    public static func isSelfExperimentId(_ input: String) -> Bool {
        let id = input.trimmingCharacters(in: .whitespaces).uppercased()
        return selfIdPatterns.contains { id.range(of: $0, options: .regularExpression) != nil }
    }

    /// 自己実験の設定 (本番の長さ)。本番の設定から、ID の決まり、ポップアップの待ち時間、版を変え、self_experiment を足す。
    /// 区間、出題、ゲーム、説明の文面と音声は本番と同じ (研究計画 6.0: 説明は本番と同じにする)
    public static func selfExperiment(_ s: SelfExperimentConfig) -> SingleConfig {
        var c = production
        c.schemaVersion = selfSchemaVersion
        c.productionIdPatterns = selfIdPatterns
        c.popup.waitMinMs = selfPopupWaitMs.lowerBound
        c.popup.waitMaxMs = selfPopupWaitMs.upperBound
        c.selfExperiment = s
        return c
    }

    /// 自己実験の本番の予定 (分析計画 3.2。種 20261215 で決めた順)。ID から予定の条件を引く (準備画面の確かめに使う)。
    /// 作り直した回 (SELF09〜) は予定がないので nil
    public static let selfSchedule: [String: SelfCondition] = [
        "SELFPILOT01": .p, "SELFPILOT02": .s,
        "SELF01": .s, "SELF02": .p, "SELF03": .p, "SELF04": .s,
        "SELF05": .s, "SELF06": .p, "SELF07": .s, "SELF08": .p,
    ]
}
