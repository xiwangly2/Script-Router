package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
)

func TestOriginTemplates(t *testing.T) {
	fileCache = sync.Map{}
	t.Cleanup(func() { fileCache = sync.Map{} })
	t.Setenv("SCRIPT_ROUTER_ORIGIN", "")
	t.Setenv("SCRIPT_ROUTER_ALLOWED_ORIGINS", "https://one.example, https://two.example:8443/")
	// Share the real file cache across hosts. A cached rendered menu would leak
	// the first domain into the second response.
	request := func(host, path, agent string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(http.MethodGet, path, nil)
		r.Host = host
		r.Header.Set("User-Agent", agent)
		r.Header.Set("X-Forwarded-Host", "ignored.example")
		r.Header.Set("X-Forwarded-Proto", "http")
		w := httptest.NewRecorder()
		handleRequest(w, r)
		return w
	}
	for _, item := range []struct{ path, agent string }{
		{"/", "Mozilla/5.0"}, {"/", "curl/8"}, {"/index.sh", "wget"}, {"/main.bash", "curl"},
	} {
		for _, host := range []string{"one.example", "two.example:8443", "one.example"} {
			w := request(host, item.path, item.agent)
			body := w.Body.String()
			if w.Code != 200 || !strings.Contains(body, "https://"+host) ||
				strings.Contains(body, "__SCRIPT_ROUTER_ORIGIN__") || strings.Contains(body, "ignored.example") ||
				w.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("%s %s %s: failed origin rendering (status %d)", host, item.agent, item.path, w.Code)
			}
		}
	}
	if w := request("other.example", "/", "curl"); w.Code != http.StatusMisdirectedRequest {
		t.Fatalf("unexpected status for unknown host: %d", w.Code)
	}
	t.Setenv("SCRIPT_ROUTER_ORIGIN", "https://public.example:443/")
	if w := request("internal:8080", "/main.bash", "curl"); !strings.Contains(w.Body.String(), "'https://public.example'") {
		t.Fatal("fixed public URL did not override the internal host")
	}
}

func TestOriginPolicy(t *testing.T) {
	t.Setenv("SCRIPT_ROUTER_ORIGIN", "")
	t.Setenv("SCRIPT_ROUTER_ALLOWED_ORIGINS", "")
	for _, tc := range []struct{ host, want string }{
		{"localhost:28789", "http://localhost:28789"},
		{"127.0.0.1:8080", "http://127.0.0.1:8080"},
		{"[::1]:8080", "http://[::1]:8080"},
		{"unknown.example", ""},
		{"localhost:65536", ""},
	} {
		req := httptest.NewRequest("GET", "/", nil)
		req.Host = tc.host
		if got, _ := scriptOrigin(req); got != tc.want {
			t.Errorf("%s: got %q, want %q", tc.host, got, tc.want)
		}
	}
	for _, bad := range []string{"ftp://example.org", "https://test.example/path", "https://name@test.example",
		"https://test.example?q", "https://test.example#fragment", "https://a'b", "https://test.example:0"} {
		t.Setenv("SCRIPT_ROUTER_ORIGIN", bad)
		if _, status := scriptOrigin(httptest.NewRequest("GET", "/", nil)); status != 500 {
			t.Errorf("invalid origin accepted: %s", bad)
		}
	}
}
