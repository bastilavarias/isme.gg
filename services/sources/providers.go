package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	maxResponseBytes = 3 * 1024 * 1024
	maxFileBytes     = 7 * 1024 * 1024 * 1024 // 7 GiB mobile/TV safety cap
	maxReturned      = 16
	maxHTTPSlots     = 4
	defaultTracker   = "udp://tracker.opentrackr.org:1337/announce"
)

var (
	reIMDbID     = regexp.MustCompile(`^tt[0-9]{7,10}$`)
	reInfoHash   = regexp.MustCompile(`(?i)^[a-f0-9]{40}$`)
	reQuality    = regexp.MustCompile(`(?i)(?:^|[^a-z0-9])(?:(144|240|360|480|540|576|720|1080|1440|2160|4320)p|(4k|8k))(?:$|[^a-z0-9])`)
	reCam        = regexp.MustCompile(`(?is)(?:\bcam\b|\btelesync\b|\bhdcam\b|\bhdts\b)`)
	reSeeders    = regexp.MustCompile(`👤\s*(\d+)`)
	reSize       = regexp.MustCompile(`(?i)([0-9]+(?:\.[0-9]+)?)\s*(GiB|GB|MiB|MB)`)
	reHEVC       = regexp.MustCompile(`(?i)(?:x265|h\.?265|hevc)`)
	reAV1        = regexp.MustCompile(`(?i)\bav1\b`)
	reH264       = regexp.MustCompile(`(?i)(?:x264|h\.?264|avc)`)
	reHDR        = regexp.MustCompile(`(?i)(?:\bhdr10?\b|\bdolby[\s.]?vision\b|\bdv\b)`)
	reEmbeddedOK = regexp.MustCompile(`(?i)(?:\.mkv\b|\bweb-?dl\b|\bbluray\b|\bremux\b|\bmulti\b|\bdual[\s.-]?audio\b)`)
	reNonAlpha       = regexp.MustCompile(`[^a-z0-9]+`)
	reBTIH           = regexp.MustCompile(`(?i)xt=urn:btih:([a-f0-9]{40})`)
	reHTTPJunk       = regexp.MustCompile(`(?is)(?:\bfree\s*trial\b|\bpremium\s*only\b|\bsign\s*in\b|\blog\s*in\b|\bother\s*version\b|🔒)`)
	reHTTPForeignDub = regexp.MustCompile(`(?is)(?:\baudio\s+latino\b|\blatino\b|\bespa[ñn]ol\b|\bcastellano\b|\bt[üu]rk[çc]e\b|\bfran[çc]ais\b|\bdeutsch\b|\bitaliano\b|\bportugu[êe]s\b|\bdublado\b|\bрусский\b|\bhindi\s+dub\b|\bpolski\b)`)
	reHTTPOriginal   = regexp.MustCompile(`(?is)(?:\boriginal\s+audio\b|\benglish\b|\beng\b)`)
)

type Source struct {
	Transport   string            `json:"transport"` // "torrent" or "http"
	Provider    string            `json:"provider"`
	Name        string            `json:"name"`
	Quality     string            `json:"quality"`
	DownloadKey string            `json:"downloadKey"`
	Hash        string            `json:"hash,omitempty"`
	FileIndex   int               `json:"fileIndex"`
	Magnet      string            `json:"magnet,omitempty"`
	URL         string            `json:"url,omitempty"`
	Headers     map[string]string `json:"headers,omitempty"`
	Seeders     int               `json:"seeders"`
	Bytes       int64             `json:"bytes"`
	CodecHint   string            `json:"codecHint"`
	Index       int               `json:"index"`
}

type ProviderConfig struct {
	Name      string
	BaseURL   string
	Kind      string // "stremio-torrent", "stremio-http", "torznab"
	APIKey    string
	AllowHTTP bool
}

type stremioResponse struct {
	Streams []stremioStream `json:"streams"`
}

type stremioStream struct {
	Name          string                 `json:"name"`
	Title         string                 `json:"title"`
	Description   string                 `json:"description"`
	InfoHash      string                 `json:"infoHash"`
	FileIdx       *int                   `json:"fileIdx"`
	Sources       []string               `json:"sources"`
	URL           string                 `json:"url"`
	ExternalURL   string                 `json:"externalUrl"`
	BehaviorHints *stremioBehaviorHints  `json:"behaviorHints"`
}

