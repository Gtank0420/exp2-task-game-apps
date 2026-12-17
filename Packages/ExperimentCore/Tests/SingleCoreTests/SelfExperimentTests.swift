import ExperimentCore
import Foundation
import GameCore
import XCTest
@testable import SingleCore

/// 自己実験 E1 (SelfExperiment.swift、single_decisions S63) のテスト
@MainActor
final class SelfExperimentTests: XCTestCase {
    private var tmp: URL!
    private var clock: VirtualClock!
    private var store: SingleSessionStore!

    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("exp2-self-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        clock = VirtualClock(start: Timestamp(unixMs: 1_793_000_000_000, monoMs: 100_000))
        store = SingleSessionStore(rootURL: tmp, clock: clock)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    // MARK: - 得点の規則

    func testScoreRule() {
        let rule = SelfScoreRule.standard
        XCTAssertEqual(SelfScoreState.replay(Array(repeating: true, count: 5), rule: rule).score, 100, "5問正解で 50 + ボーナス 50")
        XCTAssertEqual(SelfScoreState.replay(Array(repeating: true, count: 10), rule: rule).score, 200)
        // 4問正解、誤答で連続が切れる、5問正解 → 9問 × 10 + ボーナス1回
        let mixed = [true, true, true, true, false, true, true, true, true, true]
        let s = SelfScoreState.replay(mixed, rule: rule)
        XCTAssertEqual(s.score, 140)
        XCTAssertEqual(s.combo, 5)
        XCTAssertEqual(s.nAnswered, 10)
        XCTAssertEqual(s.nCorrect, 9, "誤答は正解の数に入れない")
        XCTAssertEqual(SelfScoreState.replay([false, false], rule: rule).score, 0, "誤答は減点しない")

        var state = SelfScoreState()
        for _ in 0..<4 { XCTAssertEqual(state.record(correct: true, rule: rule).bonus, 0) }
        let fifth = state.record(correct: true, rule: rule)
        XCTAssertEqual(fifth, SelfScoreEvent(answerIndex: 4, correct: true, points: 10, bonus: 50, combo: 5,
                                             comboBefore: 4, scoreAfter: 100))
        let wrong = state.record(correct: false, rule: rule, digit: 3)
        XCTAssertEqual(wrong, SelfScoreEvent(answerIndex: 5, correct: false, points: 0, bonus: 0, combo: 0,
                                             comboBefore: 5, scoreAfter: 100, digit: 3))
    }

    // MARK: - 設定

    func testProductionConfigIsUnchanged() throws {
        let prod = SingleConfig.production
        XCTAssertNil(prod.selfExperiment)
        XCTAssertEqual(prod.schemaVersion, 2, "本番の記録の版は変えない")
        XCTAssertEqual(prod.popup.waitMinMs, 120_000)
        XCTAssertEqual(prod.popup.waitMaxMs, 240_000)
        let json = String(decoding: try ExperimentJSON.encoder().encode(prod), as: UTF8.self)
        XCTAssertFalse(json.contains("self_experiment"), "本番の meta.json には書き出さない")
        XCTAssertFalse(SingleSessionStore.isAllowedParticipantId("SELF01", config: prod), "本番の設定では自己実験の ID を受け付けない")
    }

    func testSelfConfig() throws {
        let c = SingleConfig.selfExperiment(SelfExperimentConfig(condition: .s))
        XCTAssertEqual(c.schemaVersion, SingleConfig.selfSchemaVersion)
        XCTAssertEqual(c.popup.waitMinMs, 45_000)
        XCTAssertEqual(c.popup.waitMaxMs, 90_000)
        XCTAssertEqual(c.popup.seed, SingleConfig.production.popup.seed)
        XCTAssertEqual(c.segments, SingleConfig.production.segments, "区間は本番と同じ")
        XCTAssertEqual(c.guide, SingleConfig.production.guide, "説明の文面は P と S で本番と同じ")
        XCTAssertEqual(c.texts, SingleConfig.production.texts)
        let waits = (0..<200).map { c.popup.waitMs(index: $0) }
        XCTAssertTrue(waits.allSatisfy { (45_000...90_000).contains($0) })
        for ok in ["SELF01", "SELF09", "SELFPILOT01"] {
            XCTAssertTrue(SingleSessionStore.isAllowedParticipantId(ok, config: c), ok)
            XCTAssertTrue(SingleConfig.isSelfExperimentId(ok.lowercased()), ok)
        }
        for ng in ["S01", "SPILOT01", "SELF", "DEV_SELF01"] {
            XCTAssertFalse(SingleSessionStore.isAllowedParticipantId(ng, config: c), ng)
        }
        XCTAssertFalse(SingleConfig.isSelfExperimentId("S01"))
        XCTAssertTrue(c.selfExperiment!.showsScore(in: .focus))
        XCTAssertTrue(c.selfExperiment!.showsScore(in: .free))
        XCTAssertFalse(c.selfExperiment!.showsScore(in: .gameOnly))
        XCTAssertFalse(SelfExperimentConfig(condition: .p).showsScore(in: .focus))
        // ゲームの演出 (single_decisions S69): P の回だけ。S の回の meta.json には書き出さない
        XCTAssertNil(c.selfExperiment!.gameEffects)
        let sJson = String(decoding: try ExperimentJSON.encoder().encode(c), as: UTF8.self)
        XCTAssertFalse(sJson.contains("game_effects"), "S の回には書き出さない")
        let p = SingleConfig.selfExperiment(SelfExperimentConfig(condition: .p))
        XCTAssertEqual(p.selfExperiment!.gameEffects, SelfGameEffectsConfig.usedInP ? .standard : nil)
        XCTAssertEqual(p.games, SingleConfig.production.games, "ゲームの規則は P でも本番と同じ")
        let pJson = String(decoding: try ExperimentJSON.encoder().encode(p), as: UTF8.self)
        XCTAssertEqual(pJson.contains("game_effects"), SelfGameEffectsConfig.usedInP)
        // ゲームの演出の項目がない版 (2026-12-16) の meta.json も読める
        let old = try ExperimentJSON.decoder().decode(
            SingleConfig.self, from: Data(sJson.replacingOccurrences(of: "\"condition\" : \"S\"", with: "\"condition\" : \"P\"").utf8))
        XCTAssertEqual(old.selfExperiment?.condition, .p)
        XCTAssertNil(old.selfExperiment?.gameEffects)
        // 開発用の短縮では待ち時間を短くする
        let dev = SingleConfig.dev(shortDurations: true, simulatedParticipant: nil, selfExperiment: SelfExperimentConfig(condition: .s))
        XCTAssertEqual(dev.popup.waitMinMs, SingleConfig.devShortPopupWaitMs.lowerBound)
        XCTAssertNotNil(dev.selfExperiment)
        let devFull = SingleConfig.dev(shortDurations: false, simulatedParticipant: nil, selfExperiment: SelfExperimentConfig(condition: .p))
        XCTAssertEqual(devFull.popup.waitMinMs, 45_000, "開発用の本番の長さでは自己実験の待ち時間")
        // 予定 (分析計画 3.2)
        XCTAssertEqual(["SELF01", "SELF02", "SELF03", "SELF04", "SELF05", "SELF06", "SELF07", "SELF08"]
            .compactMap { SingleConfig.selfSchedule[$0]?.rawValue }.joined(), "SPPSSPSP")
    }

    // MARK: - 進行

    private func selfConfig(_ condition: SelfCondition, best: SelfBestScores = SelfBestScores()) -> SingleConfig {
        var c = SingleConfig.dev(shortDurations: true, simulatedParticipant: nil,
                                 selfExperiment: SelfExperimentConfig(condition: condition, bestAtStart: best))
        c.segments[0].durationMs = 3_000
        c.segments[1].durationMs = 2_000
        c.segments[2].durationMs = 20_000
        c.popup.waitMinMs = 4_000
        c.popup.waitMaxMs = 4_000
        return c
    }

    private func newController(_ id: String, _ config: SingleConfig) throws -> SingleController {
        let meta = SingleSessionMeta(participantId: id, handedness: .right, config: config, createdAt: clock.now(),
                                     app: AppInfo(version: "0.1.0", build: "1"),
                                     device: DeviceInfo(model: "test", systemName: "iPadOS", systemVersion: "27.1"),
                                     screen: ScreenInfo(widthPt: 1194, heightPt: 834, scale: 2))
        return SingleController(newSessionWith: try store.createSession(meta: meta), config: config, clock: clock)
    }

    private func advance(_ c: SingleController, ms: Int) {
        for _ in 0..<(ms / 10) {
            clock.advance(10)
            c.tick()
        }
    }

    private func answer(_ c: SingleController, correct: Bool) {
        guard case .problem(let p) = c.screen else { return XCTFail("問題が出ていない: \(c.screen)") }
        clock.advance(200)
        c.keypadTap(digit: correct ? p.correctAnswer : (p.correctAnswer + 1) % 10, at: clock.now())
    }

    private func goToFocus(_ c: SingleController) {
        c.experimenterAdvance()
        for _ in c.config.guide.explanationPages { c.participantNext() }
        c.participantNext()
        XCTAssertEqual(c.screen, .segmentIntro(.focus))
        c.participantStart()
    }

    func testScoreShownOnlyInSAndCountsAnswers() throws {
        let c = try newController("DEV_SELF01", selfConfig(.s, best: SelfBestScores(focus: 30, free: 0)))
        XCTAssertNil(c.selfScore)
        goToFocus(c)
        XCTAssertEqual(c.selfScore, SelfScoreState())
        XCTAssertEqual(c.selfBest, 30, "始めのベスト")
        for _ in 0..<5 { answer(c, correct: true) }
        XCTAssertEqual(c.selfScore?.score, 100)
        XCTAssertEqual(c.lastSelfScoreEvent?.bonus, 50)
        XCTAssertEqual(c.selfBest, 100, "いまの得点がベストを超えたら、ベストも同じ値を出す")
        answer(c, correct: false)
        XCTAssertEqual(c.selfScore?.combo, 0)
        XCTAssertEqual(c.selfScore?.score, 100)

        // ゲームのみの区間では出さない
        advance(c, ms: 3_000)
        XCTAssertEqual(c.screen, .segmentEnd(.focus))
        c.participantNext()
        c.participantStart()
        XCTAssertNil(c.selfScore)
        advance(c, ms: 2_100)
        c.participantNext()
        // 自由区間は 0 から数える
        c.participantStart()
        XCTAssertEqual(c.selfScore, SelfScoreState())
        answer(c, correct: true)
        XCTAssertEqual(c.selfScore?.score, 10)
        // ポップアップで未回答のまま閉じた問題は、連続を切らない
        advance(c, ms: 4_000)
        XCTAssertNotNil(c.popup)
        XCTAssertEqual(c.selfScore?.score, 10, "ポップアップの間も得点は残る")
        c.closePopup()
        for _ in 0..<4 { answer(c, correct: true) }
        XCTAssertEqual(c.selfScore?.combo, 5)
        XCTAssertEqual(c.selfScore?.score, 100)
    }

    func testPHasNoScoreOnScreen() throws {
        let c = try newController("DEV_SELF02", selfConfig(.p))
        goToFocus(c)
        answer(c, correct: true)
        XCTAssertNil(c.selfScore)
        XCTAssertNil(c.selfBest)
        XCTAssertNil(c.lastSelfScoreEvent)
    }

    func testScoreContinuesAfterCrash() throws {
        let config = selfConfig(.s)
        let c = try newController("DEV_SELF03", config)
        goToFocus(c)
        for _ in 0..<7 { answer(c, correct: true) }
        XCTAssertEqual(c.selfScore?.score, 120)
        // 落ちて開き直す
        clock.advance(5_000)
        let resumed = SingleController(resuming: try store.openSession("DEV_SELF03"), config: config, clock: clock)
        XCTAssertEqual(resumed.screen, .resumePrompt)
        resumed.experimenterAdvance()
        XCTAssertEqual(resumed.screen, .segmentIntro(.focus), "再開は区間の開始画面から (2台版と同じ)")
        resumed.participantStart()
        XCTAssertEqual(resumed.selfScore?.score, 120, "items.csv から計算し直して続きから数える")
        XCTAssertEqual(resumed.selfScore?.combo, 7)
        for _ in 0..<3 { answer(resumed, correct: true) }
        XCTAssertEqual(resumed.selfScore?.score, 200, "10 問目で2回目のボーナス")
    }

    // MARK: - 回をまたぐベスト

    func testBestScoresComeFromEarlierSSessions() throws {
        XCTAssertEqual(store.selfBestScores(isDevMode: true).best, SelfBestScores())
        // S の回: 計算のみで 7 問正解 (120 点)
        let s1 = try newController("DEV_SELF01", selfConfig(.s))
        goToFocus(s1)
        for _ in 0..<7 { answer(s1, correct: true) }
        // P の回: たくさん正解しても入れない
        let p1 = try newController("DEV_SELF02", selfConfig(.p))
        goToFocus(p1)
        for _ in 0..<12 { answer(p1, correct: true) }
        // S の回: 計算のみで 5 問正解 (100 点)
        let s2 = try newController("DEV_SELF03", selfConfig(.s))
        goToFocus(s2)
        for _ in 0..<5 { answer(s2, correct: true) }

        let best = store.selfBestScores(isDevMode: true)
        XCTAssertEqual(best.best, SelfBestScores(focus: 120, free: 0))
        XCTAssertEqual(best.sourceIds, ["DEV_SELF01", "DEV_SELF03"])
        XCTAssertEqual(store.selfBestScores(isDevMode: false).best, SelfBestScores(), "開発用の回は本番のベストに入れない")
    }
}
