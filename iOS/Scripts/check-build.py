#!/usr/bin/env python3
import hashlib
import plistlib
import re
from pathlib import Path
import sys

root = Path(__file__).resolve().parent.parent
products = Path(sys.argv[1])
app = products / "こえのたね.app"
extension = app / "PlugIns/VoiceSeedKeyboard.appex"
app_info = plistlib.loads((app / "Info.plist").read_bytes())
keyboard_info = plistlib.loads((extension / "Info.plist").read_bytes())
assert plistlib.loads((app / "Settings.bundle/Root.plist").read_bytes())["PreferenceSpecifiers"]
assert (app / app_info["CFBundleExecutable"]).is_file()
assert (extension / keyboard_info["CFBundleExecutable"]).is_file()
assert app_info["CFBundleShortVersionString"] == keyboard_info["CFBundleShortVersionString"] == "0.2.1"
assert app_info["CFBundleVersion"] == keyboard_info["CFBundleVersion"] == "55"
assert app_info["CFBundleDisplayName"] == keyboard_info["CFBundleDisplayName"] == "オトナの音声入力 こえのたね"
assert app_info["UIDeviceFamily"] == [1, 2]
assert keyboard_info["UIDeviceFamily"] == [1, 2]
assert set(app_info["UISupportedInterfaceOrientations~ipad"]) == {
    "UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown",
    "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"
}
assert keyboard_info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.keyboard-service"
assert keyboard_info["NSExtension"]["NSExtensionAttributes"]["RequestsOpenAccess"]
assert "audio" in app_info["UIBackgroundModes"]
assert app_info["ITSAppUsesNonExemptEncryption"] is False
for bundle in [app, extension]:
    privacy = plistlib.loads((bundle / "PrivacyInfo.xcprivacy").read_bytes())
    reasons = {item["NSPrivacyAccessedAPIType"]: item["NSPrivacyAccessedAPITypeReasons"] for item in privacy["NSPrivacyAccessedAPITypes"]}
    assert "35F9.1" in reasons["NSPrivacyAccessedAPICategorySystemBootTime"]
digest = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
icon = (root / "Assets.xcassets/AppIcon.appiconset/AppIcon.png").read_bytes()
assert icon[:8] == b"\x89PNG\r\n\x1a\n"
assert int.from_bytes(icon[16:20], "big") == 1024 and int.from_bytes(icon[20:24], "big") == 1024
assert icon[25] == 2, "App Store icon must be RGB without an alpha channel"
assert digest(root / "Assets.xcassets/BrandIcon.imageset/BrandIcon.png") == digest(root.parent / "Resources/AppIcon1024.png")
notices = (root / "THIRD_PARTY_NOTICES.txt").read_text()
for bundle in [app, extension]:
    assert (bundle / "THIRD_PARTY_NOTICES.txt").read_text() == notices, f"Stale notices in {bundle.name}"
# SHA-256 of the stripped Jinja 1.1.2 LICENSE at 31c4dd39, independent of the SwiftPM cache path.
jinja = re.search(r"^Jinja v1\.1\.2 \(MIT\)\n=+\nhttps://github\.com/johnmai-dev/Jinja/[^\n]+\n\n"
                  r"(MIT License\n.*?)(?=\n\n[^\n]+\n={10,}\n)", notices, re.MULTILINE | re.DOTALL)
assert jinja and hashlib.sha256(jinja[1].strip().encode()).hexdigest() == (
    "060a5e25e276462825dd61379bcc11fdc6d5d9430c3b34f7d89940e0dbe04210"
), "Jinja MIT license must match the upstream LICENSE"
tokenizer = extension / "AzooKeyKanaKanjiConverter_EfficientNGram.bundle/tokenizer"
assert "ku-nlp/gpt2-small-japanese-char" in (tokenizer / "README.md").read_text()
for credit in ["Language Media Processing Lab at Kyoto University", "https://huggingface.co/ku-nlp/gpt2-small-japanese-char",
               "https://creativecommons.org/licenses/by-sa/4.0/"]:
    assert credit in notices, credit
assert digest(extension / "zenz.gguf") == "00c64b3d318045a708d0cad5434faccab10f5481a49e6362864551fd0995fa58"
assert digest(extension / "Dictionary/cb/0.binary") == "135dfcafa491ef1cb15fa1ff5b62457c1656c3efe9a5cbdbcd12bbcd056c8c59"
assert (app / "Frameworks/llama.framework/llama").is_file()
assert not (app / "zenz.gguf").exists()
for credit in ["Miwa-Keita/zenz-v3.2-xsmall-gguf", "Copyright (c) 2023-2024 The ggml authors",
               "v3.1.3-beta.1 (2b30cca7)", "https://creativecommons.org/licenses/by-sa/4.0/"]:
    assert credit in notices, credit
for name in ["speech.cpp-MIT", "ggml-MIT", "Silero-VAD-MIT", "YaRN-MIT", "llamafile-sgemm-MIT", "CC BY 4.0"]:
    assert name in notices, name
for model, sha in {
    "parakeet-ja.gguf": "6ff90c5240f0778dfb44816916eb3c8e634645e120170d6ae43c0f50a11d79d0",
    "silero-vad.gguf": "2fc312514e5fc4fa4ffd02b25c76a4853fa4130e8fb9777d01502183b01238cb"
}.items():
    with (app / model).open("rb") as f:
        checksum = hashlib.sha256()
        for data in iter(lambda: f.read(1024 * 1024), b""):
            checksum.update(data)
        assert checksum.hexdigest() == sha
    assert not (extension / model).exists()
print("Speech model hashes, license notices and app-only resource placement: OK")
print("iPhone/iPad app, orientations, embedded keyboard, privacy metadata and opaque store icon: OK")
