"""Private homepage section composition, distilled using Impeccable.

Preserve real screenshots, navigation anchors, existing theme, source caveats
and release wiring. Supplemental assets remain review-only.
"""
import html
import re

REVIEW_SHOTS = {
    "player": "player-tv-controls-user-review.png",
    "offline": "offline-mobile-user-review.png",
}

SECTION_CSS = """
/* Compact editorial rhythm, no decorative section rules. */
main .section:not(.hero){padding-block:clamp(32px,4.2vw,62px)}
main .rule{border:0;border-image:none}
main .section-head{margin-bottom:24px}
main .section-head p{margin-top:10px}
main h2,main h3{text-wrap:balance;letter-spacing:-.025em}
main p,footer p{text-wrap:pretty}
main .reveal{opacity:1;transform:none;transition:none}
main .capture-screen{border:0;box-shadow:none;background:transparent;border-radius:10px}
main .capture-screen:focus-visible{outline:2px solid var(--ring);outline-offset:4px}
main .capture-screen img{display:block;width:100%;height:auto;object-fit:contain;border-radius:10px}
.editorial-section{max-width:1160px}
.benefits{padding-top:24px!important}
.benefit-grid.distilled{grid-template-columns:repeat(3,minmax(0,1fr));gap:20px;text-align:center}
.benefit-grid.distilled h2{font-size:18px;margin-bottom:6px}
.benefit-grid.distilled p{font-size:14px;margin:auto}
.catalog-editorial{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:28px;align-items:start}
.catalog-editorial article{min-width:0}
.catalog-editorial h3{margin:0 0 12px}
.catalog-editorial .catalog-media{height:clamp(160px,18vw,222px);display:flex;align-items:center;justify-content:center;gap:10px}
.catalog-media .capture-screen{width:100%;min-width:0}
.catalog-media .capture-screen img{max-height:222px;object-fit:contain}
.catalog-media.portrait-pair .capture-screen{width:auto;flex:0 1 auto}
.catalog-media.portrait-pair img{width:auto;height:clamp(160px,18vw,222px)}
.editorial-caption{font-size:13px;margin-top:8px;color:var(--muted);text-align:left}
.catalog-more{margin:22px auto 0;max-width:840px}
.catalog-more summary{width:max-content;max-width:100%;margin:auto;cursor:pointer;min-height:44px;display:flex;align-items:center;text-decoration:underline;text-underline-offset:3px;color:var(--muted);font-size:14px}
.catalog-more summary:focus-visible{outline:2px solid var(--ring)}
.catalog-extra{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,2fr);align-items:center;gap:22px;padding-top:12px}
.catalog-extra img{max-height:300px}
.catalog-note{max-width:65ch;margin:12px auto 0;font-size:13px;text-align:center;color:var(--muted)}
.feature-editorial{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:28px;align-items:start}
.feature-item{min-width:0}
.feature-item h3{margin-bottom:8px;font-size:clamp(20px,2vw,26px)}
.feature-item p{font-size:15px;max-width:40ch}
.feature-item figure{margin:16px 0 0}
.feature-item .capture-screen{width:max-content;max-width:100%;margin:0 auto}
.feature-item .capture-screen img{width:auto;height:clamp(260px,29vw,390px);max-width:100%}
.feature-item .editorial-caption{text-align:center}
.platform-editorial{display:grid;grid-template-columns:minmax(0,1.6fr) minmax(0,.7fr);gap:clamp(20px,5vw,64px);align-items:center;max-width:940px;margin:0 auto}
.platform-editorial .copy h2{margin-bottom:10px}
.platform-editorial .copy p{max-width:62ch;font-size:16px}
.platform-logos{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:18px 10px;margin-top:20px}
.platform-logo{display:flex;align-items:center;flex-direction:column;gap:7px;text-align:center;color:var(--muted);font-size:12px}
.platform-logo img{width:46px;height:46px;object-fit:contain;border-radius:8px}
.platform-editorial .capture-screen{width:max-content;max-width:100%;margin:auto}
.platform-editorial .capture-screen img{height:340px;width:auto;max-width:100%}
.platform-editorial figure .editorial-caption{text-align:center}
/* A single product lineup: actual screen proportions, shared bottom edge,
   aligned titles, no card chrome. The portrait is not forced into 16:9. */
.device-editorial{display:grid;grid-template-columns:minmax(0,.64fr) repeat(2,minmax(0,1fr));gap:28px;align-items:start}
.device-editorial article{min-width:0;text-align:center}
.device-editorial .device-media{height:clamp(240px,27vw,328px);display:flex;align-items:flex-end;justify-content:center;margin:0 0 20px}
.device-editorial .device-media .capture-screen{width:100%;max-width:100%;margin:0 auto}
.device-editorial #android-mobile .capture-screen{width:max-content}
.device-editorial #android-mobile img{height:clamp(240px,27vw,328px);width:auto;max-width:100%;object-fit:contain}
.device-editorial .wide-shot img{width:100%;height:auto}
.device-editorial h3{font-size:23px;margin:0 0 6px}
.device-editorial p{font-size:15px;max-width:40ch;margin:0 auto}
@media(min-width:601px) and (max-width:860px){
.device-editorial{grid-template-columns:repeat(2,minmax(0,1fr));gap:28px}
.device-editorial #android-mobile{grid-column:1/-1;display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);align-items:center;gap:24px;text-align:left;max-width:560px;width:100%;margin:0 auto 8px}
.device-editorial #android-mobile .device-media{height:280px;margin:0}
.device-editorial #android-mobile img{height:280px}
.device-editorial #android-mobile p{margin:0}
.device-editorial .wide-shot{height:auto;aspect-ratio:16/9;margin-bottom:16px}
}
.player-editorial{max-width:980px}
.player-editorial .capture-screen{margin:auto}
.player-editorial .editorial-caption{text-align:center}
.faq-list details{padding:14px 0}
.footer-note{max-width:60ch}
.footer .footer-main,.footer-disclosures{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));column-gap:clamp(24px,5vw,72px);align-items:start}
.footer .footer-main .brand{width:max-content;max-width:100%;margin:0}
.footer .footer-links{display:flex;flex-wrap:wrap;gap:8px 20px;align-items:center;min-height:36px}
.footer .footer-links a{font-size:14px;color:var(--muted);padding-block:6px}
.footer .footer-links a:hover{color:var(--fg)}
.footer-disclosures{margin-top:20px}
.footer-disclosures>div{min-width:0}
.footer-disclosures .footer-note,.footer-disclosures .review-label{margin:0;max-width:65ch}
.footer-disclosures .review-label{margin-top:12px;line-height:1.65}
.footer-disclosures .tmdb-credit{display:flex;align-items:center;gap:10px}
.footer-disclosures .tmdb-credit a{flex:none}
@media(max-width:600px){.footer .footer-main,.footer-disclosures{grid-template-columns:1fr;row-gap:16px}.footer-disclosures{margin-top:16px}.footer .footer-links{gap:4px 18px}}
@media(max-width:600px){body.has-sticky-download .footer{padding-bottom:76px}}
.release-section{padding-block:12px 28px!important}
@media(max-width:900px){
.catalog-editorial{gap:20px}
.catalog-editorial .catalog-media{height:clamp(120px,21vw,190px)}
.catalog-media.portrait-pair img{height:clamp(120px,21vw,190px)}
.catalog-media .capture-screen img{max-height:190px}
.feature-editorial{gap:20px}
.device-editorial{gap:20px}
}
@media(max-width:600px){
main .section:not(.hero){padding-block:32px}
main .section-head{margin-bottom:20px}
.benefit-grid.distilled{grid-template-columns:1fr;gap:14px;text-align:left}
.benefit-grid.distilled p{margin:0;max-width:65ch}
.benefit-grid.distilled h2{margin-bottom:3px}
.catalog-editorial{grid-template-columns:1fr;gap:20px}
.catalog-editorial h3{margin-bottom:8px}
.catalog-editorial .catalog-media{height:auto}
.catalog-media .capture-screen img{max-height:220px}
.catalog-media.portrait-pair img{height:240px;max-height:240px}
.catalog-extra{grid-template-columns:minmax(0,.8fr) minmax(0,1.2fr);gap:12px}
.catalog-extra img{max-height:220px}
.feature-editorial{grid-template-columns:1fr;gap:24px}
.feature-item{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,.8fr);gap:14px;align-items:center}
.feature-item h3{font-size:21px}
.feature-item p{font-size:14px}
.feature-item figure{margin:0}
.feature-item .capture-screen img{height:auto;width:100%;max-height:290px}
.feature-item .editorial-caption{font-size:11px}
.platform-editorial{grid-template-columns:1fr;gap:20px;text-align:center}
.platform-editorial .copy p{margin-inline:auto}
.platform-editorial .capture-screen img{height:270px}
.platform-logos{gap:14px 6px}
.platform-logo img{width:40px;height:40px}
.device-editorial{grid-template-columns:1fr;gap:32px}
.device-editorial #android-mobile{display:grid;grid-template-columns:minmax(0,.8fr) minmax(0,1fr);gap:20px;align-items:center;text-align:left}
.device-editorial .device-media{height:auto;margin:0 0 14px}
.device-editorial #android-mobile .device-media{margin:0}
.device-editorial #android-mobile img{height:auto;width:100%;max-height:290px}
.device-editorial #android-mobile p{margin:0}
.device-editorial h3{font-size:21px}
.device-editorial p{font-size:14px}
}
"""

