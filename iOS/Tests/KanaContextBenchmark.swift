import Foundation

@main struct KanaContextBenchmark {
    @MainActor static func main() {
        let pairs = [
            ("衣類を", "せんたく", "洗濯"), ("項目を", "せんたく", "選択"),
            ("汚れたシャツを", "せんたく", "洗濯"), ("複数の候補から一つを", "せんたく", "選択"),
            ("汚れた衣類を", "せんたく", "洗濯"), ("メニューから項目を", "せんたく", "選択"),
            ("新聞社の", "きしゃ", "記者"), ("蒸気を上げて走る", "きしゃ", "汽車"),
            ("会議の配布", "しりょう", "資料"), ("家畜に与える", "しりょう", "飼料"),
            ("川に架かる", "はし", "橋"), ("ご飯を食べるための", "はし", "箸"),
            ("明日の", "よてい", "予定"), ("これはとても", "たいせつ", "大切")
        ]
        let converter = JapaneseComposer()
        converter.configurePhone(predictions: true, learning: false, reset: 0, allowed: true)
        func now() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }
        #if RANKING
        let start = now()
        guard let ranker = VSZenzRanker(modelPath: CommandLine.arguments[1]) else { fatalError("model") }
        print("BENCH load", now() - start)
        #endif
        var d = [Double](), a = [Double](), hits = 0, invoke = 0
        for pass in 0..<4 {
            for (left, reading, expected) in pairs {
                converter.clear()
                let t = now()
                converter.append(reading)
                let first = converter.candidates.first ?? ""
                let elapsed = now() - t
                let aiStart = now()
                #if RANKING
                if let q = KanaContext(reading: reading, before: left, after: "", words: converter.contextWords) {
                    if let word = ranker.preferred(forPrompt: q.prompt, candidates: q.words) {
                        _ = converter.promote(word, for: q)
                    }
                    if pass > 0 { a.append(now() - aiStart) }
                    if pass == 0 { invoke += 1 }
                }
                #endif
                if pass > 0 { d.append(elapsed) }
                let chosen = converter.candidates.first ?? ""
                if pass == 0 {
                    print("BENCH case", left, reading, expected, first, chosen, chosen == expected ? "OK" : "miss")
                    if chosen == expected { hits += 1 }
                }
            }
        }
        print("BENCH result", hits, pairs.count, "requests", invoke, "dictionary_ms", d.sorted()[d.count/2],
              "rank_ms", a.isEmpty ? 0 : a.sorted()[a.count/2])
        #if RANKING
        converter.clear()
        for key in "せんたく" { converter.append(String(key)) }
        let query = KanaContext(reading: converter.reading, before: "汚れたシャツを", after: "", words: converter.contextWords)!
        precondition(ranker.preferred(forPrompt: query.prompt, candidates: query.words) == "洗濯")
        precondition(converter.promote("洗濯", for: query))
        precondition(converter.candidates.contains("せんたく"))
        converter.delete()
        precondition(!converter.promote("洗濯", for: query))
        converter.clear()
        converter.appDictionary = [.init(heard: "せんたく", written: "登録した表記")]
        converter.append("せんたく")
        precondition(converter.contextWords.isEmpty && converter.candidates.first == "登録した表記")
        print("BENCH protected personal choice and literal reading, rejected stale result")
        #endif
    }
}
