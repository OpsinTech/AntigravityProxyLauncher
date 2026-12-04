package main

import (
	"log"
	"net/http"
	"sync"
	"time"

	"github.com/elazarl/goproxy"
)

// installUpstreamObservation 给「goproxy 自己转发的请求」加一层可归因的观测。
//
// 为什么不能直接包 transport：goproxy v1.8.4 的 `ProxyHttpServer.Tr` 字段类型是
// 具体的 `*http.Transport`，没有 RoundTripper 接口好插桩。所以改从 goproxy 的
// 钩子侧观测：
//
//   - 注册在**最后**的 OnRequest 只会在「没有任何业务 handler 命中」时执行，
//     也就是真正交给 goproxy 转发的那批请求（如 MITM 域名下的非 API 路径、
//     遥测、静态资源）——这恰好就是会打印
//     「Cannot read response from mitm'd server: timeout awaiting response headers」
//     的那批；
//   - 每个这样的请求挂一个计时器：成功返回则记录慢请求耗时，超过头部等待上限
//     则主动打一条带 host/path/上限的日志。
//
// 原来那条 warn 只有 `[088]` 和一个错误文案，既不知道是哪条 host，也不知道等了
// 多久、上限多少，线上根本无法定位是"出口链路慢"还是"上游真的不回"。
func installUpstreamObservation(proxy *goproxy.ProxyHttpServer, headerTimeout time.Duration) {
	proxy.OnRequest().DoFunc(func(req *http.Request, ctx *goproxy.ProxyCtx) (*http.Request, *http.Response) {
		target := describeTarget(req)
		flight := &inflightRequest{start: time.Now(), done: make(chan struct{})}
		ctx.UserData = flight

		go func() {
			timer := time.NewTimer(headerTimeout)
			defer timer.Stop()
			select {
			case <-flight.done:
				if elapsed := time.Since(flight.start); elapsed >= slowPassthroughHeaders {
					log.Printf("[Upstream] slow headers %s took %v（goproxy 转发路径）",
						target, elapsed.Round(time.Millisecond))
				}
			case <-timer.C:
				log.Printf("[Upstream] HEADER TIMEOUT %s 超过 %v 仍未返回响应头；"+
					"goproxy 会中断这条请求并打印 \"Cannot read response from mitm'd server\"。"+
					"可用 %s 调大上限，或检查出口代理链路。",
					target, headerTimeout, headerTimeoutEnvKey)
			}
		}()

		return req, nil
	})

	proxy.OnResponse().DoFunc(func(resp *http.Response, ctx *goproxy.ProxyCtx) *http.Response {
		if flight, ok := ctx.UserData.(*inflightRequest); ok {
			flight.finish()
			ctx.UserData = nil
		}
		return resp
	})
}

// slowPassthroughHeaders 是「最终成功但慢得值得记一笔」的阈值。
// 这段等待等价于上游 prefill 延迟，十几秒在大 history 下是正常的。
const slowPassthroughHeaders = 10 * time.Second

type inflightRequest struct {
	start time.Time
	done  chan struct{}
	once  sync.Once
}

func (f *inflightRequest) finish() {
	f.once.Do(func() { close(f.done) })
}