def simplify_sections(page, sizes):
    def replace_section(identifier, body):
        nonlocal page
        pattern = r'<section\b(?=[^>]*\bid="' + re.escape(identifier) + r'")[^>]*>.*?</section>'
        page, n = re.subn(pattern, lambda _: body, page, flags=re.S)
        if n != 1:
            raise ValueError(f"Section drift: {identifier} ({n})")

    def shot(key, label):
        path = f"assets/screenshots/global/{key}.webp"
        w, h = sizes.get(key, (1920, 1080) if key == "player" else (864, 1920))
        alt = html.escape(label, quote=True)
        return (f'<a class="capture-screen" href="{path}" aria-label="View {alt}">'
                f'<img src="{path}" alt="{alt}" width="{w}" height="{h}" loading="lazy" decoding="async"></a>')

    def fig(key, label, caption=None):
        return f'<figure>{shot(key,label)}<figcaption class="editorial-caption">{html.escape(caption or label)}</figcaption></figure>'

    replace_section("features", """<section class="wrap section editorial-section benefits" id="features" aria-label="Why isme.gg?">
<div class="benefit-grid distilled">
<article><h2>Free and ad-free</h2><p>No payments, subscriptions or built-in ads.</p></article>
<article><h2>Local privacy</h2><p>History and settings stay on your device. Peers can see your IP during playback.</p></article>
<article><h2>Your favorite screen</h2><p>Android phones, tablets, TV and Windows.</p></article>
</div></section>""")

    replace_section("watch", f"""<section class="wrap section editorial-section" id="watch">
<div class="section-head"><h2>Discover your next watch.</h2></div>
<div class="catalog-editorial">
<article><h3>Movies</h3><div class="catalog-media">{shot("odyssey","The Odyssey (2026) details")}</div><p class="editorial-caption">The Odyssey (2026)</p></article>
<article><h3>TV series</h3><div class="catalog-media">{shot("mr-robot","Mr. Robot (2015) episodes")}</div><p class="editorial-caption">Mr. Robot (2015)</p></article>
<article><h3>Anime</h3><div class="catalog-media portrait-pair">{shot("fool-night","Fool Night (2026) catalog entry")}{shot("attack-on-titan","Attack on Titan (2013) details")}</div><p class="editorial-caption">Fool Night · Attack on Titan</p></article>
</div>
<details class="catalog-more"><summary>More catalog screenshots</summary><div class="catalog-extra">{fig("spiderman","Spider-Man: Brand New Day (2026)")}{fig("breaking-bad","Breaking Bad (2008)")}</div></details>
<p class="catalog-note">Catalog discovery does not establish playback availability.</p>
</section>""")

    features = f"""<section class="wrap section editorial-section" aria-labelledby="release-features-title">
<div class="section-head"><h2 id="release-features-title">Make it yours.</h2></div>
<div class="feature-editorial">
<article class="feature-item" id="offline"><div><h3>Take it offline.</h3><p>Download media you have permission to save on Android phones, tablets and Windows. Completed downloads play offline.</p></div>{fig("offline","Android offline download confirmation","Download confirmation")}</article>
<article class="feature-item" id="profiles"><div><h3>Who's watching?</h3><p>Up to five local profiles, each with its own history and My List. No cloud account required.</p></div>{fig("profiles","Local profile selector on Android","Personal profiles")}</article>
<article class="feature-item" id="regions"><div><h3>Explore the world.</h3><p>Discover worldwide trends and switch content regions for different catalog collections.</p></div>{fig("regions","Regional discovery on Android (Japan)","Japan catalog")}</article>
</div></section>"""
    page, n = re.subn(r'<section class="wrap section release-features rule"[^>]*>.*?</section>', lambda _:features, page, flags=re.S)
    if n != 1:
        raise ValueError("Feature section drift")

    logos = "".join(f'<div class="platform-logo"><img src="assets/platforms/{slug}.webp" width="160" height="160" alt="" loading="lazy" decoding="async"><span>{label}</span></div>' for slug,label in (
        ("netflix","Netflix"),("disney-plus","Disney+"),("prime-video","Prime Video"),("hbo-max","HBO Max"),("apple-tv","Apple TV"),("crunchyroll","Crunchyroll"),("hulu","Hulu"),("viu","Viu")))
    replace_section("services", f"""<section class="wrap section editorial-section" id="services">
<div class="platform-editorial"><div class="copy"><h2>Discover by platform.</h2><p>Filter the catalog by streaming platform and region. Discovery does not grant access to another streaming service.</p><div class="platform-logos" aria-label="Streaming platform examples">{logos}</div></div>{fig("platforms","Platform discovery on Android","Platform collections")}</div>
</section>""")

    devices = f"""<section class="wrap section editorial-section" id="devices">
<div class="section-head"><h2>Every screen. Your cinema.</h2></div>
<div class="device-editorial">
<article id="android-mobile" aria-labelledby="device-mobile-title"><div class="device-media">{shot("mobile-home","Android phone and tablet Home")}</div><div><h3 id="device-mobile-title">Android</h3><p>Touch-friendly browsing, search and portrait or landscape playback.</p></div></article>
<article id="android-tv" aria-labelledby="device-tv-title"><div class="device-media wide-shot">{shot("tv-home","Android TV Home")}</div><div><h3 id="device-tv-title">Android TV</h3><p>Remote-first navigation and a spacious cinematic catalog.</p></div></article>
<article id="windows" aria-labelledby="device-windows-title"><div class="device-media wide-shot">{shot("windows-home","Windows Home")}</div><div><h3 id="device-windows-title">Windows</h3><p>Desktop sidebar, mouse and keyboard browsing, and fullscreen playback. No API key setup required.</p></div></article>
</div></section>"""
    page, n = re.subn(r'<section class="wrap section split rule" id="devices">.*?</section>\s*<section class="wrap section split reverse rule" id="android-tv">.*?</section>\s*<section class="wrap section windows-showcase rule" id="windows"[^>]*>.*?</section>',lambda _:devices,page,flags=re.S)
    if n != 1:
        raise ValueError("Device sections drift")

    replace_section("player", f"""<section class="wrap section player-editorial" id="player">
<div class="section-head"><h2>Playback, your way.</h2><p>Quality selection, subtitles and audio controls. Performance depends on your device, connection and available sources.</p></div>
{fig("player","Attack on Titan season 3 episode 7 on Android TV with seek bar, subtitles and audio controls","Android TV player · Review capture")}
</section>""")
    replace_section("faq", """<section class="wrap section editorial-section seo-faq" id="faq">
<div class="section-head"><h2>Frequently asked questions.</h2></div><div class="faq-list">
<details><summary>Is isme.gg free and ad-free?</summary><p>Yes. No freemium features, subscriptions, activation fees, paywalls or built-in ads. isme.gg is not for sale. <a href="https://github.com/bastilavarias/isme.gg">Source code on GitHub.</a> <a href="https://github.com/bastilavarias/isme.gg/issues/new">Report unauthorized sellers.</a></p></details>
<details><summary>Is every title available, and how fast is playback?</summary><p>Availability depends on sources and region. Playback performance depends on source availability, your connection and device.</p></details>
<details><summary>Can I watch offline?</summary><p>Completed downloads of media you have permission to access can play offline on Android phones, tablets and Windows. Offline downloads are not supported on Android TV.</p></details>
<details><summary>Do profiles sync between devices?</summary><p>No. Profiles, watch history and My List are stored locally on each device.</p></details>
<details><summary>Which devices are supported?</summary><p>Android phones, tablets, Android TV and Windows x64 PCs. See <a href="#download">downloads</a> and <a href="compatibility/">device compatibility</a>.</p></details>
<details><summary>What about iPhone, iPad or app stores?</summary><p>Official downloads are provided through the website and GitHub Releases. iPhone and iPad are not currently supported.</p></details>
</div></section>""")
    # Replace the old screenshot-specific attribution with an accurate private
    # review notice. Do not imply promotional rights were established.
    page, n = re.subn(r'<p class="footer-note">The player screenshot features .*?</p>', '<p class="footer-note">New player and offline screenshots are private review captures. Publication rights remain pending.</p>', page, flags=re.S)
    if n != 1:
        raise ValueError("Player attribution drift")
    # Align navigation and disclosures to the same grid. Move TMDB attribution
    # to the right, and consolidate duplicate private-review notices.
    page, n = re.subn(
        r'(<div class="footer-main">.*?</a>)(<a href="#features">.*?</div>)',
        lambda m: m[1] + '<div class="footer-links" role="navigation" aria-label="Footer navigation">' + m[2][:-6] + '</div></div>',
        page, flags=re.S)
    if n != 1:
        raise ValueError("Footer navigation drift")
    pattern = (r'(<p class="footer-note">Streaming platforms.*?</p>)\s*'
               r'(<p class="footer-note tmdb-credit">.*?</p>)\s*'
               r'(<p class="footer-note">New player and offline.*?</p>)\s*'
               r'(<p class="review-label">.*?</p>)')
    page, n = re.subn(pattern, lambda m:
        '<div class="footer-disclosures"><div>' + m[1] +
        '</div><div>' + m[2] +
        '<p class="review-label">Private global release preview. Publication rights remain pending.</p>'
        '</div></div>', page, flags=re.S)
    if n != 1:
        raise ValueError("Footer disclosure drift")
    return page
