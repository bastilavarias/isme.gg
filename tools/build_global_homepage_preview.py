"""Build a PRIVATE screenshot-led global homepage for owner review.

Inputs are the transferred release-media/ originals and manifest. This build
never changes web/ or publishes assets with pending review/rights.
"""
import hashlib
import html
import json
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

from check_website import check_site
from global_homepage_sections import SECTION_CSS, simplify_sections, REVIEW_SHOTS

ROOT = Path(__file__).resolve().parents[1]
MEDIA = ROOT / "release-media"
SITE = MEDIA / "homepage-preview"
SHOTS = ("tv-home", "mobile-home", "windows-home", "spiderman", "odyssey",
         "breaking-bad", "mr-robot", "fool-night", "attack-on-titan",
         "profiles", "regions", "platforms")

CSS = """
/* Private global release review: actual device screenshots, no invented UI. */
.review-label{margin-top:20px;font-size:12px;color:var(--muted)}
.hero.hero-download{padding:clamp(36px,4.5vw,60px) 24px 28px}
.hero.hero-download::before{display:none}
.hero.hero-download h1{font-size:clamp(44px,5.4vw,72px);line-height:1.06;letter-spacing:-.035em;text-wrap:balance}
.hero.hero-download h1 br{display:none}
.hero.hero-download p{max-width:620px;font-size:clamp(15px,1.5vw,18px);line-height:1.55;margin-top:12px}
.hero-downloads .actions{margin-top:22px;gap:10px}
.hero-shot{max-width:1088px;isolation:isolate;margin:0 auto 12px}
.hero-shot::before{display:none}
.hero-media{border:0;border-radius:12px;box-shadow:0 18px 54px var(--shadow)}
.hero h1,.hero p,.hero .actions,.hero-shot{animation:none}
.hero-downloads .btn:focus-visible,.hero-motion:focus-visible{outline:2px solid var(--ring);outline-offset:4px}
.hero-shot .shot-caption{margin-top:10px;font-size:12px}
.download-details{max-width:760px;margin:0 auto 28px;padding:0 20px;text-align:center;color:var(--muted);font-size:13px}
.download-details summary{cursor:pointer;display:inline-block;padding:12px;text-decoration:underline;text-underline-offset:3px}
.download-details summary:focus-visible{outline:2px solid var(--ring)}
.download-details .release-status{margin:8px auto 0}
.download-details .hero-download-links{margin-top:8px}
@media(max-width:600px){.hero.hero-download{padding:32px 18px 22px}.hero.hero-download h1{font-size:clamp(38px,9.8vw,52px)}.hero.hero-download h1 br{display:initial}.hero-downloads .actions{margin-top:18px}}
.capture-screen{display:block;overflow:hidden;background:var(--screen);border:1px solid var(--screen-line);border-radius:12px;box-shadow:0 16px 42px var(--shadow)}
.capture-screen img{display:block;width:100%;height:auto;object-fit:contain}
.title-pair figcaption{font-size:13px;color:var(--muted);margin-top:10px}
.global-title-grid{display:grid;gap:32px}
.title-group{padding:24px 0;border-top:1px solid var(--rule);display:grid;grid-template-columns:minmax(0,1fr) minmax(0,3.8fr);gap:24px;align-items:center}
.title-group h3{font-size:clamp(25px,3vw,38px);margin-bottom:10px}
.title-pair{display:flex;gap:16px;align-items:center;justify-content:center;min-width:0}
.title-pair figure{display:flex;flex-direction:column;min-width:0;flex:1;text-align:center}
.title-pair figure.portrait{flex:0 1 235px}
.title-pair figure.landscape{flex:1 1 540px}
.title-pair .capture-screen img{max-height:420px;width:100%;object-fit:contain}
.title-pair figcaption{color:var(--fg);font-weight:750}
.feature-visual.has-capture img{width:auto;max-width:100%;max-height:500px}
.feature-visual.has-capture{padding:16px;justify-content:center}
.platform-proof{margin:36px auto 0;max-width:720px;display:grid;grid-template-columns:minmax(0,1fr) minmax(0,.7fr);gap:28px;align-items:center}
.platform-proof h3{margin-bottom:12px}
.platform-proof img{max-height:470px;width:auto;margin:auto}
@media(max-width:900px){.title-group{grid-template-columns:1fr;gap:16px}}
@media(max-width:600px){.hero-shot{padding-inline:16px}.hero-media{border-radius:9px}.title-group{padding:20px 0}.title-pair{gap:10px;flex-wrap:wrap}.title-pair figure.portrait{flex:0 1 calc(50% - 6px)}.title-pair figure.landscape{flex:1 1 100%}.title-pair .capture-screen img{max-height:360px}.platform-proof{grid-template-columns:1fr;text-align:center}.platform-proof img{max-height:420px}}
"""

