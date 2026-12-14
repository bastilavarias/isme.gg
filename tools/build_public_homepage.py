"""Render the approved editorial homepage from the shared layout.

Use the public website allowlist plus the owner's specifically selected
Attack on Titan playback capture. Other private release-media captures remain excluded.
"""
import argparse
import base64
import hashlib
import html
import os
import re
from pathlib import Path
from urllib.parse import urlsplit
from build_global_homepage_preview import (
    ROOT, SHOTS, CSS, SECTION_CSS, make_html, replace_once, replace_pattern,
)


def facebook_footer_link(value):
    """Only render an owner-configured HTTPS Facebook Page URL."""
    if not value:
        return ''
    try:
        url = urlsplit(value)
    except ValueError:
        raise ValueError('Invalid ISME_FACEBOOK_URL') from None
    if (url.scheme != 'https' or url.netloc.lower() not in
            {'facebook.com', 'www.facebook.com', 'm.facebook.com'}
            or not url.path.strip('/') or any(c.isspace() or ord(c) < 32 for c in value)
            or '\\' in value or url.path.lower() in {'/l.php', '/login.php'}):
        raise ValueError('ISME_FACEBOOK_URL must be an HTTPS Facebook Page URL')
    return (f'<a class="facebook-link" href="{html.escape(value, quote=True)}" '
            'target="_blank" rel="noopener noreferrer">'
            '<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="#1877F2">'
            '<path d="M24 12a12 12 0 1 0-13.875 11.854v-8.387H7.078V12h3.047V9.356c0-3.006 1.792-4.667 4.533-4.667 1.312 0 2.686.234 2.686.234v2.953H15.83c-1.49 0-1.955.925-1.955 1.874V12h3.328l-.532 3.467h-2.796v8.387A12 12 0 0 0 24 12Z"/></svg>'
            'Follow us on Facebook</a>')


def render_public(facebook_url=None):
    base = (ROOT / "web/index.html").read_text(encoding="utf-8")
    page = make_html({key: (864, 1920) for key in SHOTS})
    if facebook_url is None:
        facebook_url = os.environ.get('ISME_FACEBOOK_URL', '')
    footer_anchor = '<a href="https://github.com/bastilavarias/isme.gg">GitHub</a></div></div>'
    page = replace_once(page, footer_anchor,
        footer_anchor[:-12] + facebook_footer_link(facebook_url) + '</div></div>')
    page = replace_once(page, 'noindex,nofollow,noarchive', 'index,follow')
    page = page.replace('assets/isme-global-preview.jpg?v=1', 'assets/isme-p2p-preview.jpg?v=2')
    page = page.replace('<!-- Private global release screenshot review; no availability or affiliation implied. -->',
                        '<!-- Independent media player; discovery does not imply availability or affiliation. -->')
    page = page.replace('assets/global-preview.css?v=11', 'assets/homepage.css?v=3')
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
        ('player','attack-on-titan-player.webp?v=1',1920,1080),
    ]:
        path = f'assets/screenshots/global/{key}.webp'
        page = re.sub(r'(<img src="'+re.escape(path)+r'"[^>]*?width=")\d+(" height=")\d+(")', lambda m: m[1]+str(width)+m[2]+str(height)+m[3], page)
        page = page.replace(path, 'assets/screenshots/'+filename)
    page = page.replace('Android TV player · Review capture', 'Android TV player · Attack on Titan · S3 E7')
    page = replace_pattern(page, r'<p class="review-label">.*?</p>',
                           '<p class="footer-note">Attack on Titan title and imagery belong to their respective rights holders. Screenshot illustrates the isme.gg player interface.</p>')
    page = page.replace('isme.gg across Android, Android TV and Windows', 'isme.gg ad-free media player and Android TV catalog')
    for forbidden in ('assets/screenshots/global/', 'isme-global-preview.jpg', 'noindex,nofollow', 'Publication rights remain pending', 'platforms/viu.webp', 'Private global release preview'):
        if forbidden in page:
            raise ValueError('Unexpected private or obsolete content: '+forbidden)
    return page


def build(site):
    # Materialize the selected binary asset from its checked-in text encoding.
    source = ROOT / 'web/assets/screenshots/attack-on-titan-player.webp.b64'
    capture = base64.b64decode(source.read_text(encoding='ascii').strip(), validate=True)
    if hashlib.sha256(capture).hexdigest() != 'f55c13db55d86514fd4f1f6ba2e22b134c96e3e038a53a5c8636eb3a39ab6977':
        raise ValueError('Playback capture checksum mismatch')
    (site / 'assets/screenshots/attack-on-titan-player.webp').write_bytes(capture)
    (site / 'index.html').write_text(render_public(), encoding='utf-8')
    css = CSS + SECTION_CSS + (ROOT/'tools/global_preview_motion.css').read_text(encoding='utf-8')
    css += """
/* Facebook link uses the existing footer wrapping, text and focus treatment. */
.footer .footer-links .facebook-link{display:inline-flex;align-items:center;gap:6px}
.footer .footer-links .facebook-link svg{flex:none}
/* Public media fallbacks use existing public artwork and editorial illustrations. */
.catalog-media .public-catalog-art{height:100%;max-height:222px;width:auto;max-width:100%;object-fit:contain;border-radius:8px}
/* Equal-height illustration panels below a shared text baseline. */
.feature-editorial{align-items:stretch}
.feature-item{display:flex;flex-direction:column;align-items:stretch;gap:16px}
.feature-item>div{flex:1}
.feature-item .feature-visual{box-sizing:border-box;width:100%;height:240px;min-height:240px;margin:0;padding:20px 12px;gap:12px}
.feature-item .feature-visual>svg{width:92px;height:92px;flex-shrink:0}
.feature-item .feature-visual strong{font-size:18px}
.feature-item .feature-visual figcaption{font-size:12px}
.feature-item .profile-motif span{width:clamp(48px,5vw,84px)}
.feature-item .region-motif{gap:8px}
.feature-item .region-motif span{display:inline-flex;align-items:center;gap:6px;padding:7px 8px;font-size:10px;white-space:nowrap}
.feature-item .region-motif .region-icon{display:block;width:17px;height:12px;flex:none;border-radius:2px}
.feature-item .region-motif span:first-child .region-icon{width:18px;height:12px}
@media(max-width:1000px){
.feature-editorial{grid-template-columns:minmax(0,1fr);gap:28px;max-width:700px;margin-inline:auto}
.feature-item{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);align-items:center;gap:20px}
.feature-item .feature-visual{height:220px;min-height:220px}
}
.platform-editorial{grid-template-columns:1fr;text-align:center;max-width:760px}
.platform-editorial .copy p{margin-inline:auto}
.download-details .release-upgrade-notice{margin:16px auto;max-width:65ch;line-height:1.6}
@media(max-width:600px){
.catalog-media .public-catalog-art{height:200px}
.feature-editorial{gap:28px}
.feature-item{display:flex;flex-direction:column;align-items:stretch;gap:12px}
.feature-item .feature-visual{height:220px;min-height:220px;padding:16px 12px}
.feature-item .feature-visual strong{font-size:16px}
.feature-item .profile-motif span{width:60px}
.feature-item .feature-visual>svg{width:68px;height:68px}
}
"""
    (site/'assets/homepage.css').write_text(css, encoding='utf-8')
    js = (ROOT/'tools/global_preview_motion.js').read_text(encoding='utf-8')
    (site/'assets/homepage-motion.js').write_text(js, encoding='utf-8')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('site', type=Path)
    build(parser.parse_args().site)