type stremioBehaviorHints struct {
	Filename     string              `json:"filename"`
	VideoSize    int64               `json:"videoSize"`
	NotWebReady  bool                `json:"notWebReady"`
	ProxyHeaders *stremioProxyHeader `json:"proxyHeaders"`
}

type stremioProxyHeader struct {
	Request map[string]string `json:"request"`
}

type torznabRSS struct {
	Items []torznabItem `xml:"channel>item"`
}

type torznabItem struct {
	Title     string        `xml:"title"`
	Link      string        `xml:"link"`
	Size      int64         `xml:"size"`
	Enclosure torznabEnc    `xml:"enclosure"`
	Attrs     []torznabAttr `xml:"attr"`
}

type torznabEnc struct {
	URL    string `xml:"url,attr"`
	Length int64  `xml:"length,attr"`
}

type torznabAttr struct {
	Name  string `xml:"name,attr"`
	Value string `xml:"value,attr"`
}

func defaultProvidersFromEnv(getenv func(string) string) []ProviderConfig {
	torrentRaw := strings.TrimSpace(getenv("TORRENT_ADDONS"))
	if torrentRaw == "" {
		torrentRaw = strings.Join([]string{
			"https://torrentio.strem.fun",
			"https://mediafusionfortheweebs.midnightignite.me",
			"https://comet.feels.legal",
			"https://peerflix.mov",
		}, ",")
	}
	var out []ProviderConfig
	for _, raw := range strings.Split(torrentRaw, ",") {
		base := strings.TrimRight(strings.TrimSpace(raw), "/")
		if base == "" {
			continue
		}
		out = append(out, ProviderConfig{
			Name:      providerLabel(base),
			BaseURL:   base,
			Kind:      "stremio-torrent",
			AllowHTTP: false,
		})
	}
	httpRaw := strings.TrimSpace(getenv("HTTP_ADDONS"))
	for _, raw := range strings.Split(httpRaw, ",") {
		base := strings.TrimRight(strings.TrimSpace(raw), "/")
		if base == "" {
			continue
		}
		out = append(out, ProviderConfig{
			Name:      providerLabel(base),
			BaseURL:   base,
			Kind:      "stremio-http",
			AllowHTTP: true,
		})
	}
	torznabURL := strings.TrimRight(strings.TrimSpace(getenv("TORZNAB_URL")), "/")
	if torznabURL != "" {
		out = append(out, ProviderConfig{
			Name:    "torznab",
			BaseURL: torznabURL,
			Kind:    "torznab",
			APIKey:  strings.TrimSpace(getenv("TORZNAB_API_KEY")),
		})
	}
	return out
}

func providerLabel(raw string) string {
	u, err := url.Parse(raw)
	if err != nil || u.Host == "" {
		return "addon"
	}
	host := strings.ToLower(u.Hostname())
	host = strings.TrimPrefix(host, "www.")
	parts := strings.Split(host, ".")
	if len(parts) > 0 && parts[0] != "" {
		return parts[0]
	}
	return host
}

type ProviderQuery struct {
	Kind    string // "movie" or "series"
	IMDbID  string // "tt1234567"
	Season  int
	Episode int
	Title   string
	Year    string
}

func (q ProviderQuery) StreamID() string {
	if q.Kind == "series" {
		return fmt.Sprintf("%s:%d:%d", q.IMDbID, q.Season, q.Episode)
	}
	return q.IMDbID
}

func (q ProviderQuery) Episodic() bool {
	return q.Kind == "series"
}

type providerResult struct {
	Provider string
	Sources  []Source
	Err      error
}

