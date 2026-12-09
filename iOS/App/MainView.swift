import SwiftUI
import UIKit

struct MainView: View {
    @EnvironmentObject private var model: DictationModel
    @AppStorage("completedInitialSetup") private var completedSetup = false
    var body: some View {
        Group {
            if model.showKeyboardReturn {
                KeyboardReturnView()
            } else {
                applicationTabs
            }
        }
        .alert("オトナの音声入力 こえのたね", isPresented: Binding(get: { !model.errorMessage.isEmpty }, set: { if !$0 { model.errorMessage = "" } })) {
            Button("閉じる") { model.errorMessage = "" }
        } message: { Text(model.errorMessage) }
    }
    private var applicationTabs: some View {
        TabView(selection: $model.selectedTab) {
            NavigationStack { DictationHome() }.tabItem { Label("入力", systemImage: "mic") }.tag(0)
            NavigationStack { DictionaryView() }.tabItem { Label("辞書", systemImage: "text.book.closed") }.tag(1)
            NavigationStack { HistoryView() }.tabItem { Label("履歴", systemImage: "clock") }.tag(2)
            NavigationStack { BenchmarkView() }.tabItem { Label("精度・速度", systemImage: "gauge.with.dots.needle.50percent") }.tag(3)
            NavigationStack { VoiceSeedSettings() }.tabItem { Label("設定", systemImage: "slider.horizontal.3") }.tag(4)
        }
        .onAppear { if !completedSetup { model.showSetup = true } }
        .fullScreenCover(isPresented: $model.showSetup) {
            SetupFlow { completedSetup = true; model.showSetup = false }
        }
    }
}

