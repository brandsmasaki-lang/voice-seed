# オトナの音声入力 こえのたね（iPhone・iPad）

iOS・iPadOS 26以降に対応した本体アプリと日本語キーボードのソースです。この版は0.2.1（ビルド55）です。

## 使い始める

本体アプリの初期設定から端末の設定を開き、「キーボード」で「オトナの音声入力 こえのたね」と「フルアクセスを許可」をオンにします。本体アプリに戻ってマイクを許可し、入力先のアプリで地球儀を長押しして「こえのたね」を選びます。キーボードから本体アプリが開いた場合は、画面の案内に従って元の入力先に戻ります。

iPhoneでは、キーボード右上の横長のマイクを一度押して話します。音量に合わせてメーターが動きます。同じボタンをもう一度押すと、話した文が入力欄に入ります。プレビューと候補欄の高さは一定で、長い文は欄の中でスクロールできます。録音中も「改行」を押せます。確定を待つ間に入力先を変えた場合は、左上の「…」から保留した文を呼び出せます。

- 上部中央のバーを上にフリックすると次の配列、下にフリックすると前の配列に切り替わります。本体の「設定」→「キーボードの設定」→「キーボードとページ」で順番を選べます。
- かな入力中にバーを左右に払うと片手用に寄ります。同じ方向にもう一度払うと、空いた側に数字テンキーが並びます。英字に切り替えてからかなに戻ると、この配置で入力を続けられます。
- 「フリックのみ」がオフのときは、かなの右下にある句読点キーを2回押すと「。」が入ります。削除キーを左に払うと、同じ行のカーソル直前の文字を最大10文字消せます。
- iPadでは音声画面の中央のマイクで開始・終了します。プレビューを下にスワイプするか「閉」を押すとキーボードをしまえます。

## 端末内の認識と変換

音声認識の初期設定はspeech.cpp v0.14.0です。本体アプリに日本語音声認識モデルのParakeet TDT-CTC 0.6B JAと発話検出用のSilero VADを同梱します。「設定」→「音声認識」でApple標準の端末内モデルも選べます。録音した音声はメモリ上で処理します。音声入力の「AI変換」をオンにすると、speech.cppは同梱の句読点モデルを、Apple標準は対応端末のApple Intelligenceを使います。

手入力のかな漢字変換にはAzooKeyKanaKanjiConverterとazooKey辞書を使います。iPhoneのキーボード設定で「AI変換」をオンにすると、zenzが文脈に応じて候補を並べ替えます。「変換の学習」とコピー履歴の保存は初期設定でオフです。各ライブラリ、モデル、辞書の出典と利用条件は[第三者ライセンス](THIRD_PARTY_NOTICES.txt)に記載しています。

## ソースからビルドする

AppleシリコンのMacにXcode 26以降とiOS SDKを用意し、リポジトリ直下で次を実行します。初回はインターネット接続が必要です。準備スクリプトは固定した版の依存物を取得し、ハッシュを照合します。音声モデルは約631 MiBです。

~~~sh
python3 iOS/Scripts/generate-project.py --check
bash iOS/Scripts/build-speech-ios.sh iphonesimulator
bash iOS/Scripts/prepare-speech-models.sh
bash iOS/Scripts/prepare-azoo-dictionary.sh
bash iOS/Scripts/prepare-zenz-model.sh
bash iOS/Scripts/prepare-zenz-runtime.sh
xcodebuild -project iOS/VoiceSeed.xcodeproj -scheme VoiceSeed-iOS \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -disableAutomaticPackageResolution -derivedDataPath iOS/.build/DerivedData ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
python3 iOS/Scripts/check-build.py iOS/.build/DerivedData/Build/Products/Debug-iphonesimulator
~~~

実機用には `bash iOS/Scripts/build-speech-ios.sh iphoneos` も実行します。Xcodeで `iOS/VoiceSeed.xcodeproj` を開き、自分の開発チーム、Bundle ID、本体とキーボードで共有するApp Groupを指定して、接続した端末で `VoiceSeed-iOS` を実行します。署名用の値はリポジトリ直下の `.ios-signing.local.xcconfig` で上書きできます。設定名は [Project.xcconfig](Config/Project.xcconfig) を参照してください。

## テスト

~~~sh
bash iOS/Scripts/test-core.sh
swift test --package-path iOS --force-resolved-versions
~~~

共有処理のテストでは辞書、句読点、音声バッファ、キーボードとの連携を検証します。実際のマイクで確認するときは、入力先でマイクを押した直後から話し、録音を止めたあとに最初の言葉から一度だけ入ることを確認します。
