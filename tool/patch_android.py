from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent


def patch_gradle_file(gradle_path: Path) -> None:
    if not gradle_path.exists():
        return

    content = gradle_path.read_text(encoding="utf-8")

    # رفع compileSdk إلى 36
    content = re.sub(
        r"\bcompileSdk\s*=?\s*\d+",
        "compileSdk = 36",
        content,
    )

    # رفع targetSdk إلى 36 إذا كان أقل
    content = re.sub(
        r"\btargetSdk\s*=?\s*\d+",
        "targetSdk = 36",
        content,
    )

    # ضمان وجود minSdk لا يقل عن 21
    content = re.sub(
        r"\bminSdk\s*=?\s*\d+",
        "minSdk = 21",
        content,
    )

    gradle_path.write_text(content, encoding="utf-8")


def copy_main_activity_template() -> None:
    tmpl = ROOT / "tool" / "native" / "MainActivity.kt.tmpl"
    if not tmpl.exists():
        return

    # تحديد حزمة التطبيق إن وُجدت في AndroidManifest.xml
    manifest = ROOT / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
    pkg_parts = ["com", "example", "terramag"]
    if manifest.exists():
        m_text = manifest.read_text(encoding="utf-8")
        match = re.search(r'package="([^"]+)"', m_text)
        if match:
            pkg_parts = match.group(1).split(".")

    target_dir = ROOT / "android" / "app" / "src" / "main" / "kotlin" / Path(*pkg_parts)
    target_dir.mkdir(parents=True, exist_ok=True)
    (target_dir / "MainActivity.kt").write_text(tmpl.read_text(encoding="utf-8"), encoding="utf-8")


def main() -> None:
    patch_gradle_file(ROOT / "android" / "app" / "build.gradle")
    patch_gradle_file(ROOT / "android" / "app" / "build.gradle.kts")
    copy_main_activity_template()


if __name__ == "__main__":
    main()
