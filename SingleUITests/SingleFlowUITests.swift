// 1台版の画面を、シミュレータで通しで操作する UI テスト。
// 環境変数 SCREENSHOT_DIR があれば、各画面のスクリーンショットをそこへ保存する
// (xcodebuild に TEST_RUNNER_SCREENSHOT_DIR=... を付けて渡す)。
//
// test1 は開発用モードの「超短縮」で、引き継ぎ・説明から実験者の入力まで、参加者の操作で最後まで進める。
// 自由区間ではポップアップが 3〜6 秒ごとに出るので、閉じたり、遊んでから閉じたりしながら回答する。
// test2 は開発用モードで、ポップアップの最中にアプリを強制終了し、ホームから再開して計算の画面に戻ることを確かめる。
// test3 は開発用モードの自己実験 (ID SELF01、条件 S) で、計算の画面に得点の枠が出て、正解で得点と正解の数が増えることを確かめる
// (single_decisions S63、S68)。自由区間の最初のポップアップで止める。
// test4 は開発用モードで、ゲームのみの区間の積み上げ型のブロックが画面の上で動いて描かれることを確かめる (S67)。
// test5 は開発用モードの自己実験 (ID SELF02、条件 P) で、ゲームの演出 (S69) を出しても2つのゲームが遊べることを確かめる。
// 前回のデータが残っていると結果が変わるので、実行前にアプリを削除してから回すこと。

import XCTest

