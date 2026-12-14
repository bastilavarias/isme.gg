import shutil
import tempfile
import unittest
from pathlib import Path
from html.parser import HTMLParser
from build_public_homepage import ROOT, render_public, build
from check_website import check_site


class PublicHomepageTest(unittest.TestCase):
    def test_facebook_footer_is_opt_in_and_escaped(self):
        self.assertNotIn('class="facebook-link"', render_public(''))
        url = 'https://www.facebook.com/profile.php?id=12345&locale=en_US'
        page = render_public(url)
        footer = page.split('<footer', 1)[1].split('</footer>', 1)[0]
        self.assertEqual(page.count('class="facebook-link"'), 1)
        self.assertIn('Follow us on Facebook</a>', footer)
        self.assertIn('id=12345&amp;locale=en_US', footer)
        self.assertIn('rel="noopener noreferrer"', footer)

    def test_facebook_footer_rejects_invalid_destinations(self):
        for url in ('http://facebook.com/page', 'https://facebook.com/',
                    'https://facebook.com.evil.test/page',
                    'https://evil.test/page', 'https://facebook.com:8080/page',
                    'https://www.facebook.com/l.php?u=https://evil.test',
                    'https://facebook.com/a b'):
            with self.subTest(url=url), self.assertRaises(ValueError):
                render_public(url)

    def test_public_hero_matches_refined_layout(self):
        page = render_public()
        hero = page.split('<section class="hero hero-download"', 1)[1].split('</section>', 1)[0]
        self.assertIn('A free, ad-free media player for Android, Android TV and Windows.', hero)
        for clutter in ('cinema-wall', 'free-kicker', 'hero-promise', 'release-status', 'release-upgrade-notice'):
            self.assertNotIn(clutter, hero)
        for attr in ('data-apk-download', 'data-windows-download'):
            self.assertEqual(page.count(attr), 1)
            self.assertIn(attr, hero)
        details = page.split('<details class="download-details">', 1)[1].split('</details>', 1)[0]
        self.assertIn('Before updating to v0.6.0:', details)
        self.assertIn('100% FREE · NOT FOR SALE', details)
        self.assertLess(page.index('class="hero-shot"'), page.index('class="download-details"'))
        self.assertIn('id="hero-video"', page)
        self.assertEqual(page.count('class="region-icon"'), 6)
        self.assertIn('assets/homepage.css?v=3', page)
        for key in ('release-status', 'release-summary', 'windows-download-status', 'release-changelog',
                    'download', 'features', 'watch', 'devices', 'android-tv', 'android-mobile', 'windows',
                    'offline', 'profiles', 'regions', 'player', 'services', 'faq'):
            self.assertEqual(page.count(f'id="{key}"'), 1, key)

    def test_public_artifact_references_and_privacy(self):
        with tempfile.TemporaryDirectory() as tmp:
            site = Path(tmp) / 'site'
            shutil.copytree(ROOT / 'web', site)
            build(site)
            (site / 'assets/releases.json').write_text('{"schema":1,"latest":null}')
            check_site(site)
            page = (site / 'index.html').read_text()
            self.assertIn('content="index,follow"', page)
            self.assertIn('Android TV player · Attack on Titan · S3 E7', page)
            self.assertIn('assets/screenshots/attack-on-titan-player.webp?v=1', page)
            self.assertNotIn('Tears of Steel', page)
            self.assertEqual((site/'assets/screenshots/attack-on-titan-player.webp').stat().st_size, 60752)
            self.assertIn('Offline downloads are not supported on Android TV.', page)
            self.assertIn('No cloud account required.', page)
            for private in ('screenshots/global/', 'release-media/', 'Publication rights remain pending',
                            'noindex,nofollow', 'platforms/viu.webp', 'platforms/iwant.webp'):
                self.assertNotIn(private, page)
            self.assertTrue((site/'assets/homepage.css').is_file())
            self.assertTrue((site/'assets/homepage-motion.js').is_file())

    def test_production_workflow_uses_shared_renderer(self):
        workflow = (ROOT/'.github/workflows/deploy-website.yml').read_text()
        self.assertIn('python3 tools/build_public_homepage.py site', workflow)
        self.assertLess(workflow.index('python3 tools/build_public_homepage.py site'),
                        workflow.index('python3 tools/check_website.py site'))
        self.assertNotIn('release-media/', workflow)


if __name__ == '__main__':
    unittest.main()