func fetchAllProviders(ctx context.Context, client *http.Client, providers []ProviderConfig, q ProviderQuery, perProviderTimeout time.Duration) ([]Source, int, int) {
	if len(providers) == 0 {
		return nil, 0, 0
	}
	results := make(chan providerResult, len(providers))
	var wg sync.WaitGroup

	for _, p := range providers {
		p := p
		wg.Add(1)
		go func() {
			defer wg.Done()
			pctx, cancel := context.WithTimeout(ctx, perProviderTimeout)
			defer cancel()
			var rows []Source
			var err error
			switch p.Kind {
			case "torznab":
				rows, err = fetchTorznab(pctx, client, p, q)
			default:
				rows, err = fetchStremio(pctx, client, p, q)
			}
			results <- providerResult{Provider: p.Name, Sources: rows, Err: err}
		}()
	}
	go func() {
		wg.Wait()
		close(results)
	}()

	var merged []Source
	responded := 0
	failed := 0
	for res := range results {
		if res.Err != nil {
			failed++
			continue
		}
		responded++
		merged = append(merged, res.Sources...)
	}
	return rankAndDiversify(merged), responded, failed
}

func fetchStremio(ctx context.Context, client *http.Client, p ProviderConfig, q ProviderQuery) ([]Source, error) {
	endpoint := fmt.Sprintf("%s/stream/%s/%s.json", p.BaseURL, q.Kind, url.PathEscape(q.StreamID()))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", "isme-sources/1.0")

	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("provider %s HTTP %d", p.Name, resp.StatusCode)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxResponseBytes+1))
	if err != nil {
		return nil, err
	}
	if len(body) > maxResponseBytes {
		return nil, fmt.Errorf("provider %s response too large", p.Name)
	}
	var parsed stremioResponse
	if err := json.Unmarshal(body, &parsed); err != nil {
		return nil, fmt.Errorf("provider %s invalid json: %w", p.Name, err)
	}
	return parseStremioStreams(parsed.Streams, p, q), nil
}

func parseStremioStreams(streams []stremioStream, p ProviderConfig, q ProviderQuery) []Source {
	var out []Source
	for _, s := range streams {
		filename := ""
		var videoSize int64 = -1
		var reqHeaders map[string]string
		if s.BehaviorHints != nil {
			filename = strings.TrimSpace(s.BehaviorHints.Filename)
			if s.BehaviorHints.VideoSize > 0 {
				videoSize = s.BehaviorHints.VideoSize
			}
			if s.BehaviorHints.ProxyHeaders != nil && len(s.BehaviorHints.ProxyHeaders.Request) > 0 {
				reqHeaders = sanitizeHeaders(s.BehaviorHints.ProxyHeaders.Request)
			}
		}

		display := strings.TrimSpace(s.Title)
		if display == "" {
			display = filename
		}
		if display == "" {
			display = strings.TrimSpace(s.Description)
		}
		if display == "" {
			display = strings.TrimSpace(s.Name)
		}
		shortName := display
		if idx := strings.IndexByte(shortName, '\n'); idx >= 0 {
			shortName = strings.TrimSpace(shortName[:idx])
		}
		release := display + "\n" + s.Description + "\n" + s.Name
		if reCam.MatchString(release) {
			continue
		}

		quality := classifyQuality(filename, shortName, s.Name, release)
		codec := classifyCodec(filename, shortName, release)
		bytesVal := videoSize
		if bytesVal <= 0 {
			bytesVal = parseSize(release)
		}

		hash := strings.ToLower(strings.TrimSpace(s.InfoHash))
		rawURL := strings.TrimSpace(s.URL)

		// Torrent stream
		if reInfoHash.MatchString(hash) && rawURL == "" && strings.TrimSpace(s.ExternalURL) == "" {
			fileIdx := -1
			if s.FileIdx != nil {
				fileIdx = *s.FileIdx
			}
			if fileIdx < -1 {
				continue
			}
			if bytesVal > maxFileBytes && (!q.Episodic() || fileIdx < 0) {
				continue
			}
			seeders := parseSeeders(release)
			magnet := buildMagnet(hash, s.Sources)
			out = append(out, Source{
				Transport:   "torrent",
				Provider:    p.Name,
				Name:        shortName,
				Quality:     quality,
				DownloadKey: fmt.Sprintf("%s:%d", hash, fileIdx),
				Hash:        hash,
				FileIndex:   fileIdx,
				Magnet:      magnet,
				Seeders:     seeders,
				Bytes:       bytesVal,
				CodecHint:   codec,
			})
			continue
		}

		// Direct HTTP/HLS stream (Tier 2 fallback)
		if rawURL != "" && isSafeMediaURL(rawURL) {
			if bytesVal > maxFileBytes {
				continue
			}
			if isUnwantedHTTPStream(release) {
				continue
			}
			out = append(out, Source{
				Transport:   "http",
				Provider:    p.Name,
				Name:        shortName,
				Quality:     quality,
				DownloadKey: httpDownloadKey(rawURL),
				FileIndex:   -1,
				URL:         rawURL,
				Headers:     reqHeaders,
				Seeders:     0,
				Bytes:       bytesVal,
				CodecHint:   codec,
			})
		}
	}
	return out
}

