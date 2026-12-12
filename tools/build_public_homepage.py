"""Render the approved editorial homepage from the shared layout.

Use only assets already in the public website allowlist. Private release-media
captures are deliberately excluded until their publication review is complete.
"""
import argparse
import re
from pathlib import Path
from build_global_homepage_preview import (
    ROOT, SHOTS, CSS, SECTION_CSS, make_html, replace_once, replace_pattern,
)


def render_public():
    base = (ROOT / "web/index.html").read_text(encoding="utf-8")
    page = make_html({key: (864, 1920) for key in SHOTS})
    page = replace_once(page, 'noindex,nofollow,noarchive', 'index,follow')
    page = page.replace('assets/isme-global-preview.jpg?v=1', 'assets/isme-p2p-preview.jpg?v=2')
    page = page.replace('<!-- Private global release screenshot review; no availability or affiliation implied. -->',
                        '<!-- Independent media player; discovery does not imply availability or affiliation. -->')
    page = page.replace('assets/global-preview.css?v=11', 'assets/homepage.css?v=1')
    page = page.replace('assets/global-preview-motion.js?v=2', 'assets/homepage-motion.js?v=1')
    warning = re.search(r'<p class="release-upgrade-notice">.*?</p>', base, re.S).group()
    page = replace_once(page, warning, '')
    page = replace_once(page, '<p>isme.gg is not for sale. This preview links to current public releases.</p>',
                        warning + '<p>100% FREE · NOT FOR SALE</p>')
    # Preserve the distilled three-column catalog, with existing public artwork.
    def catalog_item(kind, key, label):
        return (f'<article><h3>{kind}</h3><div class="catalog-media">'
                f'<img class="public-catalog-art" src="assets/posters/{key}.webp" '
                f'alt="{label} poster" width="500" height="750" loading="lazy" decoding="async"></div></article>')
    catalog = '<div class="catalog-editorial">' + ''.join(
        catalog_item(*item) for item in (
            ('Movies', 'movies', 'The Odyssey'),
            ('TV series', 'series', 'The Rings of Power'),
            ('Anime', 'anime', 'Solo Leveling'),
        )) + '</div>'
    page = replace_pattern(page, r'<div class="catalog-editorial">.*?</details>', catalog)
    # Reuse original, openly labeled feature illustrations, not private captures.
    for key, old_class in [('offline','offline-art'),('profiles','profiles-art'),('regions','regions-art')]:
        illustration = re.search(r'<figure class="feature-visual '+old_class+r'"[^>]*>.*?</figure>', base, re.S).group()
        pattern = r'<figure><a class="capture-screen" href="assets/screenshots/global/'+key+r'\.webp".*?</figure>'
        page = replace_pattern(page, pattern, illustration)
    page = replace_pattern(page, r'<figure><a class="capture-screen" href="assets/screenshots/global/platforms\.webp".*?</figure>', '')
    page = replace_once(page, '<p>Filter the catalog by streaming platform and region. Discovery does not grant access to another streaming service.</p>',
                        '<p>Filter the catalog by streaming platform and region. Availability varies by title and region. Discovery does not grant access to another streaming service.</p>')
    # Keep the same device lineup with the already-public screenshots.
    for key, filename, width, height in [
        ('mobile-home','mobile-home.png?v=3',1080,2400),
        ('tv-home','tv-home.png?v=3',1920,1080),
        ('windows-home','windows-home.webp?v=3',1920,1080),
        ('player','player-showcase.png?v=2',1920,1080),
    ]:
        path = f'assets/screenshots/global/{key}.webp'
        page = re.sub(r'(<img src="'+re.escape(path)+r'"[^>]*?width=")\d+(" height=")\d+(")', lambda m: m[1]+str(width)+m[2]+str(height)+m[3], page)
        page = page.replace(path, 'assets/screenshots/'+filename)
    page = page.replace('Attack on Titan season 3 episode 7 on Android TV with seek bar, subtitles and audio controls',
                        'Tears of Steel on Android TV with seek bar, subtitles and audio controls')
    page = page.replace('Android TV player · Review capture', 'Android TV player · Tears of Steel')
    attribution = re.search(r'<p class="footer-note">The player screenshot features .*?</p>', base, re.S).group()
    page = replace_pattern(page, r'<p class="review-label">.*?</p>', attribution)
    page = page.replace('isme.gg across Android, Android TV and Windows', 'isme.gg ad-free media player and Android TV catalog')
    for forbidden in ('assets/screenshots/global/', 'isme-global-preview.jpg', 'noindex,nofollow', 'Publication rights remain pending', 'platforms/viu.webp', 'Private global release preview'):
        if forbidden in page:
            raise ValueError('Unexpected private or obsolete content: '+forbidden)
    return page


def build(site):
    (site / 'index.html').write_text(render_public(), encoding='utf-8')
    css = CSS + SECTION_CSS + (ROOT/'tools/global_preview_motion.css').read_text(encoding='utf-8')
    css += """
/* Public media fallbacks use existing public artwork and editorial illustrations. */
.catalog-media .public-catalog-art{height:100%;max-height:222px;width:auto;max-width:100%;object-fit:contain;border-radius:8px}
.feature-item .feature-visual{min-height:200px;margin-top:16px;padding:20px 12px}
.feature-item .feature-visual strong{font-size:18px}
.feature-item .feature-visual figcaption{font-size:12px}
.platform-editorial{grid-template-columns:1fr;text-align:center;max-width:760px}
.platform-editorial .copy p{margin-inline:auto}
.download-details .release-upgrade-notice{margin:16px auto;max-width:65ch;line-height:1.6}
@media(max-width:600px){.catalog-media .public-catalog-art{height:200px}.feature-item .feature-visual{min-height:160px;margin-top:0;padding:12px 8px}.feature-item .feature-visual strong{font-size:14px}.feature-item .profile-motif span{width:35px}.feature-item .region-motif span{font-size:9px;padding:5px}.feature-item .feature-visual>svg{width:52px;height:52px}}
"""
    (site/'assets/homepage.css').write_text(css, encoding='utf-8')
    js = (ROOT/'tools/global_preview_motion.js').read_text(encoding='utf-8')
    (site/'assets/homepage-motion.js').write_text(js, encoding='utf-8')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('site', type=Path)
    build(parser.parse_args().site)
