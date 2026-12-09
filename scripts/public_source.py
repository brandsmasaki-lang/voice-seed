"""Explicit public-source inventory. Never read preferences, recordings or Git history."""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOP_LEVEL = (
    ".gitignore", "README.md", "LICENSE", "PRIVACY.md", "PRIVACY-IOS.md", "PRIVACY-APPSTORE.md", "THIRD_PARTY_NOTICES.md",
    "CONTRIBUTING.md", "SECURITY.md", "CHANGELOG.md", "起動.command",
)
RESOURCES = (
    "Info.plist", "PublicAppInfo.json", "SparkleLicense.txt", "Release.entitlements", "AppIcon.icns", "AppIcon1024.png",
)
FIXTURES = ("Tests/Fixtures/aqua-example.json", "Tests/Fixtures/atok-example.txt")
IOS_FIXED = (
    "iOS/Keyboard/KeyboardDocumentAccess.m", "iOS/Keyboard/KeyboardDocumentAccess.h",
    "iOS/Keyboard/VoiceSeedKeyboard-Bridging-Header.h", "iOS/Tests/KeyboardDocumentAccessTests.m",
    "iOS/Keyboard/VSZenzRanker.h", "iOS/Keyboard/VSZenzRanker.m",
    "iOS/Settings.bundle/Root.plist",
    "iOS/VoiceSeed.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved",
    "iOS/Package.swift", "iOS/Package.resolved", "iOS/README.md", "iOS/THIRD_PARTY_NOTICES.txt",
    "iOS/VoiceSeed.xcodeproj/project.pbxproj",
    "iOS/VoiceSeed.xcodeproj/xcshareddata/xcschemes/VoiceSeed-iOS.xcscheme",
    "iOS/Assets.xcassets/Contents.json",
    "iOS/Assets.xcassets/AppIcon.appiconset/Contents.json",
    "iOS/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
    "iOS/Assets.xcassets/BrandIcon.imageset/Contents.json",
    "iOS/Assets.xcassets/BrandIcon.imageset/BrandIcon.png",
)
MAC_STORE_FIXED = (
    "macOS/README.md",
    "macOS/VoiceSeedStore.xcodeproj/project.pbxproj",
    "macOS/VoiceSeedStore.xcodeproj/xcshareddata/xcschemes/VoiceSeed-Mac-AppStore.xcscheme",
    "macOS/PRIVACY.md",
)


def public_files(root=ROOT):
    paths = [root / name for name in TOP_LEVEL]
    paths += [root / "Resources" / name for name in RESOURCES]
    paths += [root / name for name in FIXTURES]
    paths += [root / name for name in IOS_FIXED]
    paths += [root / name for name in MAC_STORE_FIXED]
    patterns = {
        "Sources": ("*.swift",), "Tests": ("*.swift", "*.py"),
        "scripts": ("*.sh", "*.py", "*.swift"), "docs": ("*.md",),
        ".github/workflows": ("*.yml",), ".github/ISSUE_TEMPLATE": ("*.yml", "*.md"),
        "iOS/Core": ("*.swift",), "iOS/CoreTests": ("*.swift",),
        "iOS/App": ("*.swift",), "iOS/Keyboard": ("*.swift",), "iOS/Shared": ("*.swift",),
        "iOS/Tests": ("*.swift",), "iOS/Scripts": ("*.py", "*.sh"),
        "iOS/Config": ("*.plist", "*.xcconfig", "*.xcprivacy", "*.entitlements"),
        "macOS/Scripts": ("*.py", "*.sh"),
        "macOS/Config": ("*.plist", "*.xcprivacy", "*.entitlements"),
    }
    for directory, globs in patterns.items():
        for glob in globs:
            paths.extend((root / directory).glob(glob))
    # Resolve neither symlinks nor outside paths: an archive must contain only reviewed source files.
    for path in paths:
        if any(part.is_symlink() for part in (path, *path.parents) if part != root.parent):
            raise ValueError(f"Symlinks are not allowed in public source: {path.name}")
        if not path.is_file():
            raise ValueError(f"Missing public source file: {path.relative_to(root)}")
    return sorted(set(paths), key=lambda p: p.relative_to(root).as_posix())