func fetchTorznab(ctx context.Context, client *http.Client, p ProviderConfig, q ProviderQuery) ([]Source, error) {
	u, err := url.Parse(p.BaseURL)
	if err != nil {
		return nil, err
	}
	params := u.Query()
	if p.APIKey != "" {
		params.Set("apikey", p.APIKey)
	}
	if q.Kind == "series" {
		params.Set("t", "tvsearch")
		params.Set("imdbid", strings.TrimPrefix(q.IMDbID, "tt"))
		params.Set("season", strconv.Itoa(q.Season))
		params.Set("ep", strconv.Itoa(q.Episode))
	} else {
		params.Set("t", "movie")
		params.Set("imdbid", strings.TrimPrefix(q.IMDbID, "tt"))
	}
	u.RawQuery = params.Encode()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/xml, text/xml")
	req.Header.Set("User-Agent", "isme-sources/1.0")

	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("torznab HTTP %d", resp.StatusCode)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxResponseBytes+1))
	if err != nil {
		return nil, err
	}
	if len(body) > maxResponseBytes {
		return nil, fmt.Errorf("torznab response too large")
	}
	var rss torznabRSS
	if err := xml.Unmarshal(body, &rss); err != nil {
		return nil, fmt.Errorf("torznab invalid xml: %w", err)
	}
	return parseTorznabItems(rss.Items, p.Name, q), nil
}

func parseTorznabItems(items []torznabItem, provider string, q ProviderQuery) []Source {
	var out []Source
	for _, it := range items {
		title := strings.TrimSpace(it.Title)
		if title == "" || reCam.MatchString(title) {
			continue
		}
		var hash, magnet string
		var seeders int
		bytesVal := it.Size
		if bytesVal <= 0 {
			bytesVal = it.Enclosure.Length
		}
		for _, a := range it.Attrs {
			switch strings.ToLower(strings.TrimSpace(a.Name)) {
			case "infohash":
				if reInfoHash.MatchString(strings.TrimSpace(a.Value)) {
					hash = strings.ToLower(strings.TrimSpace(a.Value))
				}
			case "magneturl":
				if strings.HasPrefix(strings.ToLower(strings.TrimSpace(a.Value)), "magnet:?") {
					magnet = strings.TrimSpace(a.Value)
				}
			case "seeders":
				if n, err := strconv.Atoi(strings.TrimSpace(a.Value)); err == nil && n > 0 {
					seeders = n
				}
			case "size":
				if n, err := strconv.ParseInt(strings.TrimSpace(a.Value), 10, 64); err == nil && n > 0 && bytesVal <= 0 {
					bytesVal = n
				}
			}
		}
		if magnet == "" {
			if strings.HasPrefix(strings.ToLower(it.Link), "magnet:?") {
				magnet = it.Link
			} else if strings.HasPrefix(strings.ToLower(it.Enclosure.URL), "magnet:?") {
				magnet = it.Enclosure.URL
			}
		}
		if hash == "" && magnet != "" {
			if m := reBTIH.FindStringSubmatch(magnet); len(m) == 2 {
				hash = strings.ToLower(m[1])
			}
		}
		if !reInfoHash.MatchString(hash) {
			continue
		}
		if magnet == "" {
			magnet = buildMagnet(hash, nil)
		}
		if bytesVal > maxFileBytes && !q.Episodic() {
			continue
		}
		quality := classifyQuality(title)
		codec := classifyCodec(title)
		out = append(out, Source{
			Transport:   "torrent",
			Provider:    provider,
			Name:        title,
			Quality:     quality,
			DownloadKey: fmt.Sprintf("%s:-1", hash),
			Hash:        hash,
			FileIndex:   -1,
			Magnet:      magnet,
			Seeders:     seeders,
			Bytes:       bytesVal,
			CodecHint:   codec,
		})
	}
	return out
}