def replace_once(value, before, after):
    if value.count(before) != 1:
        raise ValueError(f"Template drift: {before[:90]}")
    return value.replace(before, after, 1)

def replace_pattern(value, pattern, replacement):
    result, count = re.subn(pattern, lambda _: replacement, value, flags=re.S)
    if count != 1:
        raise ValueError(f"Template drift: {pattern}")
    return result

def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True, timeout=90).stdout

def prepare_images(site, captures):
    folder = site / "assets" / "screenshots" / "global"
    folder.mkdir(parents=True, exist_ok=True)
    sizes = {}
    for key in SHOTS:
        record = captures[key]
        if record["file"] != f"raw/{key}.png":
            raise ValueError(f"Unexpected capture path: {key}")
        src = MEDIA / "raw" / f"{key}.png"
        if hashlib.sha256(src.read_bytes()).hexdigest() != record["sha256"]:
            raise ValueError(f"Checksum mismatch: {key}")
        dims = tuple(map(int, run("identify", "-format", "%w %h", str(src)).split()))
        if dims != tuple(record["dimensions"]):
            raise ValueError(f"Dimension mismatch: {key}")
        dest = folder / f"{key}.webp"
        run("convert", str(src), "-strip", "-resize", "1920x1920>", "-quality", "82", str(dest))
        sizes[key] = tuple(map(int, run("identify", "-format", "%w %h", str(dest)).split()))
        print(f"{key}: {sizes[key][0]}x{sizes[key][1]}, {dest.stat().st_size:,} bytes")
    # Owner-supplied supplemental review captures are not registered originals.
    # Keep them private and do not change the capture manifest or rights status.
    for key, filename in REVIEW_SHOTS.items():
        src = MEDIA / "diagnostics" / filename
        dest = folder / f"{key}.webp"
        run("convert", str(src), "-strip", "-resize", "1920x1920>", "-quality", "82", str(dest))
        sizes[key] = tuple(map(int, run("identify", "-format", "%w %h", str(dest)).split()))
        print(f"{key}: supplemental review, {sizes[key]}, {dest.stat().st_size:,} bytes")
    return sizes