private struct DictationHome: View {
    @EnvironmentObject private var model: DictationModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    Image("BrandIcon").resizable().frame(width: 68, height: 68).clipShape(RoundedRectangle(cornerRadius: 16))
                    VStack(alignment: .leading, spacing: 5) {
                        Text("オトナの音声入力 こえのたね").font(.title2.bold())
                        Text("日本語・端末内で音声認識").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if !model.modelReady {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("日本語モデルを確認できません").font(.headline)
                            Text(model.missingModelText).font(.subheadline)
                            if model.state.settings.speechChoiceMode == .apple {
                                Button("日本語モデルを準備") { Task { await model.selectEngine(.apple) } }
                                    .disabled(!model.canChangeEngine)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        Text(model.state.phase.label).font(.headline)
                        if model.state.phase == .listening {
                            ProgressView(value: model.state.level).progressViewStyle(.linear)
                                .frame(width: 64).accessibilityLabel("マイク入力レベル")
                        }
                    }
                    Button {
                        switch model.state.phase {
                        case .inactive, .failed: Task { await model.activate() }
                        case .ready: model.startLocal()
                        case .listening: model.finish()
                        case .processing, .preparing: break
                        }
                    } label: {
                        Label(buttonTitle, systemImage: model.state.phase == .listening ? "stop.fill" : "mic.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 20)
                            .contentShape(Rectangle())
                    }.buttonStyle(.borderedProminent).disabled(!model.modelReady || [.preparing, .processing].contains(model.state.phase) || model.state.retainedDraft != nil)
                    .accessibilityIdentifier("dictation-main-button")
                    if model.state.sessionID != nil {
                        Button("マイクを終了") { model.disconnect() }.foregroundStyle(.secondary)
                    }
                    if let end = model.state.expiresAt { Text("マイク待機は \(end, style: .time) まで").font(.caption).foregroundStyle(.secondary) }
                }
                if !model.state.preview.isEmpty {
                    GroupBox("聞き取り中") { Text(model.state.preview).frame(maxWidth: .infinity, alignment: .leading) }
                } else if let draft = model.state.retainedDraft {
                    GroupBox("貼り付け前の文章") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(draft.text).textSelection(.enabled)
                            Text(UIDevice.current.userInterfaceIdiom == .pad ? "キーボードに戻って「修正する」か「貼り付ける」を選べます。" : "入力先のキーボード左上にある「…」から、保留した文を貼り付けられます。")
                                .font(.subheadline).foregroundStyle(.secondary)
                            HStack {
                                Button("コピーして再開", systemImage: "doc.on.doc") { model.copyRetainedDraft(draft.id) }
                                Spacer()
                                Button("破棄", role: .destructive) { model.discardRetainedDraft(draft.id) }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if let result = model.state.history.first {
                    GroupBox("直近の入力") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(result.text).textSelection(.enabled)
                            Button("コピー", systemImage: "doc.on.doc") { UIPasteboard.general.string = result.text }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("ほかのアプリで使う").font(.headline)
                    Text("① 本体でマイクを準備します。\n② LINEやメールの入力欄に戻ります。\n③ 🌐で「オトナの音声入力 こえのたね」に切り替え、マイクをタップ。\n④ 話し終わったら同じマイクをもう一度タップすると、文章が入ります。")
                        .font(.subheadline).lineSpacing(6)
                    Text("待機中も端末のマイク使用表示が出ます。「マイクを終了」か、最後の入力から待機時間が経つと止まります。話している途中では終了しません。話し始めが欠けないよう、直近の約1秒を端末のメモリに一時的に置きます。開始前の音声は文字にせず、ファイルにも残しません。")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("最初の設定・入力練習を開く") { model.showSetup = true }
                }
                if !model.state.message.isEmpty { Text(model.state.message).font(.footnote).foregroundStyle(.secondary) }
            }.padding(22)
        }.navigationTitle("入力")
    }
    private var buttonTitle: String {
        switch model.state.phase {
        case .inactive, .failed: model.microphonePreparationTitle
        case .ready: "この画面で音声入力"
        case .listening: "話し終えたらタップ"
        case .processing: "文章を確定中"
        case .preparing: "準備中…"
        }
    }
}

private struct HistoryView: View {
    @EnvironmentObject private var model: DictationModel
    var body: some View {
        List {
            Section {
                Toggle("直近5件をこの端末に保存", isOn: Binding(
                    get: { model.state.settings.saveHistory }, set: { value in model.updateSettings { $0.saveHistory = value } }))
            } footer: { Text("コピーし直せるように保存します。オフにしても既存の履歴は残ります。") }
            ForEach(model.state.history) { entry in
                VStack(alignment: .leading, spacing: 12) {
                    Text(entry.text).textSelection(.enabled)
                    HStack {
                        Text(entry.date, style: .time).foregroundStyle(.secondary)
                        Spacer()
                        Button("コピー", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text }
                    }.font(.caption)
                    Text("認識確定 \(Int(entry.metrics.finalizationMilliseconds)) ms  ·  整形 \(Int(entry.metrics.refinementMilliseconds)) ms")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let value = entry.metrics.insertionMilliseconds {
                        Text("話し終えた操作から入力操作まで \(Int(value)) ms").font(.caption2).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 8)
            }
            if !model.state.history.isEmpty {
                Button("この端末の入力履歴を削除", role: .destructive) { model.clearHistory() }
            }
        }.navigationTitle("入力履歴")
    }
}

private struct BenchmarkView: View {
    @EnvironmentObject private var model: DictationModel
    @State private var selected = BenchmarkPhrase.corpus[0].id
    var body: some View {
        List {
            Section {
                Picker("確認する文章", selection: $selected) {
                    ForEach(BenchmarkPhrase.corpus) { Text($0.label).tag($0.id) }
                }
                Text(phrase.text).font(.title3).textSelection(.enabled)
                if !model.state.isLive(at: Date()) {
                    Button(model.microphonePreparationTitle) { Task { await model.activate() } }.disabled(!model.modelReady)
                } else {
                    Button(model.state.phase == .listening ? "話し終えたらタップ" : "この文章を読む") {
                        if model.state.phase == .listening { model.finish() } else { model.startLocal(benchmark: phrase) }
                    }.disabled(![.ready, .listening].contains(model.state.phase))
                }
            } header: { Text("同じ文章で、精度と速さを確認") } footer: {
                Text("認識処理は通常の音声入力と共通です。この画面では認識精度と確定までの時間を測ります。他アプリへの入力時間は、キーボードで入力した履歴に表示します。")
            }
            ForEach(model.state.benchmarks) { result in
                VStack(alignment: .leading, spacing: 8) {
                    Text(result.reference).font(.caption).foregroundStyle(.secondary)
                    Text(result.finalText).textSelection(.enabled)
                    Text(String(format: "文字誤り率  認識 %.1f%% → 整形後 %.1f%%", result.rawCharacterErrorRate * 100, result.finalCharacterErrorRate * 100))
                        .font(.caption)
                    Text("認識確定 \(Int(result.metrics.finalizationMilliseconds)) ms・整形 \(Int(result.metrics.refinementMilliseconds)) ms")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !model.state.benchmarks.isEmpty {
                Section {
                    ShareLink(item: model.exportBenchmarkReport()) { Label("計測結果を共有", systemImage: "square.and.arrow.up") }
                    Button("計測結果を削除", role: .destructive) { model.clearBenchmarks() }
                } footer: { Text("共有するデータには、実際に話した認識結果が含まれます。共有する前に内容を確認してください。") }
            }
        }.navigationTitle("精度・速度")
    }
    private var phrase: BenchmarkPhrase { BenchmarkPhrase.corpus.first { $0.id == selected }! }
}

// Controls already include their touch area. Avoid adding the List's
// default vertical padding again. Long text can still grow with Dynamic Type.
private extension View {
    func phoneMenuRow(height: CGFloat = 48, leading: CGFloat = 18) -> some View {
        frame(minHeight: height)
            .listRowInsets(EdgeInsets(top: 0, leading: leading, bottom: 0, trailing: 18))
    }
}

private struct PhoneKeyboardSettings: View {
    @EnvironmentObject private var model: DictationModel
    private var settings: LocalSettings { model.state.settings }
    @State private var resetLearning = false
    @State private var clearHistory = false

    private func preference<Value>(_ key: WritableKeyPath<LocalSettings, Value>) -> Binding<Value> {
        Binding(get: { settings[keyPath: key] }, set: { value in
            model.updateKeyboardSettings { $0[keyPath: key] = value }
        })
    }

    var body: some View {
        Form {
            Section("日本語の配列") {
                Picker("配列", selection: preference(\.phoneJapaneseMode)) {
                    ForEach(PhoneFlickBarMode.japaneseModes, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }
            Section {
                NavigationLink { PhoneFlickBarSettings() } label: {
                    LabeledContent("キーボードとページ", value: "\(settings.phoneFlickBarModes.count)個")
                }
            } header: { Text("使うキーボードと順番") } footer: {
                Text("上のバーを上下にフリックしたときに表示するキーボードとページを選び、順番を変えられます。")
            }
            Section {
                Toggle("キーボードごとに位置を覚える", isOn: preference(\.phoneRememberPlacement))
            } footer: {
                Text("かなと数字を並べてから英字に切り替えても、かなに戻ると数字も一緒に表示されます。")
            }
            Section {
                Toggle("フリックのみ", isOn: preference(\.phoneFlickOnly))
                Toggle("日本語の空白を全角にする", isOn: preference(\.phoneWideSpace))
                Picker("テンキーの左上から2番目", selection: preference(\.phoneSecondKey)) {
                    Text("戻す（逆順）").tag(PhoneSecondKey.reverse)
                    Text("左に移動").tag(PhoneSecondKey.left)
                }
                Toggle("フリック先の文字をキーに表示", isOn: preference(\.phoneShowLegends))
                Toggle("キーを押したときの吹き出し", isOn: preference(\.phoneKeyPopups))
                Toggle("英字・ローマ字に数字の行を表示", isOn: preference(\.phoneNumberRow))
                Picker("「ABC」で開くキーボード", selection: preference(\.phoneABCDestination)) {
                    Text("自動").tag(PhoneABCDestination.automatic)
                    Text("英字（テンキー）").tag(PhoneABCDestination.latinPad)
                    Text("英字（QWERTY）").tag(PhoneABCDestination.abc)
                }
                Text("「自動」では、かなと数字のテンキーからは英字テンキー、ローマ字と50音からはQWERTYが開きます。")
                    .font(.footnote).foregroundStyle(.secondary)
                Toggle("予測候補", isOn: preference(\.phonePredictions))
                Toggle("英字の予測変換", isOn: preference(\.phoneEnglishPredictions))
                Toggle("AI変換", isOn: preference(\.phoneContextKanji))
                Text("かな入力中に、前後の文に合う漢字を端末内で優先します。登録した単語と学習した候補はそのまま優先します。")
                    .font(.footnote).foregroundStyle(.secondary)
                Toggle("変換の学習", isOn: preference(\.phoneLearning))
                Button("変換の学習をリセット", role: .destructive) { resetLearning = true }
                    .confirmationDialog("学習した候補の順番を消しますか？", isPresented: $resetLearning, titleVisibility: .visible) {
                        Button("学習をリセット", role: .destructive) {
                            model.updateKeyboardSettings { $0.phoneLearningReset &+= 1 }
                        }
                    } message: { Text("次にキーボードを開くと反映されます。単語辞書は残ります。") }
                Picker("フリックの感度", selection: preference(\.phoneFlickSensitivity)) {
                    ForEach(PhoneFlickSensitivity.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } header: { Text("入力") } footer: {
                Text("学習をオンにすると、選んだ候補を同じ読みで優先します。感度を高めにすると、短い動きでフリックできます。")
            }
            Section {
                Toggle("ペースト履歴を残す", isOn: preference(\.phonePasteHistory))
                Toggle("コピー履歴を残す", isOn: preference(\.phoneCopyHistory))
                Button("履歴を消去", role: .destructive) { clearHistory = true }
                    .confirmationDialog("ペーストとコピーの履歴を消しますか？", isPresented: $clearHistory, titleVisibility: .visible) {
                        Button("履歴を消去", role: .destructive) {
                            model.updateKeyboardSettings { $0.phoneHistoryReset &+= 1 }
                        }
                    }
            } header: { Text("ペースト履歴") } footer: {
                Text("キーボードのメモリに合計10件まで一時保存します。コピー履歴をオンにすると、他のアプリでコピーした文字も読み取ります。iOSから許可を求められることがあります。")
            }
            Section {
                NavigationLink { PhoneTemplateSettings() } label: {
                    LabeledContent("定型文", value: "\(settings.phoneTemplates.count)件")
                }
            }
        }
        .environment(\.defaultMinListRowHeight, 48)
        .navigationTitle("キーボードの設定")
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct PhoneTemplateSettings: View {
    @EnvironmentObject private var model: DictationModel
    @State private var edit: TemplateEdit?
    private var templates: [String] { model.state.settings.phoneTemplates }

    private struct TemplateEdit: Identifiable {
        let id = UUID()
        var index: Int?
        var text = ""
    }

    var body: some View {
        List {
            Section {
                ForEach(Array(templates.enumerated()), id: \.offset) { index, phrase in
                    Button {
                        edit = TemplateEdit(index: index, text: phrase)
                    } label: {
                        Text(phrase).font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .phoneMenuRow()
                }
                .onDelete { offsets in model.updateKeyboardSettings { $0.phoneTemplates.remove(atOffsets: offsets) } }
                .onMove { offsets, destination in
                    model.updateKeyboardSettings { $0.phoneTemplates.move(fromOffsets: offsets, toOffset: destination) }
                }
            } footer: {
                Text("文章をタップすると編集できます。キーボードの「定型文」ページでもこの順に表示します。")
            }
        }
        .navigationTitle("定型文")
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button("定型文を追加", systemImage: "plus") { edit = TemplateEdit() }.labelStyle(.iconOnly)
            }
        }
        .sheet(item: $edit) { item in
            PhoneTemplateEditor(text: item.text, adding: item.index == nil) { text in
                model.updateKeyboardSettings { settings in
                    if let index = item.index {
                        guard settings.phoneTemplates.indices.contains(index) else { return }
                        settings.phoneTemplates[index] = text
                    } else { settings.phoneTemplates.append(text) }
                }
            }
        }
    }
}

private struct PhoneTemplateEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var text: String
    let adding: Bool
    let save: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("よく使う文章", text: $text, axis: .vertical).lineLimit(3...12)
            }
            .navigationTitle(adding ? "定型文を追加" : "定型文を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save(text); dismiss() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct PhoneFlickBarSettings: View {
    @EnvironmentObject private var model: DictationModel
    private var modes: [PhoneFlickBarMode] { model.state.settings.phoneFlickBarModes }
    private var available: [PhoneFlickBarMode] { PhoneFlickBarMode.allCases.filter { !modes.contains($0) } }

    var body: some View {
        GeometryReader { viewport in
            // Keep the same row proportions across phone sizes. Leave room for
            // both section titles and the flick instructions on shorter screens.
            let compact = viewport.size.height < 680
            let screenHeight = viewport.size.height + viewport.safeAreaInsets.top + viewport.safeAreaInsets.bottom
            let height = min(54, max(38, (screenHeight * 0.057).rounded()))
            orderList(rowHeight: height, compact: compact)
        }
        .navigationTitle("使うキーボードと順番")
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func orderList(rowHeight: CGFloat, compact: Bool) -> some View {
        List {
            Section {
                ForEach(modes, id: \.self) { mode in
                    HStack(spacing: 8) {
                        Button {
                            model.setPhoneFlickBarModes(modes.filter { $0 != mode })
                        } label: {
                            Image(systemName: "minus.circle.fill").font(.title2)
                                .foregroundStyle(modes.count > 1 ? Color.red : Color.secondary)
                                .frame(width: 44, height: rowHeight).contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .disabled(modes.count == 1)
                        .accessibilityLabel("\(mode.title)をバーから外す")
                        Text(mode.title).font(.headline)
                    }
                    .phoneMenuRow(height: rowHeight, leading: 10)
                }
                .onMove { source, destination in
                    var order = modes
                    order.move(fromOffsets: source, toOffset: destination)
                    model.setPhoneFlickBarModes(order)
                }
            } header: { Text("使うもの（上から順に表示）") } footer: {
                Text(compact ? "上にフリックで次へ、下で前へ。" : "バーを上にフリックすると次へ、下にフリックすると前へ進みます。最後まで行くと最初に戻ります。")
            }

            if !available.isEmpty {
                Section("追加できるもの") {
                    ForEach(available, id: \.self) { mode in
                        Button { model.setPhoneFlickBarModes(modes + [mode]) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "plus.circle.fill").font(.title2).frame(width: 44)
                                Text(mode.title).font(.headline)
                            }
                            .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading).contentShape(Rectangle())
                        }
                        .accessibilityLabel("\(mode.title)をバーに追加")
                        .phoneMenuRow(height: rowHeight, leading: 10)
                    }
                }
            }
            Section {
                Button("最初の並びに戻す") {
                    model.setPhoneFlickBarModes(PhoneFlickBarMode.defaultOrder)
                }
                .accessibilityHint("使うキーボードとページを最初の7件に戻します")
                .phoneMenuRow(height: rowHeight)
            }
        }
        .environment(\.defaultMinListRowHeight, rowHeight)
        .listSectionSpacing(compact ? 0 : 12)
        .contentMargins(.top, 0, for: .scrollContent)
        .environment(\.editMode, .constant(.active))
    }
}

private struct AIConversionSwitch: View {
    @EnvironmentObject private var model: DictationModel
    var body: some View {
        let apple = model.state.settings.speechChoiceMode == .apple
        let unavailable = apple && !OnDeviceRefiner.available
        Toggle("AI変換", isOn: Binding(
            get: { model.state.settings.aiConversion },
            set: { enabled in model.updateKeyboardSettings { $0.aiConversion = enabled } }
        )).disabled(unavailable && !model.state.settings.aiConversion)
        Text(unavailable ? "この端末ではApple Intelligenceが利用できないため、音声入力の結果をそのまま使います。" :
                apple ? "音声入力のあと、Apple Intelligenceで句読点を整えます。処理に時間がかかることがあります。" :
                "音声入力のあと、こえのたねの端末内モデルで、話した言葉を変えずに句読点を補います。")
            .font(.footnote).foregroundStyle(.secondary)
    }
}

struct VoiceSeedSettings: View {
    @EnvironmentObject private var model: DictationModel
    var body: some View {
        Form {
            Section {
                Picker("音声認識", selection: Binding(
                    get: { model.state.settings.speechChoiceMode },
                    set: { choice in Task { await model.selectEngine(choice) } }
                )) {
                    ForEach(PhoneSpeechEngine.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .disabled(!model.canChangeEngine)
                if model.changingEngine { ProgressView("日本語モデルを準備中…") }
                else if !model.modelReady && model.state.settings.speechChoiceMode == .apple {
                    Button("Appleの日本語モデルを準備") { Task { await model.selectEngine(.apple) } }
                }
                Toggle("フィラー除去", isOn: binding(\.removeFillers))
                AIConversionSwitch()
                if UIDevice.current.userInterfaceIdiom == .phone {
                    Toggle("文末で間を空けたら自動改行", isOn: binding(\.phoneAutomaticParagraphs))
                        .disabled(model.state.phase == .listening || model.state.phase == .processing)
                    Text("オフのときは、話しながら「改行」を押したところでだけ行が変わります。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Picker("マイクの待機時間", selection: Binding(get: { model.state.settings.sessionMinutes }, set: { value in model.updateSettings { $0.sessionMinutes = value } })) {
                    Text("1分").tag(1); Text("5分").tag(5); Text("10分").tag(10)
                }
                if model.state.sessionID != nil { Button("マイクを終了") { model.disconnect() } }
            } header: { Text("音声入力") } footer: {
                Text("音声も文章も端末内で処理します。Apple標準を初めて使うときは、日本語モデルのダウンロードが必要な場合があります。")
            }
            Section("キーボード") {
                if UIDevice.current.userInterfaceIdiom == .phone {
                    NavigationLink("キーボードの設定") { PhoneKeyboardSettings() }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("キーを押したときの振動")
                        Picker("キーを押したときの振動", selection: Binding(
                            get: { model.state.settings.phoneHaptics }, set: { model.setPhoneHaptics($0) }
                        )) {
                            ForEach(PhoneHaptics.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Text("振動を使うには、触覚に対応したiPhoneでキーボードのフルアクセスを許可してください。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }
                Picker("変換候補と操作ボタンの文字", selection: Binding(get: { model.state.settings.reviewTextSize ?? .large }, set: { value in
                    model.updateSettings { $0.reviewTextSize = value }
                })) {
                    ForEach(ReviewTextSize.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            Section("最初の設定") {
                Button("設定と入力練習をやり直す") { model.showSetup = true }
                Button("端末の設定を開く") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                Text("キーボードのフルアクセスは、本体アプリとの共有に使います。入力した文字や音声をクラウドAIへ送るための設定ではありません。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("開発者・サポート") {
                Link("株式会社ブランズバンクシステムズ", destination: URL(string: "https://brands-bank.com/")!)
                Link("服部雅樹のX", destination: URL(string: "https://x.com/masakihattori")!)
                Link("AIの導入サポート及びビジネス相談はこちら", destination: URL(string: "https://line.me/R/ti/p/%40833ciyeu")!)
                Link("GitHubでソースコードを見る", destination: URL(string: "https://github.com/brandsmasaki-lang/voice-seed")!)
                Link("AIのたね、AIのまどはこちら", destination: URL(string: "https://ai-no-tane.com/lp/003-2/")!)
                Link("AIのたねシリーズ｜質問と活用相談", destination: URL(string: "https://line.me/ti/g2/ZN76A-QiLrufOzTLufF9DqKkteDhChw8j7uGrw?utm_source=invitation&utm_medium=link_copy&utm_campaign=default")!)
            }
            Section {
                Link("プライバシーポリシー", destination: URL(string: "https://github.com/brandsmasaki-lang/voice-seed/blob/main/PRIVACY-IOS.md")!)
                NavigationLink("データの扱い・権利表示") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Text("音声認識はspeech.cppとApple標準から選べます。AI変換には、それぞれこえのたねの句読点モデルとApple Intelligenceを使います。音声はファイルに保存せず、音声や文章を外部のサーバーへ送りません。")
                            Text("履歴5件、辞書、設定、計測結果はアプリとキーボードの共有領域に保存し、バックアップ対象から除外します。入力先の本文や、手入力した文字列を開発者へ送信する処理はありません。")
                            Text("かな漢字変換はAzooKeyKanaKanjiConverterの辞書変換を端末内で実行します。変換の学習をオンにすると、選んだ読みと候補の照合用ハッシュを端末内に保存します。")
                            if UIDevice.current.userInterfaceIdiom == .phone {
                                Text("定型文はこの端末で本体アプリとキーボードが共有します。貼り付け操作のほか、コピー履歴をオンにした場合はコピーが変わったときにもクリップボードを読み取ります。履歴は最大10件までメモリに一時保存します。ペースト履歴から個別に削除できます。")
                            }
                            Text("コピーした文章は端末のクリップボードに入ります。共有と外部リンクは、利用者が操作した場合だけ開きます。")
                            Text(licenses)
                                .font(.caption)
                        }.padding()
                    }.navigationTitle("データ・権利表示")
                }
                LabeledContent("バージョン", value: versionDescription)
            }
        }.navigationTitle("設定")
    }
    private func binding(_ key: WritableKeyPath<LocalSettings, Bool>) -> Binding<Bool> {
        Binding(get: { model.state.settings[keyPath: key] }, set: { value in model.updateSettings { $0[keyPath: key] = value } })
    }
    private var versionDescription: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(version)（ビルド\(build)）"
    }

    private var licenses: String {
        guard let url = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "権利表示はソースのiOS/THIRD_PARTY_NOTICES.txtをご確認ください。"
        }
        return text
    }
}

private struct KeyboardReturnView: View {
    @EnvironmentObject private var model: DictationModel
    @State private var swipe = false
    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 10) {
                Image("BrandIcon").resizable().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7))
                Text("オトナの音声入力 こえのたね").font(.headline)
                Spacer()
            }
            Spacer()
            if model.needsKeyboardMicrophoneSettings {
                Image(systemName: "mic.slash").font(.system(size: 44))
                Text("マイクの許可が必要です").font(.title2.bold())
                Text("「オトナの音声入力 こえのたね」の設定で「マイク」をオンにしてください。")
                Button("設定を開く") { Task { await model.openDeviceSettings() } }
                    .buttonStyle(.borderedProminent)
            } else if !model.modelReady {
                Image(systemName: "waveform").font(.system(size: 44))
                Text(model.missingModelText).font(.headline)
            } else if model.state.phase == .ready || model.state.phase == .listening {
                VStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.3)).frame(height: 30)
                            }
                        }
                    }
                    RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.3)).frame(width: 130, height: 30)
                    ZStack {
                        Capsule().fill(Color.primary).frame(width: 110, height: 5)
                        Circle().fill(Color.primary.opacity(0.25)).frame(width: 48, height: 48)
                            .overlay(Circle().stroke(Color.primary.opacity(0.4), lineWidth: 2))
                            .offset(x: swipe ? 85 : -85, y: 5)
                        Image(systemName: "hand.point.up.fill").font(.system(size: 46)).foregroundStyle(.tint)
                            .offset(x: swipe ? 85 : -85, y: 31)
                    }.frame(height: 90)
                }.padding(26).background(.quaternary, in: RoundedRectangle(cornerRadius: 28))
                    .accessibilityHidden(true)
                    .onAppear { withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { swipe = true } }
                Text("スワイプしてアプリに戻る").font(.title.bold()).multilineTextAlignment(.center)
                Text("画面下のバーを右にスワイプして、\n使っていたアプリへ戻ってください。")
                    .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Text(model.state.keyboardLaunch != nil || model.state.phase == .listening ? "戻ったら、そのまま話せます。" : "戻ったら、キーボードのマイクをタップしてください。")
                    .font(.headline).multilineTextAlignment(.center)
            } else if !model.errorMessage.isEmpty {
                Text(model.errorMessage).multilineTextAlignment(.center)
            } else {
                ProgressView().controlSize(.large)
                Text("マイクに接続しています…").font(.title2.bold())
            }
            Spacer()
            Button("音声入力をやめる") { model.disconnect() }.padding(.bottom, 40)
        }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground))
            .accessibilityIdentifier("keyboard-return-screen")
    }
}