func buildMagnet(hash string, sources []string) string {
	var b strings.Builder
	b.WriteString("magnet:?xt=urn:btih:")
	b.WriteString(hash)
	added := 0
	for _, src := range sources {
		if added >= 20 {
			break
		}
		if !strings.HasPrefix(src, "tracker:") {
			continue
		}
		tr := strings.TrimSpace(strings.TrimPrefix(src, "tracker:"))
		if strings.HasPrefix(tr, "udp://") || strings.HasPrefix(tr, "https://") || strings.HasPrefix(tr, "wss://") {
			b.WriteString("&tr=")
			b.WriteString(url.QueryEscape(tr))
			added++
		}
	}
	if added == 0 {
		b.WriteString("&tr=")
		b.WriteString(url.QueryEscape(defaultTracker))
	}
	return b.String()
}

func sanitizeHeaders(in map[string]string) map[string]string {
	allowed := map[string]bool{
		"referer":    true,
		"origin":     true,
		"user-agent": true,
		"accept":     true,
	}
	out := make(map[string]string)
	for k, v := range in {
		lk := strings.ToLower(strings.TrimSpace(k))
		if !allowed[lk] {
			continue
		}
		v = strings.TrimSpace(v)
		if v == "" || len(v) > 512 || strings.ContainsAny(v, "\r\n") {
			continue
		}
		out[k] = v
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

func isSafeMediaURL(raw string) bool {
	if len(raw) > 2048 {
		return false
	}
	u, err := url.Parse(raw)
	if err != nil || !strings.EqualFold(u.Scheme, "https") || u.Host == "" || u.User != nil {
		return false
	}
	host := strings.ToLower(u.Hostname())
	if host == "localhost" || strings.HasSuffix(host, ".local") || strings.HasSuffix(host, ".internal") {
		return false
	}
	if ip := net.ParseIP(host); ip != nil {
		if ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() || ip.IsLinkLocalMulticast() || ip.IsUnspecified() {
			return false
		}
	}
	return true
}

func httpDownloadKey(rawURL string) string {
	sum := sha256.Sum256([]byte(rawURL))
	return "http:" + hex.EncodeToString(sum[:10])
}

func classifyQuality(evidence ...string) string {
	for _, value := range evidence {
		if value == "" {
			continue
		}
		matches := reQuality.FindAllStringSubmatch(value, -1)
		quality := ""
		ambiguous := false
		for _, m := range matches {
			next := ""
			if m[1] != "" {
				next = m[1] + "p"
			} else if strings.EqualFold(m[2], "4k") {
				next = "2160p"
			} else {
				next = "4320p"
			}
			if quality != "" && quality != next {
				ambiguous = true
				break
			}
			quality = next
		}
		if ambiguous {
			return "Unknown"
		}
		if quality != "" {
			return quality
		}
	}
	return "Unknown"
}

func classifyCodec(evidence ...string) string {
	joined := strings.Join(evidence, " ")
	switch {
	case reAV1.MatchString(joined):
		return "AV1"
	case reHEVC.MatchString(joined):
		return "HEVC"
	case reH264.MatchString(joined):
		return "H264"
	default:
		return "UNKNOWN"
	}
}

func parseSeeders(release string) int {
	if m := reSeeders.FindStringSubmatch(release); len(m) == 2 {
		if n, err := strconv.Atoi(m[1]); err == nil && n > 0 {
			return n
		}
	}
	return 0
}

func parseSize(release string) int64 {
	m := reSize.FindStringSubmatch(release)
	if len(m) != 3 {
		return -1
	}
	v, err := strconv.ParseFloat(m[1], 64)
	if err != nil || v <= 0 {
		return -1
	}
	unit := strings.ToLower(m[2])
	var mult float64
	switch {
	case strings.HasPrefix(unit, "gi"):
		mult = 1024 * 1024 * 1024
	case strings.HasPrefix(unit, "g"):
		mult = 1000 * 1000 * 1000
	case strings.HasPrefix(unit, "mi"):
		mult = 1024 * 1024
	default:
		mult = 1000 * 1000
	}
	return int64(v * mult)
}

func scoreSource(s Source) int {
	q := 0
	switch s.Quality {
	case "1080p":
		q = 100
	case "720p":
		q = 95
	case "2160p":
		q = 75
	case "480p":
		q = 45
	}
	// Prioritize torrents (embedded subtitles & multi-audio containers) first,
	// with HTTP strictly as Tier 2 fallback.
	if s.Transport == "torrent" {
		tier := 1000
		if s.Seeders == 0 {
			tier = 400
		}
		embedded := 0
		if reEmbeddedOK.MatchString(s.Name) {
			embedded += 25
		}
		codecPenalty := 0
		if s.CodecHint == "AV1" || reHDR.MatchString(s.Name) {
			codecPenalty = -30
		} else if s.CodecHint == "HEVC" {
			codecPenalty = -10
		}
		seeds := s.Seeders
		if seeds > 60 {
			seeds = 60
		}
		return tier + q + embedded + codecPenalty + seeds*2
	}
	// HTTP fallback tier
	return 200 + q
}

func rankAndDiversify(all []Source) []Source {
	if len(all) == 0 {
		return []Source{}
	}
	// Deduplicate by DownloadKey, keeping the higher-scored / higher-seeded entry.
	byKey := make(map[string]Source, len(all))
	for _, s := range all {
		existing, ok := byKey[s.DownloadKey]
		if !ok || scoreSource(s) > scoreSource(existing) || (scoreSource(s) == scoreSource(existing) && s.Seeders > existing.Seeders) {
			byKey[s.DownloadKey] = s
		}
	}

	var torrents, https []Source
	for _, s := range byKey {
		if s.Transport == "http" {
			https = append(https, s)
		} else {
			torrents = append(torrents, s)
		}
	}
	sortSources := func(list []Source) {
		sort.SliceStable(list, func(i, j int) bool {
			si, sj := scoreSource(list[i]), scoreSource(list[j])
			if si != sj {
				return si > sj
			}
			if list[i].Seeders != list[j].Seeders {
				return list[i].Seeders > list[j].Seeders
			}
			return list[i].DownloadKey < list[j].DownloadKey
		})
	}
	sortSources(torrents)
	sortSources(https)

	httpReserve := len(https)
	if httpReserve > maxHTTPSlots {
		httpReserve = maxHTTPSlots
	}
	torrentCap := maxReturned - httpReserve
	if len(torrents) < torrentCap {
		torrentCap = len(torrents)
		httpReserve = maxReturned - torrentCap
		if httpReserve > len(https) {
			httpReserve = len(https)
		}
	}

	selectedTorrents := selectDiverse(torrents, torrentCap)
	selectedHTTP := selectDiverse(https, httpReserve)

	out := make([]Source, 0, len(selectedTorrents)+len(selectedHTTP))
	out = append(out, selectedTorrents...)
	out = append(out, selectedHTTP...)
	for i := range out {
		out[i].Index = i
	}
	return out
}

func selectDiverse(ranked []Source, limit int) []Source {
	if limit <= 0 || len(ranked) == 0 {
		return nil
	}
	if len(ranked) <= limit {
		return append([]Source(nil), ranked...)
	}
	keep := make(map[string]bool, limit)
	seenQ1 := make(map[string]bool)
	for _, s := range ranked {
		if len(keep) >= limit {
			break
		}
		if !seenQ1[s.Quality] {
			seenQ1[s.Quality] = true
			keep[s.DownloadKey] = true
		}
	}
	seenQ2 := make(map[string]bool)
	for _, s := range ranked {
		if len(keep) >= limit {
			break
		}
		if !keep[s.DownloadKey] && !seenQ2[s.Quality] {
			seenQ2[s.Quality] = true
			keep[s.DownloadKey] = true
		}
	}
	for _, s := range ranked {
		if len(keep) >= limit {
			break
		}
		keep[s.DownloadKey] = true
	}
	out := make([]Source, 0, len(keep))
	for _, s := range ranked {
		if keep[s.DownloadKey] {
			out = append(out, s)
		}
	}
	return out
}

func isUnwantedHTTPStream(release string) bool {
	if reHTTPJunk.MatchString(release) {
		return true
	}
	if reHTTPForeignDub.MatchString(release) && !reHTTPOriginal.MatchString(release) {
		return true
	}
	return false
}
