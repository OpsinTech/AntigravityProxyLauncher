package main

import (
	"context"
	"errors"
	"log"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"
)

// observingTransport 包在真正的出站 transport 外面，只为一件事：
// 让"上游什么时候慢、慢在哪、慢多久、是不是客户端先跑了"变成可读的日志。
//
// 起因是一条几乎无法行动的日志：
//
//	WARN: Cannot read response from mitm'd server net/http: timeout awaiting response headers
//
// 它来自 goproxy 内部的 ctx.RoundTrip 失败分支，既没有 host 也没有耗时，
// 而它的后果并不轻——goproxy 会直接 `return false`，客户端拿到的是一个断掉的
// 响应。规模化排查时，"哪条 host、等了多久、超时上限多少"是最关键的三件事。
//
// 这里只观测，不改行为：返回值、错误、body 全部原样透传。
type observingTransport struct {
	next http.RoundTripper

	// slowSuccessWarn 是"最终成功但慢得该记一笔"的阈值。
	// 头部等待 = 上游 prefill 延迟：大 history + 几十个 tool 定义时十几秒很正常。
	slowSuccessWarn time.Duration

	// headerTimeout 只用于日志，说明这次超时的上限是多少。
	headerTimeout time.Duration
}

func newObservingTransport(next http.RoundTripper, headerTimeout time.Duration) *observingTransport {
	return &observingTransport{
		next:            next,
		slowSuccessWarn: 10 * time.Second,
		headerTimeout:   headerTimeout,
	}
}

func (t *observingTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	start := time.Now()
	resp, err := t.next.RoundTrip(req)
	elapsed := time.Since(start)

	target := describeTarget(req)

	if err != nil {
		switch {
		case req.Context().Err() == context.Canceled:
			// 客户端（Electron / CLI）主动断开：正常现象，降级为一行 INFO 便于对账
			log.Printf("[Upstream] client canceled %s after %v", target, elapsed.Round(time.Millisecond))
		case isHeaderTimeout(err):
			log.Printf("[Upstream] HEADER TIMEOUT %s after %v (limit %v): 上游未在限制内返回响应头，"+
				"goproxy 会中断本次请求；若反复出现请检查出口代理链路或调大 %s",
				target, elapsed.Round(time.Millisecond), t.headerTimeout, headerTimeoutEnvKey)
		case errors.Is(err, context.DeadlineExceeded):
			log.Printf("[Upstream] DEADLINE %s after %v: %v", target, elapsed.Round(time.Millisecond), err)
		default:
			log.Printf("[Upstream] FAILED %s after %v: %v", target, elapsed.Round(time.Millisecond), err)
		}
		return resp, err
	}

	if elapsed >= t.slowSuccessWarn {
		log.Printf("[Upstream] slow headers %s took %v (%s)", target, elapsed.Round(time.Millisecond), resp.Status)
	}
	return resp, nil
}

// describeTarget 只保留排查需要的部分：方法 + host + 截断后的 path。
// 完整 query 往往带 API key，不打进日志。
func describeTarget(req *http.Request) string {
	if req.URL == nil {
		return req.Method + " <nil-url>"
	}
	path := req.URL.Path
	if len(path) > 60 {
		path = path[:60] + "…"
	}
	host := req.URL.Host
	if host == "" {
		host = req.Host
	}
	if path == "" {
		path = "/"
	}
	return req.Method + " " + host + path
}

// isHeaderTimeout 识别 net/http 的头部等待超时。
// 它没有导出类型，只能靠文案判断；顺带兜住底层 i/o timeout。
func isHeaderTimeout(err error) bool {
	if err == nil {
		return false
	}
	msg := err.Error()
	if strings.Contains(msg, "timeout awaiting response headers") {
		return true
	}
	var netErr interface{ Timeout() bool }
	if errors.As(err, &netErr) && netErr.Timeout() {
		return true
	}
	return false
}

const headerTimeoutEnvKey = "UPSTREAM_HEADER_TIMEOUT_SEC"

// loadHeaderTimeout 读环境变量覆盖头部等待上限，默认 180s。
//
// 为什么默认值从 120s 提到 180s：Gemini 只在第一个 chunk 就绪时才 flush
// 响应头，而"换模型重放整段历史"意味着几十万字节 + 几十个 tool 定义的 prefill，
// 慢出口节点上 120s 会把本来能成的请求判死。上限放宽的代价只是坏路径多等一会，
// 而这条路径本来就是 goproxy 直接中断、客户端要重试的。
func loadHeaderTimeout() time.Duration {
	raw := strings.TrimSpace(os.Getenv(headerTimeoutEnvKey))
	if raw == "" {
		return 180 * time.Second
	}
	secs, err := strconv.Atoi(raw)
	if err != nil || secs <= 0 || secs > 3600 {
		log.Printf("[Config] Ignoring invalid %s=%q (want 1-3600)", headerTimeoutEnvKey, raw)
		return 180 * time.Second
	}
	return time.Duration(secs) * time.Second
}