def make_html(sizes):
    page = (ROOT / "web/index.html").read_text(encoding="utf-8")
    def src(key):
        return f"assets/screenshots/global/{key}.webp"
    def img(key, alt, eager=False):
        width, height = sizes[key]
        load = 'fetchpriority="high"' if eager else 'loading="lazy" decoding="async"'
        return f'<img src="{src(key)}" alt="{html.escape(alt, quote=True)}" width="{width}" height="{height}" {load}>'
    def figure(key, label, orientation="", eager=False):
        return f'<figure class="{orientation}"><a class="capture-screen" href="{src(key)}" aria-label="View {html.escape(label, quote=True)} screenshot">{img(key, label, eager)}</a><figcaption>{html.escape(label)}</figcaption></figure>'
    def feature(key, label):
        return f'<figure class="feature-visual has-capture" data-capture="{key}"><a href="{src(key)}" aria-label="View {html.escape(label, quote=True)} screenshot">{img(key,label)}</a><figcaption>{html.escape(label)}</figcaption></figure>'
    page = replace_once(page, '<meta name="robots" content="index,follow">', '<meta name="robots" content="noindex,nofollow,noarchive">')
    page = replace_once(page, '</head>', '<link rel="stylesheet" href="assets/global-preview.css?v=11">\n</head>')
    page = replace_pattern(page, r'<div class="cinema-wall" aria-hidden="true">.*?</div>', '')
    page = replace_pattern(page, r'<div class="free-kicker">.*?</div>', '')
    page = replace_once(page, '<p>Discover stories from around the world. Make it yours with personal profiles, enjoy your favorite screen and take your library offline.</p>', '<p>A free, ad-free media player for Android, Android TV and Windows.</p>')
    page = replace_pattern(page, r'<div class="hero-promise">.*?</div>', '')
    # Keep the release feed's required IDs and fallback links, but move the
    # technical download information out of the primary decision area.
    release = re.search(r'<div class="release-status" aria-live="polite">.*?</div>\s*<div class="hero-download-links">.*?</div>', page, re.S).group(0)
    page = replace_once(page, release, '')
    page = replace_once(page, '<figcaption>Browse the catalog and choose an episode on Android TV.</figcaption>', '<figcaption class="shot-caption">Android TV demo · Earlier app recording</figcaption>')
    page = replace_once(page, '</figure>\n<section class="wrap section benefits rule"', '</figure>\n<details class="download-details"><summary>Version &amp; download details</summary>'+release+'<p>isme.gg is not for sale. This preview links to current public releases.</p></details>\n<section class="wrap section benefits rule"')
    page = replace_once(page, '</footer>', '<p class="review-label">Private global release preview · captures awaiting publication review.</p></footer>')
    page = replace_once(page, '<section class="wrap section split reverse rule"><figure class="tv-stage">', '<section class="wrap section split reverse rule" id="android-tv"><figure class="tv-stage">')
    groups = (
        ("Movies","Explore movies, from blockbusters to timeless classics.", (("spiderman","Spider-Man: Brand New Day (2026)","portrait"),("odyssey","The Odyssey (2026)","landscape"))),
        ("TV series","Discover your next binge and browse seasons and episodes.", (("breaking-bad","Breaking Bad (2008)","landscape"),("mr-robot","Mr. Robot (2015)","landscape"))),
        ("Anime","Explore new worlds and beloved favorites.", (("fool-night","Fool Night (2026)","portrait"),("attack-on-titan","Attack on Titan (2013)","portrait"))),
    )
    category = '<section class="wrap section rule" id="watch"><div class="section-head"><h2>A world of entertainment.</h2><p>Movies, series and anime. Browse titles and discover your next watch.</p></div><div class="global-title-grid">'
    for title, copy, entries in groups:
        category += f'<article class="title-group"><div><h3>{title}</h3><p>{copy}</p></div><div class="title-pair">'+''.join(figure(*entry) for entry in entries)+'</div></article>'
    category += '</div><p class="shot-caption">Catalog previews show discovery only; they do not establish playback availability.</p></section>'
    page = replace_pattern(page, r'<section class="wrap section rule" id="watch">.*?</section>', category)
    page = replace_pattern(page, r'<figure class="feature-visual profiles-art" data-capture="profiles">.*?</figure>', feature("profiles","Local profile selector on Android"))
    page = replace_pattern(page, r'<figure class="feature-visual regions-art" data-capture="regions">.*?</figure>', feature("regions","Regional discovery on Android (Japan)"))
    page = replace_pattern(page, r'<section class="wrap section rule" id="services">.*?</section>', re.search(r'<section class="wrap section rule" id="services">.*?</section>', page, re.S).group(0).replace('</section>', '<div class="platform-proof"><div><h3>Find titles by platform.</h3><p>Browse platform collections by availability region. Discovery does not grant access to another streaming service.</p></div>'+figure("platforms","Platform discovery on Android")+'</div></section>'))
    page = replace_pattern(page, r'<img src="assets/screenshots/mobile-home.png\?v=3"[^>]*>', img("mobile-home","isme.gg Android Home with featured artwork and catalog shelves"))
    page = replace_pattern(page, r'<img src="assets/screenshots/mobile-details.png\?v=3"[^>]*>', img("attack-on-titan","Attack on Titan details and episodes on Android"))
    page = replace_pattern(page, r'<img class="tv-screenshot" src="assets/screenshots/tv-showcase.png\?v=3"[^>]*>', img("breaking-bad","Breaking Bad seasons and episodes on Android TV").replace('<img ', '<img class="tv-screenshot" ',1))
    page = page.replace('href="assets/screenshots/windows-home.webp?v=3"', f'href="{src("windows-home")}"')
    page = replace_pattern(page, r'<img src="assets/screenshots/windows-home.webp\?v=3"[^>]*>', img("windows-home","isme.gg Windows Home with sidebar and catalog shelves"))
    page = page.replace('Home and series details on Android','Home and anime details on Android')
    page = page.replace('assets/isme-p2p-preview.jpg?v=2','assets/isme-global-preview.jpg?v=1').replace('isme.gg ad-free decentralized streaming and privacy by design, alongside the Android TV catalog','isme.gg across Android, Android TV and Windows')
    page = page.replace('assets/screenshots/tv-home.png?v=3',src("tv-home"))
    page = page.replace('<!-- Private concept derived from Hayase website (BUSL-1.1). Temporary artwork and simulated UI; no availability or affiliation implied. -->','<!-- Private global release screenshot review; no availability or affiliation implied. -->')
    page = simplify_sections(page, sizes)
    page = replace_once(page, '<script defer src="assets/hero.js"></script>',
        '<script defer src="assets/global-preview-motion.js?v=2"></script>')
    page = replace_once(page, '</body>', """<dialog id="capture-inspector" aria-labelledby="capture-inspector-title">
<div class="inspector-inner"><div class="inspector-header"><h2 id="capture-inspector-title">Screenshot</h2>
<button class="inspector-close" type="button" aria-label="Close screenshot" autofocus><svg viewBox="0 0 24 24" aria-hidden="true"><path d="m6 6 12 12M18 6 6 18"/></svg></button></div>
<img alt=""></div></dialog>
</body>""")
    return page

