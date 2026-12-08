#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${VOICE_SEED_BUILD_DIR:-dist}/こえのたね.app"
codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
stage=$(mktemp -d "$PWD/.build/dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/こえのたね.app"
ln -s /Applications "$stage/アプリケーション"
cat > "$stage/はじめに.txt" <<'EOF'
こえのたね　MacのGitHub版

すでに「こえのたね」が入っている方へ
・GitHub版は「アプリについて」の「更新する」か「更新を確認」から更新できます。
・App Store版は上書きせず、App Storeから更新してください。
・どちらか分からない場合や「置き換える」と表示された場合は、コピーを中止してください。

初めてインストールする方へ
1. 「こえのたね」を隣の「アプリケーション」へドラッグします。
2. コピーが終わったら「アプリケーション」の「こえのたね」を開きます。
3. 「入力」画面の案内に沿って、マイクと自動貼り付けを許可します。
4. メモの本文をクリックし、Fnを押したまま話してから離します。

「設定 → 音声認識」で選べます
・こえのたね日本語（初期設定）　モデルが入っているので、初回からオフラインで使えます。
・Apple標準　従来の音声認識です。辞書の認識ヒントを使う方はこちらを選んでください。
辞書の表記置換はどちらでも使えます。

初回の設定と困ったときの手順
https://github.com/brandsmasaki-lang/voice-seed/blob/main/docs/INSTALL.md

ソースコードはMITライセンス、同梱の日本語モデルはCC BY 4.0です。
詳細は「アプリについて」の「ライセンス・クレジット」で確認できます。
開発・配布：株式会社ブランズバンクシステムズ
EOF
hdiutil create -ov -fs HFS+ -volname 'こえのたね' -srcfolder "$stage" -format UDZO "dist/voice-seed-${version}-macos-arm64.dmg"
cp "dist/voice-seed-${version}-macos-arm64.dmg" dist/voice-seed-macos-arm64.dmg
(
    cd dist
    shasum -a 256 "voice-seed-${version}-macos-arm64.zip" voice-seed-macos-arm64.zip \
        "voice-seed-${version}-macos-arm64.dmg" voice-seed-macos-arm64.dmg \
        "voice-seed-${version}-source.zip" > "voice-seed-${version}-SHA256SUMS.txt"
)
