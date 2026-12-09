#!/usr/bin/env python3
"""Learn a small backoff boundary classifier from synthetic Japanese alone.

No downloads, audio, platform dictionaries or personal examples. Run from any cwd
with Python 3.9+. --check verifies that the Swift table matches this corpus.
"""
import argparse
from collections import Counter, defaultdict
from itertools import product
from pathlib import Path

SWIFT = Path(__file__).resolve().parents[1] / "Core/LocalPunctuationModel.swift"
START = "    // BEGIN TRAINED WEIGHTS\n"
END = "    // END TRAINED WEIGHTS"
# The two right contexts are deliberately asymmetric. Only the final boundary
# may learn a period. Internal punctuation has a much higher cost if mistaken.
LIMIT = 6
MIN_EXAMPLES = 12


def corpus():
    objects = "写真 原稿 日程 価格 旅程 発注書 画面 返信 記録 下書き 座席 案内 図面 期限".split()
    verbs = "確認 整理 共有 保存 修正 登録 更新 予約 印刷 送信".split()
    leads = "まず 次に それから それでは ちなみに ただし そのため たとえば 例えば もしよければ よろしければ 念のため できれば 一方で ところで 最後に つまり そこで 実は".split()
    subjects = "申請 資料 会場 荷物 配送 名前 内容 結果 場所 予算".split()
    for i, (obj, verb) in enumerate(product(objects, verbs)):
        action = obj + "を" + verb
        for ending in ("します", "しますね", "しますよ", "しました", "しています", "しません", "してください", "しましょう",
                       "したいです", "してほしいです", "できませんでした", "しておきます", "してみます"):
            yield action + ending + "。"
        for tail in ("しますか", "しますよねと聞く", "しますがまだ", "しますので", "しますから",
                     "しましたら", "しましたか", "したところ", "している人", "しませんか", "してくださいねと書く"):
            yield action + tail
        for lead in leads:
            yield lead + "、" + action + "してください。"
        for clause in ("していますので", "してから", "したので", "するので", "しているので", "しましたので", "できたら", "したあとで", "するときは", "したのですが", "しましたが"):
            yield action + clause + "、" + objects[(i + 1) % len(objects)] + "を見直します。"
        for subject in subjects:
            yield subject + "については、" + action + "しました。"
        # Hard negatives prevent a bare particle, inflected verb or the last
        # two kana of an unrelated word from being enough evidence.
        for prefix in ("先に", "この", "相手が", "それではない", "今度は", "近くに", "向こうで", "上に",
                       "名前が", "雨の日でも", "とりあえず", "前の", "よりもますます", "目次に", "見ずに", "惜しまず"):
            yield prefix + action + "する"
    for adjective, obj in product("遅い 暗い 新しい 近い 遠い 明るい 広い 大きい 小さい 難しい".split(), objects):
        yield "作業場が" + adjective + "ので、" + obj + "を調べます。"
        yield "作業場が" + adjective + "のではないか"
        yield "次に使うものです"
        yield "なお美さんの" + obj
    for subject, obj in product(subjects, objects):
        for suffix in ("についてはまだ", "を置いては", "これから", "これでは", "の先が尽きたら", "の街なみに", "に加えてたとえば", "を消すよ",
                       "を消したね", "だとださい", "をたしかめに", "のきまり", "のたね", "のつづきは", "から", "ここで", "そこでは", "の見出し",
                       "を見ては", "でもなお", "をまとめたが", "のことで", "を楽しみに", "のため", "のところで",
                       "といえば", "を比べれば", "ができたらすぐ", "のすがた", "のすね", "のさい", "のせん",
                       "のおしょう", "のよう", "のしょう", "の様子", "のたら", "をごらんになったらすぐ"):
            yield subject + suffix + obj
            yield subject + obj + suffix
    for subject, prop in product(subjects, "準備中 完了 未定 大丈夫 順調 検討中 確定 問題なし おすすめ 予定どおり".split()):
        for ending in ("です", "でした", "ですよ", "ですね", "ではありません", "でしたね"):
            yield subject + "は" + prop + ending + "。"
        for ending in ("ですか", "ですが", "ですから", "でしたら", "でしたか", "ではないか", "ですねと書いた"):
            yield subject + "は" + prop + ending
        for link in ("ですので", "ですが", "なので", "でしたら", "であれば", "だったので"):
            yield subject + "は" + prop + link + "、次の準備をお願いします。"
        for tail in ("した", "あした", "やさい", "にした", "とした", "していた", "でしたし", "でも", "という"):
            yield subject + "は" + prop + tail


def train():
    counts = defaultdict(Counter)
    examples = sorted(set(corpus()))
    for sentence in examples:
        plain = sentence.replace("、", "").replace("。", "")
        marks = {}
        n = 0
        for char in sentence:
            if char in "、。":
                marks[n] = char
            else:
                n += 1
        for i in range(1, len(plain) + 1):
            if not "ぁ" <= plain[i-1] <= "ゖ":
                continue
            end = i == len(plain)
            if not end and not ("一" <= plain[i] <= "鿿" or "ァ" <= plain[i] <= "ヺ"):
                continue
            left = plain[:i]
            for size in range(2 if end else 3, min(i, LIMIT) + 1):
                if not end and i == size:
                    break
                gram = left[-size:]
                # No learned content nouns. Phrasal openers that include kanji
                # may be learned only at the start of a sentence.
                if not all("ぁ" <= c <= "ゖ" for c in gram):
                    break
                counts[(end, gram)][marks.get(i)] += 1
            if not end and i <= LIMIT:
                counts[(end, "^" + left)][marks.get(i)] += 1

    weights = {}
    for (end, gram), labels in sorted(counts.items(), key=lambda x: (len(x[0][1]), x[0])):
        label = "。" if end else "、"
        total = sum(labels.values())
        # Posterior predictive probability with a uniform Beta(1, 1) prior.
        score = round(1000 * (labels[label] + 1) / (total + 2))
        if labels[label] < MIN_EXAMPLES or score < 965:
            continue
        if any((end, gram[k:]) in weights for k in range(1, len(gram)-1)):
            continue
        weights[(end, gram)] = score
    lines = [f"    // {len(examples)} unique synthetic sentences. Scores are posterior probabilities × 1000."]
    for end, name in [(False, "comma"), (True, "period")]:
        lines.append(f"    private static let {name}: [String: Int] = [")
        for (is_end, gram), score in sorted(weights.items()):
            if is_end == end:
                lines.append(f'        "{gram}": {score},')
        lines.append("    ]")
    return "\n".join(lines) + "\n"


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--check", action="store_true")
    check = args.parse_args().check
    current = SWIFT.read_text(encoding="utf-8")
    before, rest = current.split(START)
    _, after = rest.split(END)
    generated = before + START + train() + END + after
    if check and current != generated:
        raise SystemExit("Retrain with iOS/Scripts/train-punctuation.py")
    if not check:
        SWIFT.write_text(generated, encoding="utf-8")


if __name__ == "__main__":
    main()
