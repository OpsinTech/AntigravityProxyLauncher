package main

import (
	"context"
	"log"
	"net"
	"os"
	"strings"
	"time"
)

// Upstream network telemetry.
//
// The failure that matters here looks like a healthy proxy in its own logs: the
// dial succeeds, TLS succeeds, the request goes out, and the body then dies
// minutes later. Nothing in the gateway used to record how slow the path
// actually was, so "the network is bad" left no evidence. These helpers make the
// egress leg measurable:
//
//	[Net] dial daily-cloudcode-pa.googleapis.com:443 via socks5 127.0.0.1:7897 took 421ms
//	[Net] dial ... slow: 4.312s (socks5 127.0.0.1:7897)
//	[Net] dial ... failed after 10.001s: socks5 dial ...: context deadline exceeded
//
// Slow thresholds: anything past netSlowDialWarn is logged even when the dial
// eventually succeeds, because a 4s SOCKS5 handshake is the same weak link that
// later shows up as a stalled SSE stream. Set MITM_DEBUG=true to log every dial.

const netSlowDialWarn = 2 * time.Second

// timedDialContext wraps a dialer so each attempt reports its own latency.
// inner is the real dial function (SOCKS5 or direct); label names the path.
func timedDialContext(label string, inner func(ctx context.Context, network, addr string) (net.Conn, error)) func(ctx context.Context, network, addr string) (net.Conn, error) {
	return func(ctx context.Context, network, addr string) (net.Conn, error) {
		start := time.Now()
		conn, err := inner(ctx, network, addr)
		elapsed := time.Since(start)
		switch {
		case err != nil:
			log.Printf("[Net] dial %s via %s failed after %v: %v", addr, label, elapsed.Round(time.Millisecond), err)
		case elapsed >= netSlowDialWarn:
			log.Printf("[Net] dial %s via %s slow: %v", addr, label, elapsed.Round(time.Millisecond))
		case os.Getenv("MITM_DEBUG") == "true":
			log.Printf("[Net] dial %s via %s took %v", addr, label, elapsed.Round(time.Millisecond))
		}
		return conn, err
	}
}

// upstreamLabel renders the configured egress path for log lines.
func upstreamLabel(proxyType, addr string) string {
	if strings.TrimSpace(proxyType) == "" || strings.TrimSpace(addr) == "" {
		return "direct"
	}
	return proxyType + " " + addr
}
