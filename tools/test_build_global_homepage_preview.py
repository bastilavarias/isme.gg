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
        self.assertIn('src="assets/hero.js"', page)
        self.assertIn('id="hero-motion"', page)
        self.assertNotIn('global-device-grid', page + CSS)
        for section in ('devices', 'android-tv', 'windows'):
            self.assertIn(f'id="{section}"', page)
            self.assertIn(f'href="#{section}"', page)
        self.assertIn('noindex,nofollow,noarchive', page)


if __name__ == '__main__':
    unittest.main()
