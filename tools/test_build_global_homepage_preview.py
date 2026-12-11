"""Regression coverage for the private global homepage composition."""
import unittest
from html.parser import HTMLParser

from build_global_homepage_preview import SHOTS, CSS, make_html


class PreviewParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tags = []
    def handle_starttag(self, tag, attrs):
        self.tags.append((tag, dict(attrs)))


class HeroPreviewTest(unittest.TestCase):
    def test_animated_hero_is_retained(self):
        page = make_html({key: (1080, 1920) for key in SHOTS})
        parser = PreviewParser()
        parser.feed(page)
        videos = [attrs for tag, attrs in parser.tags
                  if tag == 'video' and attrs.get('id') == 'hero-video']
        self.assertEqual(len(videos), 1)
        self.assertIn('muted', videos[0])
        self.assertIn('loop', videos[0])
        self.assertIn('playsinline', videos[0])
        sources = [attrs.get('data-src', '') for tag, attrs in parser.tags if tag == 'source']
        self.assertTrue(any('tv-hero.webm' in src for src in sources))
        self.assertTrue(any('tv-hero.mp4' in src for src in sources))
        self.assertIn('src="assets/global-preview-motion.js?v=2"', page)
        self.assertNotIn('src="assets/hero.js"', page)
        self.assertIn('id="hero-motion"', page)
        self.assertNotIn('global-device-grid', page + CSS)
        for section in ('devices', 'android-tv', 'windows'):
            self.assertIn(f'id="{section}"', page)
        self.assertIn('noindex,nofollow,noarchive', page)
        hero = page.split('<section class="hero hero-download"', 1)[1].split('</section>', 1)[0]
        for clutter in ('cinema-wall', 'free-kicker', 'hero-promise', 'release-status', 'hero-download-links'):
            self.assertNotIn(clutter, hero)
        self.assertNotIn('hero-device-labels', page)
        self.assertIn('data-apk-download', hero)
        self.assertIn('data-windows-download', hero)
        self.assertIn('<details class="download-details">', page)
        for key in ('release-status', 'release-summary', 'windows-download-status'):
            self.assertEqual(page.count(f'id="{key}"'), 1)
        self.assertIn('Private global release preview', page)

    def test_distilled_sections_preserve_capture_and_navigation(self):
        page = make_html({key: (1080, 1920) for key in SHOTS})
        parser = PreviewParser()
        parser.feed(page)
        for tag, attrs in parser.tags:
            if tag == 'section':
                self.assertNotIn('rule', attrs.get('class', '').split())
        for key in (*SHOTS, 'player', 'offline'):
            self.assertIn(f'assets/screenshots/global/{key}.webp', page)
        self.assertIn('Attack on Titan season 3 episode 7', page)
        self.assertNotIn('src="assets/screenshots/player-showcase.png', page)
        self.assertIn('Publication rights remain pending', page)
        self.assertIn('Download confirmation', page)
        self.assertEqual(page.count('class="footer-disclosures"'), 1)
        self.assertIn('class="footer-note tmdb-credit"', page)
        self.assertIn('class="review-label"', page)
        self.assertEqual(page.count('Publication rights remain pending'), 1)
        self.assertIn('class="footer-links" role="navigation"', page)
        self.assertNotIn('New player and offline screenshots are private review captures.', page)
        self.assertEqual(page.count('class="catalog-more"'), 1)
        self.assertNotIn('class="feature-eyebrow"', page)
        self.assertNotIn('class="feature-chips"', page)
        self.assertIn('<dialog id="capture-inspector" aria-labelledby="capture-inspector-title">', page)
        self.assertIn('aria-label="Close screenshot"', page)
        links = [attrs for tag, attrs in parser.tags if tag == 'a' and attrs.get('class') == 'capture-screen']
        self.assertEqual(len(links), 14)
        devices = page.split('id="devices">', 1)[1].split('</section>', 1)[0]
        self.assertEqual(devices.count('class="device-media'), 3)
        for key in ('mobile', 'tv', 'windows'):
            self.assertIn(f'aria-labelledby="device-{key}-title"', devices)
            self.assertIn(f'id="device-{key}-title"', devices)
        self.assertNotIn('Phone and tablet</figcaption>', devices)
        self.assertTrue(all(a.get('href', '').endswith('.webp') for a in links))


if __name__ == '__main__':
    unittest.main()