final class SingleFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        // アプリは横向きだけ。シミュレータが縦向きのままだと、要素の位置とタップの座標の向きが食い違う
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
    }

    override func tearDown() {
        // 2台版の UI テスト (縦向きのまま操作する) に向きを持ち越さない
        XCUIDevice.shared.orientation = .portrait
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private func longPress(_ label: String, timeout: TimeInterval = 10) {
        let el = app.staticTexts["\(label)（長押し）"]
        XCTAssertTrue(el.waitForExistence(timeout: timeout), "長押しボタンがない: \(label)")
        el.press(forDuration: 1.4)
    }

    private func waitFor(_ text: String, timeout: TimeInterval) {
        XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: timeout), "表示されない: \(text)")
    }

    /// 説明の画面と区間の開始画面の「次へ」「開始」は、音声が流れ終わってから出る (最長約24秒、single_decisions S54)
    private func tapButton(_ title: String, timeout: TimeInterval = 40) {
        let b = app.buttons[title]
        XCTAssertTrue(b.waitForExistence(timeout: timeout), "ボタンが出ない: \(title)")
        b.tap()
    }

    private var problem: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[2-9] \\+ [2-9]$")).firstMatch
    }

    private var closeButton: XCUIElement { app.buttons["close_popup"] }

    /// 盤の中央を左から右へドラッグする (2048 型のスワイプ)。盤がなければ何もしない
    private func dragAcross(_ board: XCUIElement) {
        guard let frame = try? board.snapshot().frame else { return }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: frame.midX - 80, dy: frame.midY))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: frame.midX + 80, dy: frame.midY)))
    }

    /// 盤の中央を上から下へドラッグする (dragAcross の縦の版)
    private func dragDown(_ board: XCUIElement) {
        guard let frame = try? board.snapshot().frame else { return }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY - 80))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY + 80)))
    }

    /// 要素が消えるまで待つ (消えたら true)
    private func waitGone(_ element: XCUIElement, timeout: TimeInterval = 2) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !element.exists { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    /// 遊ぶ場所や盤の要素。盤のように種類が Other にならないものや、子の要素にも同じ識別子が付くものがあるので、
    /// 種類を問わず最初の1つを使う (ゲームアプリの UI テストと同じ探し方)
    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// 開発用モードの超短縮で、新しいセッションを始めて引き継ぎの画面まで進める
    private func startQuickDevSession(id: String, selfCondition: String? = nil) {
        app.launch()
        waitFor("実験2 1台版", timeout: 10)
        shot("01_home")
        app.staticTexts["実験2 1台版"].press(forDuration: 3.5)
        waitFor("開発用モード: 被験者 ID に DEV_ が付きます", timeout: 5)
        tapButton("超短縮 (10秒・10秒・20秒、ゲームは 3〜6秒ごと)")
        shot("02_home_dev")
        app.buttons["新しいセッション"].tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(id)
        if let selfCondition {
            // 条件の選択の行が増え、「記録開始」がキーボードに隠れるので、改行でキーボードを閉じる
            field.typeText("\n")
            app.buttons[selfCondition].tap()
        }
        app.buttons["右"].tap()
        shot("03_setup")
        app.buttons["記録開始"].tap()
        waitFor("参加者に渡す前に", timeout: 5)
    }

    /// 引き継ぎから、説明の4ページと開始時の頭振りを通って、計算のみの開始画面まで進める
    private func goThroughExplanation(shots: Bool = false) {
        longPress("説明を始める")
        for (i, title) in ["はじめに", "使用する機器・取得するデータ", "実験の流れ", "計算問題のやり方"].enumerated() {
            waitFor(title, timeout: 5)
            XCTAssertTrue(app.buttons["speech_replay"].exists, "説明の画面には、もう一度聞くボタンを出す")
            if shots { shot("05_explain_\(i + 1)") }
            tapButton("次へ")
        }
        waitFor("大きく頭を振ってください", timeout: 5)
        if shots { shot("06_shake_start") }
        tapButton("次へ")
        waitFor("問題を解いてください", timeout: 5)
    }

    /// テンキーの位置 (画面の座標)。テンキーは動かないので、最初に問題が出たときに覚える
    private var keyCenters: [Int: CGPoint] = [:]

    /// 表示中の問題に1回正答する。問題が出ていなければ何もせず false。
    /// 1台版では、問題を読んでから押すまでの間にポップアップが割り込むことがある。そのとき失敗しないよう、
    /// 問題は snapshot で読み (消えていれば読み直す)、テンキーは覚えた位置を押す (消えていれば、その位置の
    /// ゲームなどを押すことになる。実際の参加者の指と同じ)
    @discardableResult
    private func answerOnce(correct: Bool = true) -> Bool {
        guard let label = try? problem.snapshot().label else { return false }
        let parts = label.components(separatedBy: " + ").compactMap { Int($0) }
        guard parts.count == 2 else { return false }
        if keyCenters.isEmpty {
            // 自己実験の S では得点の枠にも数字があるので、テンキーの大きさ (128 × 112 pt) のものだけを使う
            for d in 0...9 {
                let matches = app.staticTexts.matching(NSPredicate(format: "label == %@", "\(d)")).allElementsBoundByIndex
                for e in matches {
                    if let frame = try? e.snapshot().frame, frame.height >= 100 {
                        keyCenters[d] = CGPoint(x: frame.midX, y: frame.midY)
                    }
                }
            }
            guard keyCenters.count == 10 else {
                keyCenters = [:]
                return false
            }
        }
        let p = keyCenters[((parts[0] + parts[1]) % 10 + (correct ? 0 : 1)) % 10]!
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y)).tap()
        return true
    }

    /// 要素が出ていれば、その位置を押す。押す直前に消えても失敗しない (ポップアップは区間の終わりで閉じるため)
    private func tapIfShown(_ element: XCUIElement) {
        guard let frame = try? element.snapshot().frame else { return }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
    }

    /// 表示中の問題に正答し続け、until の文が出たら止まる。回答した数を返す。
    @discardableResult
    private func answerUntil(_ until: String, timeout: TimeInterval) -> Int {
        let deadline = Date().addingTimeInterval(timeout)
        var answered = 0
        while Date() < deadline {
            if app.staticTexts[until].exists { return answered }
            if answerOnce() { answered += 1 }
        }
        XCTFail("時間内に表示されない: \(until)")
        return answered
    }

    func test1_QuickDevModeFullFlowWithPopups() {
        startQuickDevSession(id: "UITEST01")
        shot("04_handover")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "説明の音声を流す")).firstMatch.exists,
                      "説明の音声を流すので、音量の行を出す (single_decisions S52)")
        goThroughExplanation(shots: true)

        // 計算のみ (ゲームは出ない)
        shot("07_intro_focus")
        tapButton("開始")
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        shot("08_problem")
        XCTAssertGreaterThan(answerUntil("計算問題のパートは終わりです", timeout: 30), 3)
        XCTAssertFalse(closeButton.exists)
        shot("09_end_focus")
        tapButton("次へ")

        // ゲームのみ: 前半は積み上げ型、閉じるボタンはない
        waitFor("次は、この iPad でゲームをするパートです (3分)", timeout: 5)
        shot("10_intro_game_only")
        tapButton("開始")
        let stack = element("stack_area")
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        XCTAssertFalse(closeButton.exists, "ゲームのみの区間には閉じるボタンを出さない")
        let guide = element("game_guide")
        XCTAssertTrue(guide.waitForExistence(timeout: 2), "ゲームの始まりに操作のガイドを出す")
        Thread.sleep(forTimeInterval: 0.35)  // 手が下りて押し込んだところ
        shot("10b_game_only_stack_guide")
        stack.tap()
        XCTAssertTrue(waitGone(guide), "最初のタップでガイドが消える")
        for _ in 0..<3 {
            stack.tap()
        }
        shot("11_game_only_stack")
        let board = element("merge_board")
        XCTAssertTrue(board.waitForExistence(timeout: 10), "後半は 2048 型に切り替わる")
        XCTAssertTrue(guide.waitForExistence(timeout: 2), "切り替わったときにもガイドを出す")
        Thread.sleep(forTimeInterval: 0.6)  // 手が滑っている途中
        shot("11b_game_only_merge_guide")
        // XCUITest の swipeLeft() は、横向きの iPad では短い縦の動きとして届くことがあるので、位置でドラッグする
        dragAcross(board)
        XCTAssertTrue(waitGone(guide), "最初のスワイプでガイドが消える")
        dragAcross(board)
        shot("12_game_only_merge")
        waitFor("ゲームの時間は終わりです", timeout: 15)
        shot("13_end_game_only")
        tapButton("次へ")

        // 自由区間: ポップアップが出たら、1回目は遊んでから閉じ、それ以降はすぐ閉じる
        let instruction = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "これから20分間")).firstMatch
        XCTAssertTrue(instruction.waitForExistence(timeout: 5))
        shot("14_intro_free")
        tapButton("開始")
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        var popups = 0
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline, !app.staticTexts["計算問題の時間は終わりです"].exists {
            if closeButton.exists {
                popups += 1
                if popups == 1 {
                    shot("15_popup_stack")
                    Thread.sleep(forTimeInterval: 0.7)  // 出た直後の受け付けない時間を過ぎてから遊ぶ
                    shot("15b_popup_stack_guide")
                    tapIfShown(stack)
                    tapIfShown(stack)
                    shot("16_popup_after_play")
                } else if popups == 2 {
                    shot("16b_popup_merge_guide")
                    // 区間の終わりで閉じていても失敗しないよう、位置で操作する
                    dragAcross(board)
                    shot("17_popup_merge")
                }
                tapIfShown(closeButton)
                XCTAssertTrue(waitGone(closeButton), "× で閉じる")
                continue
            }
            answerOnce()
        }
        XCTAssertGreaterThanOrEqual(popups, 2, "超短縮の自由区間 (20秒) では、ポップアップが2回以上出る")
        waitFor("計算問題の時間は終わりです", timeout: 10)
        shot("18_end_free")
        tapButton("次へ")

        waitFor("大きく頭を振ってください", timeout: 5)
        tapButton("次へ")
        waitFor("最後に、2つの質問に答えてください", timeout: 5)
        app.buttons["少し感じた"].tap()
        app.buttons["楽しかった"].tap()
        shot("19_questions")
        tapButton("次へ")
        waitFor("ご協力ありがとうございました", timeout: 5)
        shot("20_debrief")
        tapButton("次へ")
        waitFor("これで実験は終わりです。\n実験者を呼んでください", timeout: 5)
        longPress("次へ")

        waitFor("実験者の入力", timeout: 5)
        waitFor("ゲームは楽しかったですか: 楽しかった", timeout: 5)
        app.textViews.firstMatch.tap()
        app.textViews.firstMatch.typeText("UIテスト")
        app.buttons["保存して終了"].tap()
        waitFor("保存済み・整合 OK", timeout: 10)
        shot("21_done")
        app.buttons["ホームへ"].tap()
        waitFor("DEV_UITEST01", timeout: 5)
    }

    func test3_SelfExperimentScoreScreen() {
        startQuickDevSession(id: "SELF01", selfCondition: "S (得点あり)")
        goThroughExplanation()
        tapButton("開始")
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        let panel = element("self_score_panel")
        XCTAssertTrue(panel.waitForExistence(timeout: 2), "S の計算の画面に得点の枠を出す")
        XCTAssertEqual(panel.label, "得点 0、正解 0、ベスト 0、連続 0")
        shot("40_self_problem")
        answerOnce()
        Thread.sleep(forTimeInterval: 0.15)
        shot("41_self_correct")
        for _ in 0..<4 { answerOnce() }
        Thread.sleep(forTimeInterval: 0.3)
        shot("42_self_milestone")
        XCTAssertTrue(panel.label.hasPrefix("得点 100、正解 5、"), "5問正解で 100 点、正解 5: \(panel.label)")
        Thread.sleep(forTimeInterval: 1.5)
        answerOnce(correct: false)
        Thread.sleep(forTimeInterval: 0.2)
        shot("42b_self_combo_break")
        XCTAssertTrue(panel.label.hasSuffix("連続 0"), "誤答で連続が 0 に戻る: \(panel.label)")
        answerUntil("計算問題のパートは終わりです", timeout: 30)
        tapButton("次へ")
        tapButton("開始")
        XCTAssertFalse(panel.exists, "ゲームのみの区間には出さない")
        waitFor("ゲームの時間は終わりです", timeout: 20)
        tapButton("次へ")
        tapButton("開始")
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        XCTAssertTrue(panel.waitForExistence(timeout: 2), "自由区間にも出す")
        XCTAssertTrue(panel.label.hasPrefix("得点 0、正解 0、"), "自由区間は 0 から: \(panel.label)")
        for _ in 0..<3 { answerOnce() }
        XCTAssertTrue(closeButton.waitForExistence(timeout: 15), "ポップアップが出ない")
        Thread.sleep(forTimeInterval: 0.5)
        shot("43_self_popup_backdrop")
    }

    /// 自己実験の P の回で、ゲームの演出 (single_decisions S69) を出しても、つみあげと 2048 が今までどおり遊べることを確かめる。
    /// 演出の見た目はスクリーンショット (50〜53) で見る
    func test5_SelfPGameEffects() {
        startQuickDevSession(id: "SELF02", selfCondition: "P (得点なし)")
        goThroughExplanation()
        tapButton("開始")
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        XCTAssertFalse(element("self_score_panel").exists, "P では得点を出さない")
        answerUntil("計算問題のパートは終わりです", timeout: 30)
        tapButton("次へ")
        tapButton("開始")
        let stack = element("stack_area")
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        stack.tap()  // 動き出す
        XCTAssertTrue(waitGone(element("game_guide")))
        for i in 0..<4 {
            Thread.sleep(forTimeInterval: 0.6)
            stack.tap()
            Thread.sleep(forTimeInterval: 0.12)
            shot("5\(min(i, 1))_p_stack_\(i)")
            if !stack.exists { break }
        }
        let board = element("merge_board")
        XCTAssertTrue(board.waitForExistence(timeout: 12), "後半は 2048 型に切り替わる")
        // 超短縮ではゲームのみの区間が 10 秒しかないので、数回だけ動かす (区間が終わると盤は消える)。
        // 横向きの iPad では、ドラッグの向きが画面の縦横と入れ替わって届くことがあるので、縦と横の両方で動かす。
        // 合体したときの演出 (S70) が写るよう、動かした直後に撮る
        for i in 0..<4 {
            guard board.exists else { break }
            if i % 2 == 0 {
                dragDown(board)
            } else {
                dragAcross(board)
            }
            Thread.sleep(forTimeInterval: 0.2)
            shot("52_p_merge_\(i)")
        }
        waitFor("ゲームの時間は終わりです", timeout: 15)
        shot("53_end_game_only")
    }

    /// 積み上げ型のブロックが、画面の上で実際に動いて描かれることを確かめる。iPadOS 27 で、記録の上ではゲームが進むのに
    /// 画面が止まって見える (TimelineView の中身が描き直されない) ことがあった (2026-12-17、single_decisions S67)
    func test4_StackBlockIsRedrawn() {
        startQuickDevSession(id: "UITEST04")
        goThroughExplanation()
        tapButton("開始")
        answerUntil("計算問題のパートは終わりです", timeout: 30)
        tapButton("次へ")
        tapButton("開始")
        let stack = element("stack_area")
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        stack.tap()  // 最初のタップでブロックが動き出す
        XCTAssertTrue(waitGone(element("game_guide")), "最初のタップでガイドが消える")
        Thread.sleep(forTimeInterval: 0.3)
        let first = XCUIScreen.main.screenshot().pngRepresentation
        Thread.sleep(forTimeInterval: 0.3)
        let second = XCUIScreen.main.screenshot().pngRepresentation
        shot("44_stack_moving")
        XCTAssertNotEqual(first, second, "積み上げ型のブロックが動いて描かれていない (画面が止まっている)")
    }

    /// 自己実験の P の 2048 の演出 (single_decisions S69、S70) の見本の動画を撮るための操作 (テストではない)。環境変数 P_MERGE_DEMO が
    /// あるときだけ動かす (xcodebuild に TEST_RUNNER_P_MERGE_DEMO=1 を付ける)。開発用モードの本番の長さで、計算のみ (3分) に答え、
    /// ゲームのみの区間の後半の 2048 (90秒) を下と右を中心に動かし続ける。録画は test9 と同じく DEMO_RECORD_START と
    /// DEMO_RECORD_STOP の間に Mac 側で撮る (シミュレータの録画には音が入らない)
    func test8_PMergeEffectsDemo() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["P_MERGE_DEMO"] != nil, "見本の動画を撮るときだけ動かす")
        app.launch()
        waitFor("実験2 1台版", timeout: 10)
        app.staticTexts["実験2 1台版"].press(forDuration: 3.5)
        waitFor("開発用モード: 被験者 ID に DEV_ が付きます", timeout: 5)
        tapButton("本番の長さ")
        app.buttons["新しいセッション"].tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("SELF06\n")
        app.buttons["P (得点なし)"].tap()
        app.buttons["右"].tap()
        app.buttons["記録開始"].tap()
        waitFor("参加者に渡す前に", timeout: 5)
        goThroughExplanation()
        tapButton("開始")
        answerUntil("計算問題のパートは終わりです", timeout: 220)
        tapButton("次へ")
        tapButton("開始")
        // 前半の積み上げ型 (90秒) は触らずに待つ
        let board = element("merge_board")
        XCTAssertTrue(board.waitForExistence(timeout: 100), "後半は 2048 型に切り替わる")
        print("DEMO_RECORD_START")
        Thread.sleep(forTimeInterval: 2)
        func drag(_ dx: CGFloat, _ dy: CGFloat) {
            guard let frame = try? board.snapshot().frame else { return }
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: frame.midX - dx, dy: frame.midY - dy))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: frame.midX + dx, dy: frame.midY + dy)))
        }
        // 下と右を交互に動かし、ときどき左を入れる (角に大きな数を寄せて、合体を続ける)
        let deadline = Date().addingTimeInterval(80)
        var i = 0
        while Date() < deadline, board.exists {
            switch i % 7 {
            case 6: drag(-80, 0)
            case let k where k % 2 == 0: drag(0, 80)
            default: drag(80, 0)
            }
            i += 1
            Thread.sleep(forTimeInterval: 0.35)
        }
        Thread.sleep(forTimeInterval: 1)
        print("DEMO_RECORD_STOP")
        Thread.sleep(forTimeInterval: 2)
    }

    /// 自己実験の S の演出の見本の動画を撮るための操作 (テストではない)。環境変数 SELF_DEMO があるときだけ動かす
    /// (xcodebuild に TEST_RUNNER_SELF_DEMO=1 を付ける)。1回目の S で計算のみに3問正解して閉じ、2回目の S の計算のみで、
    /// 正解、ベスト更新、5連続、誤答、10連続を順に見せる。録画は、ログに出る DEMO_RECORD_START と DEMO_RECORD_STOP の間に
    /// Mac 側で `xcrun simctl io <UDID> recordVideo` を動かして撮る
    func test9_SelfEffectsDemo() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SELF_DEMO"] != nil, "見本の動画を撮るときだけ動かす")
        func newSelfSession(_ id: String) {
            waitFor("実験2 1台版", timeout: 10)
            app.staticTexts["実験2 1台版"].press(forDuration: 3.5)
            waitFor("開発用モード: 被験者 ID に DEV_ が付きます", timeout: 5)
            tapButton("短縮 (20秒・20秒・60秒、ゲームは 8〜15秒ごと)")
            app.buttons["新しいセッション"].tap()
            let field = app.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(id + "\n")
            app.buttons["S (得点あり)"].tap()
            app.buttons["右"].tap()
            app.buttons["記録開始"].tap()
            waitFor("参加者に渡す前に", timeout: 5)
            goThroughExplanation()
        }
        // 1回目: 計算のみで3問正解 (30点) して閉じる。完了していない回もベストに入る
        app.launch()
        newSelfSession("SELF01")
        tapButton("開始")
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        for _ in 0..<3 {
            answerOnce()
            Thread.sleep(forTimeInterval: 0.4)
        }
        app.terminate()

        // 2回目: 始めのベストは 30点
        keyCenters = [:]
        app.launch()
        newSelfSession("SELF04")
        print("DEMO_RECORD_START")
        Thread.sleep(forTimeInterval: 3)
        tapButton("開始")
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        // 4問目でベスト (30点) を超え、5問目で5連続
        for _ in 0..<5 {
            answerOnce()
            Thread.sleep(forTimeInterval: 1.1)
        }
        Thread.sleep(forTimeInterval: 0.6)
        // 誤答で連続が切れる
        answerOnce(correct: false)
        Thread.sleep(forTimeInterval: 1.4)
        // 速めに10連続 (赤)
        for _ in 0..<10 {
            answerOnce()
            Thread.sleep(forTimeInterval: 0.15)
        }
        Thread.sleep(forTimeInterval: 2)
        print("DEMO_RECORD_STOP")
        Thread.sleep(forTimeInterval: 2)
    }

    func test2_CrashDuringPopupResumesOnComputeScreen() {
        startQuickDevSession(id: "UITEST02")
        goThroughExplanation()
        tapButton("開始")
        answerUntil("計算問題のパートは終わりです", timeout: 30)
        tapButton("次へ")
        tapButton("開始")
        waitFor("ゲームの時間は終わりです", timeout: 20)
        tapButton("次へ")
        tapButton("開始")
        XCTAssertTrue(closeButton.waitForExistence(timeout: 15), "ポップアップが出ない")

        // ポップアップの最中に落ちる
        app.terminate()
        app.launch()
        waitFor("実験2 1台版", timeout: 10)
        // 同じシミュレータに前のテストの未完了のセッションが残っていることがあるので、この ID の行の「再開」を押す
        let resume = app.cells.containing(.staticText, identifier: "DEV_UITEST02").buttons["再開"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        waitFor("実験者を呼んでください", timeout: 5)
        shot("30_resume_prompt")
        longPress("再開")
        let instruction = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "これから20分間")).firstMatch
        XCTAssertTrue(instruction.waitForExistence(timeout: 5), "自由区間の開始画面に戻る")
        tapButton("開始")
        XCTAssertTrue(problem.waitForExistence(timeout: 5), "再開したら計算の画面から始める")
        shot("31_resumed_problem")
    }
}
