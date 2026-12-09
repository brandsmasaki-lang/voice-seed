import SwiftUI
import UIKit

struct SetupFlow: View {
    @EnvironmentObject private var model: DictationModel
    @State private var step = 0
    @State private var practiceText = ""
    @FocusState private var fieldFocused: Bool
    let complete: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Button { fieldFocused = false; step = max(0, step - 1) } label: { Image(systemName: "chevron.left").font(.title3) }
                    .disabled(step == 0).accessibilityLabel("前の手順")
                HStack(spacing: 5) {
                    ForEach(0..<3) { index in
                        GeometryReader { geometry in
                            Capsule().fill(Color.secondary.opacity(0.25))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Color.primary)
                                        .frame(width: geometry.size.width * min(1, max(0, (Double(step) + 1) / 2.67 - Double(index))))
                                }
                        }.frame(height: 3)
                    }
                }
                Button("スキップ") { fieldFocused = false; complete() }.font(.subheadline.weight(.semibold))
            }.padding(.horizontal, 22).padding(.vertical, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    content
                    if !model.errorMessage.isEmpty {
                        Text(model.errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 24)
            }.scrollDismissesKeyboard(.interactively)
        }
        .background(Color(uiColor: .systemBackground))
        .safeAreaInset(edge: .bottom) {
            Button { Task { await advance() } } label: {
                if model.state.phase == .preparing {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(18)
                        .contentShape(Rectangle())
                } else {
                    Text(buttonTitle).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 18)
                        .contentShape(Rectangle())
                }
            }.buttonStyle(.plain).foregroundStyle(Color(uiColor: .systemBackground)).background(Color.primary, in: RoundedRectangle(cornerRadius: 15))
                .disabled(model.state.phase == .preparing || ((4...6).contains(step) && practiceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .padding(.horizontal, 22).padding(.bottom, 12).background(.background)
                .accessibilityIdentifier("setup-continue")
        }
        .onChange(of: step) { _, _ in practiceText = ""; fieldFocused = (4...6).contains(step) }
        .accessibilityIdentifier("setup-flow")
    }

    @ViewBuilder private var content: some View {
        switch step {
        case 0:
            VStack(spacing: 24) {
                Image("BrandIcon").resizable().frame(width: 112, height: 112).clipShape(RoundedRectangle(cornerRadius: 27)).padding(.top, 40)
                Text("話したことばを、\nいつもの入力欄へ。").font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text("オトナの音声入力 こえのたね").font(.headline)
                Text("音声入力も、テンキーでの修正も。\nこの端末で、日本語を文字にします。")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Label(model.modelReady ? "日本語モデルを利用できます" : model.missingModelText, systemImage: model.modelReady ? "checkmark.circle.fill" : "exclamationmark.triangle")
                Text("音声認識に通信は必要ありません。音声や文章をクラウドAIへ送りません。").font(.footnote).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity)
        case 1:
            title("キーボードを追加", subtitle: "端末の設定で、こえのたねを使えるようにします。")
            VStack(alignment: .leading, spacing: 16) {
                setupStep(1, "下の「端末の設定を開く」をタップ")
                setupStep(2, "「キーボード」を開く")
                setupStep(3, "「オトナの音声入力 こえのたね」をオンにする")
                setupStep(4, "「フルアクセスを許可」をオンにして、こえのたねに戻る")
            }
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                Label("端末の設定を開く", systemImage: "gearshape")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.bordered)
            Text("「キーボード」が見つからないときは、端末の「設定」→「一般」→「キーボード」→「キーボード」→「新しいキーボードを追加」でこえのたねを選びます。追加したこえのたねをタップして、フルアクセスを許可してください。")
                .font(.subheadline).foregroundStyle(.secondary)
            Text("フルアクセスは、本体アプリとキーボードが端末内で連携するために使います。入力した文章や音声を開発者へ送信する機能はありません。")
                .font(.footnote).foregroundStyle(.secondary)
        case 2:
            VStack(spacing: 28) {
                Image(systemName: "mic.badge.plus").font(.system(size: 58)).padding(38)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
                Text("音声入力とマイク").font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text("音声入力では、話した内容をこの端末で文字にするためにマイクを使います。")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Text("待機中は端末のマイク使用表示が出ます。\n設定した時間で終了し、本体からいつでも止められます。")
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity).padding(.top, 70)
        case 3:
            if UIDevice.current.userInterfaceIdiom == .pad {
                title("キーボードを使いこなす", subtitle: "声で入力し、同じキーボードで修正できます。")
                guide("マイクをタップして話す", "中央のマイクで録音を始めます。話し終わったら同じマイクをもう一度タップすると、文章が入ります。手で打つときは上の「あ」か「EN」を選びます。", label: "タップして話す", symbol: "mic.fill")
                guide("前のかなに戻す", "「あ」を押しすぎて「う」になったら、丸い矢印をタップすると「い」に戻ります。", label: "前のかなに戻す", symbol: "arrow.counterclockwise")
                guide("貼り付ける前に見直す", "録音中に「…」から「録音を終えて見直す」を選びます。「修正する」で直したら「貼り付ける」を押します。", label: "その他の操作", symbol: "ellipsis.circle")
            } else {
                title("横棒を上下に払って切り替え", subtitle: "キーボード上部の横棒を指でサッと払います。どの配列でも、右上のマイクで話せます。")
                phoneKeyboardGuide
                guide("声で入力する", "右上の歯車の左にあるマイクをタップします。キーの代わりに話した文と「改行」が表示されます。話し終えたら同じマイクをタップすると、本文に入ります。", label: "音声入力", symbol: "mic.fill")
                guide("片手で打つ・数字を並べる", "横棒を右か左に払うと、その側にキーが寄ります。かなのときにもう一度同じ方向に払うと、空いた側に数字が並びます。横棒をタップすると中央に戻ります。", label: "横棒を左右に払う", symbol: "arrow.left.and.right")
                guide("前のかなに戻す", "「あ」を押しすぎて「う」になったら、左の丸い矢印で「い」に戻せます。「ま」の下の「゛゜小」で、濁点や小文字に切り替えます。", label: "前のかなに戻す", symbol: "arrow.counterclockwise")
            }
            guide("スペース長押しでカーソル移動", "押したまま左右に動かして、修正したい場所へ移動します。", label: "←　空白を長押し　→")
        case 4:
            if UIDevice.current.userInterfaceIdiom == .pad {
                title("何か話して、文を貼り付けましょう。", subtitle: "🌐で「オトナの音声入力 こえのたね」を選び、下の入力欄で試します。")
            } else {
                title("声でひと言、入れてみましょう", subtitle: "下の入力欄をタップし、🌐で「オトナの音声入力 こえのたね」を選びます。歯車の左のマイクを押して話し、もう一度押します。")
            }
            prompt("みなさん、こんにちは。")
            practice(title: "入力してみよう")
        case 5:
            title("メールを声で書いてみよう", subtitle: UIDevice.current.userInterfaceIdiom == .pad ? "宛名や日時も、そのまま話せます。" : "文の途中で行を変えたいときは、話しながら「改行」を押します。")
            prompt("佐藤さん、金曜日の16時に打ち合わせできますか。ご都合を教えてください。")
            practice(title: "メール")
        case 6:
            title("思いついたことを、すぐ文字に。", subtitle: UIDevice.current.userInterfaceIdiom == .pad ? "貼り付ける前に直すときは「修正する」を押し、プレビューで語をタップします。" : "「空白」を長押しして指を左右に動かすと、貼り付けた文章の直したい位置にカーソルを移せます。")
            prompt("今週末は、まず郵便局で荷物を受け取る。次に、19時に友人へ電話する。")
            practice(title: "メモ")
        default:
            VStack(spacing: 26) {
                Image("BrandIcon").resizable().frame(width: 100, height: 100).clipShape(RoundedRectangle(cornerRadius: 24))
                Text("準備できました。").font(.largeTitle.bold())
                Text("LINEやメールでも、このキーボードを使えます。").multilineTextAlignment(.center).foregroundStyle(.secondary)
                Text(UIDevice.current.userInterfaceIdiom == .pad ? "マイクの待機が終了したら、キーボードの「マイクを準備」から再開できます。" : "マイクの待機が終了したら、右上のマイクをタップして本体アプリを開き、元の入力欄に戻ってください。")
                    .font(.footnote).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity).padding(.top, 70)
        }
    }
    private func setupStep(_ number: Int, _ instruction: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(String(number)).font(.headline.monospacedDigit())
                .frame(minWidth: 32, minHeight: 32).background(.quaternary, in: Circle())
            Text(instruction).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("手順\(number)。\(instruction)")
    }

    // The illustration is static. Practice takes place in the real text field on the next screen.
    private var phoneKeyboardGuide: some View {
        VStack(spacing: 10) {
            Text("かなからの切り替え（初期設定）").font(.subheadline).foregroundStyle(.secondary)
            Label("上に払うと英字", systemImage: "arrow.up").font(.headline)
            HStack(spacing: 6) {
                Spacer()
                Image(systemName: "mic.fill")
                    .font(.title2).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color(red: 0.1, green: 0.39, blue: 0.27), in: Circle())
                Image(systemName: "gearshape").font(.title2).frame(width: 32)
            }
            .overlay {
                Capsule().fill(Color.primary).frame(width: 58, height: 6)
            }
            Label("下に払うと数字テンキー", systemImage: "arrow.down").font(.headline)
            HStack(spacing: 5) {
                ForEach(["あ", "か", "さ"], id: \.self) { kana in
                    Text(kana).font(.title2.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 7))
                }
            }
            Text("初期設定では、かなの「ABC」を押すと英字テンキーが開きます。バーで切り替える順番は、本体の「設定」→「キーボードの設定」→「キーボードとページ」で変えられます。")
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14).frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("初期設定では、かなから横棒を上に払うと英字、下に払うと数字テンキーです。かなのABCキーを押すと英字テンキーが開きます。右上には左からマイク、歯車が並びます。バーの順番は、本体の設定、キーボードの設定、キーボードとページの順に開いて変更できます。")
    }

    private var buttonTitle: String {
        return step >= 7 ? "入力をはじめる" : "続ける"
    }
    private func advance() async {
        if step == 2 && model.state.sessionID == nil {
            await model.activate()
            if model.state.phase != .ready { return }
        }
        if step >= 7 { complete() } else { fieldFocused = false; step += 1 }
    }
    private func title(_ text: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text).font(.system(size: 27, weight: .bold))
            Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        }
    }
    private func prompt(_ text: String) -> some View {
        Label(text, systemImage: "person.wave.2").font(.subheadline)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
    private func practice(title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: title == "メール" ? "envelope" : "note.text").font(.headline)
            Divider()
            TextEditor(text: $practiceText).font(.system(size: 20)).scrollContentBackground(.hidden)
                .frame(minHeight: 170).focused($fieldFocused).accessibilityIdentifier("setup-practice")
        }.padding(16).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
    private func guide(_ title: String, _ text: String, label: String, symbol: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
            Group {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 24, weight: .semibold)).accessibilityLabel(label)
                } else {
                    Text(label).font(.system(size: 14, weight: .semibold))
                }
            }
                .padding(.vertical, 16).frame(maxWidth: .infinity)
                .background(Color(uiColor: .systemGray4), in: RoundedRectangle(cornerRadius: 12))
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
