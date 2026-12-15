package main

import (
	"bytes"
	"context"
	"errors"
	"flag"
	"fmt"
	"log"
	"mime"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"path"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

var (
	fileCache     = sync.Map{}
	originPattern = regexp.MustCompile(`(?i)^https?://([a-z0-9-]+(\.[a-z0-9-]+)*|\[[a-f0-9:.]+\])(:[0-9]{1,5})?/?$`)
)

// These values are placed in both HTML and shell scripts. Accept an origin
// only, without credentials, query parameters, fragments or a path.
func parseOrigin(raw string) *url.URL {
	if !originPattern.MatchString(raw) {
		return nil
	}
	u, err := url.Parse(strings.ToLower(raw))
	if err != nil || (strings.HasPrefix(u.Host, "[") && net.ParseIP(u.Hostname()) == nil) {
		return nil
	}
	u.Path = ""
	if port := u.Port(); port != "" {
		n, err := strconv.Atoi(port)
		if err != nil || n < 1 || n > 65535 {
			return nil
		}
		if (u.Scheme == "https" && n == 443) || (u.Scheme == "http" && n == 80) {
			u.Host = strings.TrimSuffix(u.Host, ":"+port)
		}
	}
	return u
}

// A standalone HTTP server has no platform domain bindings. Behind a reverse
// proxy match the preserved Host to an explicit public origin, never X-Forwarded-*.
func scriptOrigin(r *http.Request) (string, int) {
	if fixed := os.Getenv("SCRIPT_ROUTER_ORIGIN"); fixed != "" {
		if u := parseOrigin(fixed); u != nil {
			return u.String(), http.StatusOK
		}
		return "", http.StatusInternalServerError
	}
	if allowed := os.Getenv("SCRIPT_ROUTER_ALLOWED_ORIGINS"); allowed != "" {
		for _, entry := range strings.Split(allowed, ",") {
			u := parseOrigin(strings.TrimSpace(entry))
			if u == nil {
				return "", http.StatusInternalServerError
			}
			if candidate := parseOrigin(u.Scheme + "://" + r.Host); candidate != nil && candidate.Host == u.Host {
				return u.String(), http.StatusOK
			}
		}
		return "", http.StatusMisdirectedRequest
	}
	scheme := "http"
	if r.TLS != nil {
		scheme = "https"
	}
	u := parseOrigin(scheme + "://" + r.Host)
	if u == nil {
		return "", http.StatusBadRequest
	}
	host := u.Hostname()
	ip := net.ParseIP(host)
	local, _ := r.Context().Value(http.LocalAddrContextKey).(*net.TCPAddr)
	if host == "localhost" || ip.IsLoopback() || (local != nil && ip != nil && ip.Equal(local.IP)) ||
		(r.TLS != nil && strings.EqualFold(host, r.TLS.ServerName)) {
		return u.String(), http.StatusOK
	}
	return "", http.StatusMisdirectedRequest
}

func writeTemplate(w http.ResponseWriter, r *http.Request, content []byte) {
	w.Header().Set("Cache-Control", "no-store")
	marker := []byte("__SCRIPT_ROUTER_ORIGIN__")
	if bytes.Contains(content, marker) {
		origin, status := scriptOrigin(r)
		if status != http.StatusOK {
			w.Header().Del("Content-Disposition")
			w.Header().Set("Content-Type", "text/plain; charset=utf-8")
			http.Error(w, "Untrusted or invalid origin. Configure SCRIPT_ROUTER_ORIGIN or SCRIPT_ROUTER_ALLOWED_ORIGINS.", status)
			return
		}
		// Never mutate the cached file or reuse the rendered body across hosts.
		content = bytes.Replace(content, marker, []byte(origin), 1)
	}
	_, _ = w.Write(content)
}

// 获取文件内容，如果缓存中不存在，则从磁盘读取
func getFileContent(filePath string) ([]byte, error) {
	if content, ok := fileCache.Load(filePath); ok {
		return content.([]byte), nil
	}

	fileContent, err := os.ReadFile(filePath)
	if err != nil {
		return nil, err
	}

	fileCache.Store(filePath, fileContent)
	return fileContent, nil
}

// 处理请求
func handleRequest(w http.ResponseWriter, r *http.Request) {
	w.Header().Add("Vary", "User-Agent")
	requestSource := getRequestSource(r)

	if hasParentPathSegment(r.URL.Path) {
		w.WriteHeader(http.StatusBadRequest)
		fmt.Fprint(w, "Invalid path")
		return
	}

	cleanPath := path.Clean(r.URL.Path)

	switch requestSource {
	case "curl", "wget":
		scriptPath, scriptName := scriptTarget(cleanPath, "index.sh")
		scriptContent, err := getFileContent(scriptPath)
		if err != nil {
			w.WriteHeader(http.StatusNotFound)
			fmt.Fprint(w, "File Not Found")
			return
		}
		w.Header().Set("Content-Type", "application/octet-stream")
		w.Header().Set("Content-Disposition", mime.FormatMediaType("attachment", map[string]string{"filename": scriptName}))
		if scriptName == "index.sh" || scriptName == "main.bash" {
			writeTemplate(w, r, scriptContent)
			return
		}
		_, _ = w.Write(scriptContent)
	case "powershell":
		scriptPath, _ := scriptTarget(cleanPath, "index.ps1")
		content, err := getFileContent(scriptPath)
		if err != nil {
			w.WriteHeader(http.StatusNotFound)
			fmt.Fprint(w, "File Not Found")
			return
		}
		w.Header().Set("Content-Type", "text/plain")
		_, _ = w.Write(content)
	default:
		content, err := getFileContent("index.html")
		if err != nil {
			w.WriteHeader(http.StatusInternalServerError)
			fmt.Fprint(w, "Internal Server Error")
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		writeTemplate(w, r, content)
	}
}

func hasParentPathSegment(urlPath string) bool {
	for _, segment := range strings.Split(urlPath, "/") {
		if segment == ".." {
			return true
		}
	}
	return false
}

func scriptTarget(cleanPath, indexFile string) (string, string) {
	scriptName := filepath.Base(cleanPath)
	if cleanPath == "/" || cleanPath == "." {
		scriptName = indexFile
	}
	return filepath.Join("scripts", scriptName), scriptName
}

func getRequestSource(r *http.Request) string {
	agent := strings.ToLower(r.Header.Get("User-Agent"))
	switch {
	case strings.Contains(agent, "curl"):
		return "curl"
	case strings.Contains(agent, "wget"):
		return "wget"
	case strings.Contains(agent, "windowspowershell"), strings.Contains(agent, "powershell"):
		return "powershell"
	default:
		return "browser"
	}
}

func main() {
	var addr string
	flag.StringVar(&addr, "addr", "0.0.0.0:28789", "server address")
	flag.Parse()

	mux := http.NewServeMux()
	mux.HandleFunc("/", handleRequest)

	srv := &http.Server{
		Addr:         addr,
		Handler:      mux,
		ReadTimeout:  5 * time.Second,
		WriteTimeout: 10 * time.Second,
		IdleTimeout:  120 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	go func() {
		log.Printf("Server is listening on %s\n", addr)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("ListenAndServe error: %v", err)
		}
	}()

	<-ctx.Done()
	log.Println("Shutting down server...")

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	if err := srv.Shutdown(shutdownCtx); err != nil {
		log.Fatalf("Server forced to shutdown: %v", err)
	}
	log.Println("Server exiting")
}