def build():
    manifest = json.loads((MEDIA / "capture-manifest.json").read_text(encoding="utf-8-sig"))
    # Generate and validate a fresh ignored site before replacing an older build.
    # Do not copy raw originals, diagnostics or manifests into the served root.
    with tempfile.TemporaryDirectory(prefix='.homepage-build-', dir=MEDIA) as tmp:
        staging = Path(tmp) / 'site'
        shutil.copytree(ROOT / "web", staging)
        sizes = prepare_images(staging, manifest["captures"])
        (staging / "index.html").write_text(make_html(sizes), encoding="utf-8")
        (staging / "assets/global-preview.css").write_text(CSS + SECTION_CSS + (ROOT / "tools/global_preview_motion.css").read_text(encoding="utf-8"), encoding="utf-8")
        shutil.copyfile(ROOT / "tools/global_preview_motion.js", staging / "assets/global-preview-motion.js")
        shutil.copyfile(MEDIA / "facebook/link-preview.jpg", staging / "assets/isme-global-preview.jpg")
        (staging / "robots.txt").write_text("User-agent: *\nDisallow: /\n", encoding="utf-8")
        subprocess.run(["python3", str(ROOT / "tools/website_releases.py"), "--output", str(staging / "assets/releases.json")], check=True, timeout=180)
        check_site(staging)
        if SITE.exists():
            if not (SITE / 'assets/global-preview.css').is_file():
                raise ValueError(f'Refusing to replace unrecognized directory {SITE}')
            backup = MEDIA / ('homepage-preview-previous-' + Path(tmp).name.removeprefix('.homepage-build-'))
            SITE.rename(backup)
        staging.rename(SITE)
    archive = shutil.make_archive(str(MEDIA / "isme-global-homepage-preview"), "zip", SITE)
    print(f"Private preview: {SITE}\nArchive: {archive}")

if __name__ == "__main__":
    build()
