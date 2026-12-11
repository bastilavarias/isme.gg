import json
import re
import tempfile
import unittest
from pathlib import Path
from urllib.parse import urljoin

from check_website import check_site


class WebsiteValidationTest(unittest.TestCase):
    def test_checks_lazy_media_and_pages_project_path(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            assets = root / "assets"
            assets.mkdir()
            for name in ("releases.json", "hero.webp", "hero.webm", "font.woff2"):
                (assets / name).touch()
            page = root / "index.html"
            page.write_text(
                '<meta property="og:image" content="https://bastilavarias.github.io/isme.gg/assets/hero.webp">'
                "<style>@font-face{src:url('assets/font.woff2')}</style>"
                '<video poster="assets/hero.webp"><source data-src="assets/hero.webm"></video>'
                '<a id="download" href="#download">Download</a>',
                encoding="utf-8",
            )
            check_site(root)

            (assets / "hero.webm").unlink()
            with self.assertRaisesRegex(ValueError, "Missing local file: assets/hero.webm"):
                check_site(root)

            page.write_text('<img src="/assets/hero.webp">', encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "Root-relative URL"):
                check_site(root)

    def test_nested_pages_and_registry_assets(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "assets/brands").mkdir(parents=True)
            (root / "data").mkdir()
            (root / "compatibility").mkdir()
            (root / "assets/releases.json").touch()
            (root / "assets/brands/tcl.svg").touch()
            (root / "assets/brands/other.svg").touch()
            (root / "assets/compatibility.js").touch()
            (root / "index.html").write_text(
                '<a id="download" href="compatibility/">Compatibility</a>', encoding="utf-8")
            (root / "compatibility/index.html").write_text(
                '<a href="../#download">Download</a>'
                '<img src="../assets/brands/tcl.svg">'
                '<script src="../assets/compatibility.js"></script>', encoding="utf-8")
            registry = root / "data/compatibility.json"
            registry.write_text('[{"logo":"../assets/brands/other.svg"}]', encoding="utf-8")
            check_site(root)

            (root / "assets/brands/other.svg").unlink()
            with self.assertRaisesRegex(ValueError, "Missing local file: ../assets/brands/other.svg"):
                check_site(root)
            (root / "assets/brands/other.svg").touch()
            registry.unlink()
            with self.assertRaisesRegex(ValueError, "Missing local file: ../data/compatibility.json"):
                check_site(root)
            registry.write_text('[{"logo":null}]', encoding="utf-8")
            check_site(root)
            (root / "assets/compatibility.js").unlink()
            with self.assertRaisesRegex(ValueError, "Missing local file: ../assets/compatibility.js"):
                check_site(root)

    def test_infinix_report_is_scoped_and_present_in_fallback(self):
        web = Path(__file__).resolve().parents[1] / "web"
        entries = json.loads((web / "data/compatibility.json").read_text(encoding="utf-8"))
        entry = next(e for e in entries if e["brand"] == "Infinix")
        self.assertEqual(entry["status"], "investigating")
        self.assertIsNone(entry["logo"])
        self.assertEqual(entry["dateLabel"], "Listed")
        self.assertIn("Note 40 Pro+", entry["title"])
        self.assertIn("Note 50 Pro+", entry["title"])
        html = (web / "compatibility/index.html").read_text(encoding="utf-8")
        for key in ("title", "issue", "affected"):
            self.assertIn(entry[key], html)
        self.assertIn("TCL Smart TVs", html)

    def test_consumer_home_has_one_universal_apk_and_windows_showcase(self):
        web = Path(__file__).resolve().parents[1] / "web"
        html = (web / "index.html").read_text(encoding="utf-8")
        self.assertEqual(html.count("data-apk-download"), 1)
        self.assertEqual(html.count("data-windows-download"), 1)
        self.assertLess(html.index('id="download"'), html.index('class="hero-shot"'))
        self.assertIn("100% FREE · NOT FOR SALE", html)
        self.assertEqual(html.count("Awwwwww... 🐕"), 2)
        self.assertNotIn("Play media you have permission to access.", html)
        self.assertIn('id="windows"', html)
        self.assertNotIn('id="source"', html)
        self.assertIn('href="https://github.com/bastilavarias/isme.gg"', html)
        self.assertNotIn('id="technology"', html)
        self.assertNotIn("Native playback</h3>", html)
        self.assertTrue((web / "assets/consumer.css").is_file())
        workflow = (web.parent / ".github/workflows/deploy-website.yml").read_text(encoding="utf-8")
        self.assertIn("consumer.css", workflow)

    def test_global_release_features_have_truthful_platform_scope(self):
        web = Path(__file__).resolve().parents[1] / "web"
        html = (web / "index.html").read_text(encoding="utf-8")
        self.assertIn('<html lang="en"', html)
        self.assertIn('Your cinema.', html)
        for section in ('offline', 'profiles', 'regions'):
            self.assertIn(f'id="{section}"', html)
        self.assertIn('Offline downloads are not supported on Android TV.', html)
        self.assertIn('No cloud account required.', html)
        self.assertIn('Availability varies by title and region.', html)

    def test_public_pages_share_navigation_and_layout(self):
        web = Path(__file__).resolve().parents[1] / "web"
        base = "https://bastilavarias.github.io/isme.gg/"
        menus = []
        for path in ("index.html", "compatibility/index.html"):
            html = (web / path).read_text(encoding="utf-8")
            url = urljoin(base, path)
            css = re.search(r'<link rel="stylesheet" href="([^"]*layout\.css)(?:\?[^"]*)?">', html)
            self.assertIsNotNone(css)
            self.assertEqual(urljoin(url, css.group(1)), base + "assets/layout.css")
            nav = re.search(r'<div class="nav-links" id="site-links">(.*?)</div>', html).group(1)
            items = [(label, urljoin(url, href).replace("index.html#", "#"))
                     for href, label in re.findall(r'<a href="([^"]+)"[^>]*>([^<]+)</a>', nav)]
            menus.append(items)
            self.assertIn('aria-controls="site-links" aria-expanded="false"', html)
            self.assertIn("assets/navigation.js", html)
        self.assertEqual(menus[0], menus[1])
        self.assertEqual([label for label, _ in menus[0]],
                         ["Download", "Features", "Explore", "Devices", "Compatibility", "FAQ"])


if __name__ == "__main__":
    unittest.main()
