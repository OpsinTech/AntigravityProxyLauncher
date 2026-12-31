package config

import (
	"encoding/json"
	"log"
	"net"
	"net/url"
	"os"
	"strconv"
	"strings"

	"github.com/KevinLiangX/AntigravityProxyLauncher/mitm_proxy/provider"
)

// GeminiBuiltinProviderID is the special target_provider_id that routes the request
// to the app's built-in Gemini backend (passthrough with model substitution).
// The request keeps the original Google authentication and Gemini wrapped format;
// no third-party provider config or API key is required.
const GeminiBuiltinProviderID = "gemini_builtin"

// removedLLMRouterTargetID is the retired LLMRouter virtual provider ID.
// Old config files may still contain routing rules targeting it; those rules
// are skipped so requests fall through to direct model/provider matching.
const removedLLMRouterTargetID = "llm_router"

// ProviderEntry describes a single AI provider for routing configuration.
type ProviderEntry struct {
	ID          string            `json:"id"`
	Name        string            `json:"name"`
	Type        string            `json:"type"`
	Enabled     bool              `json:"enabled"`
	ApiEndpoint string            `json:"api_endpoint"`
	ApiKey      string            `json:"api_key"`
	Models      []string          `json:"models"`
	Options     map[string]string `json:"options,omitempty"`
}

// RoutingRule maps a source model to a fixed target provider+model.
type RoutingRule struct {
	SourceModelPattern string `json:"source_model_pattern"`
	SourceType         string `json:"source_type,omitempty"`
	TargetModel        string `json:"target_model"`
	TargetProviderID   string `json:"target_provider_id"`
	Enabled            bool   `json:"enabled"`
	Priority           int    `json:"priority,omitempty"`
	// Options carries per-rule knobs. The context-window keys
	// ("context_window", "max_output_tokens") make the client's model catalog
	// advertise the routed model's real window; see handler/model_window.go.
	Options map[string]string `json:"options,omitempty"`
}

// ModelRouting holds the complete routing configuration.
type ModelRouting struct {
	Version   string          `json:"version"`
	Providers []ProviderEntry `json:"providers"`
	Rules     []RoutingRule   `json:"routing_rules"`
}

// RoutingConfig holds routing rules and provider entries for handler usage.
type RoutingConfig struct {
	Rules     []RoutingRule
	Providers []ProviderEntry
}

// FindMatchingRule finds the first enabled rule matching the given model name and optional source type.
// If sourceType is non-empty, only rules with a matching source_type (or empty source_type as wildcard) are considered.
// Matches by exact model name first, then by source_model_pattern substring.
func (c *RoutingConfig) FindMatchingRule(model string, sourceType string) *RoutingRule {
	modelLower := strings.ToLower(model)
	// First pass: exact match on model name (enabled only, filtered by source_type)
	for i := range c.Rules {
		if c.Rules[i].SourceModelPattern == "" {
			continue
		}
		if !c.Rules[i].Enabled {
			continue
		}
		if c.Rules[i].TargetProviderID == removedLLMRouterTargetID {
			continue
		}
		if !ruleMatchesSourceType(c.Rules[i], sourceType) {
			continue
		}
		if strings.ToLower(c.Rules[i].SourceModelPattern) == modelLower {
			return &c.Rules[i]
		}
	}
	// Second pass: substring match (enabled only, filtered by source_type)
	for i := range c.Rules {
		if c.Rules[i].SourceModelPattern == "" {
			continue
		}
		if !c.Rules[i].Enabled {
			continue
		}
		if c.Rules[i].TargetProviderID == removedLLMRouterTargetID {
			continue
		}
		if !ruleMatchesSourceType(c.Rules[i], sourceType) {
			continue
		}
		if strings.Contains(modelLower, strings.ToLower(c.Rules[i].SourceModelPattern)) {
			return &c.Rules[i]
		}
	}
	return nil
}

// ruleMatchesSourceType returns true if the rule should be considered for the given source type.
// A rule with empty SourceType acts as a wildcard and matches any source type.
// A rule with a non-empty SourceType only matches when sourceType equals it exactly.
func ruleMatchesSourceType(rule RoutingRule, sourceType string) bool {
	if sourceType == "" {
		return true // No source type filter requested, match all
	}
	if rule.SourceType == "" {
		return true // Rule has no source_type restriction, act as wildcard
	}
	return rule.SourceType == sourceType
}

// GetProvider returns a ProviderEntry by ID (only if enabled).
// When multiple entries share the same ID (different ecosystems), prefers the one with ApiKey.
func (c *RoutingConfig) GetProvider(providerID string) *ProviderEntry {
	var best *ProviderEntry
	for i := range c.Providers {
		if c.Providers[i].ID == providerID && c.Providers[i].Enabled {
			if best == nil || (c.Providers[i].ApiKey != "" && best.ApiKey == "") {
				best = &c.Providers[i]
			}
		}
	}
	return best
}

// EnabledRules returns only enabled rules.
func (c *RoutingConfig) EnabledRules() []RoutingRule {
	var result []RoutingRule
	for _, r := range c.Rules {
		if r.Enabled {
			result = append(result, r)
		}
	}
	return result
}

// EnabledProviders returns only enabled providers.
func (c *RoutingConfig) EnabledProviders() []ProviderEntry {
	var result []ProviderEntry
	for _, p := range c.Providers {
		if p.Enabled {
			result = append(result, p)
		}
	}
	return result
}

// ToProviderConfigs converts enabled routing provider entries to provider.ProviderConfig list.
func (m *ModelRouting) ToProviderConfigs() []provider.ProviderConfig {
	configs := make([]provider.ProviderConfig, 0, len(m.Providers))
	for _, p := range m.Providers {
		if !p.Enabled {
			continue
		}
		configs = append(configs, provider.ProviderConfig{
			ID:          p.ID,
			Name:        p.Name,
			Type:        p.Type,
			ApiEndpoint: p.ApiEndpoint,
			ApiKey:      p.ApiKey,
			Models:      p.Models,
			Options:     p.Options,
		})
	}
	return configs
}

// ToHandlerRoutingConfig converts to a RoutingConfig for use by handlers.
func (m *ModelRouting) ToHandlerRoutingConfig() RoutingConfig {
	return RoutingConfig{
		Rules:     m.Rules,
		Providers: m.Providers,
	}
}

// LoadModelRouting loads model routing configuration from ~/.config/antigravity/model_routing.json
func LoadModelRouting() *ModelRouting {
	home, err := os.UserHomeDir()
	if err != nil {
		log.Println("[Config] Cannot get home dir")
		return &ModelRouting{}
	}

	configPath := home + "/.config/antigravity/model_routing.json"
	routing := &ModelRouting{}

	data, err := os.ReadFile(configPath)
	if err != nil {
		log.Printf("[Config] Cannot read model routing config at %s: %v", configPath, err)
		return routing
	}

	if err := json.Unmarshal(data, routing); err != nil {
		log.Printf("[Config] Failed to parse model routing config: %v", err)
		return &ModelRouting{}
	}

	log.Printf("[Config] Loaded model routing: %d providers, %d rules",
		len(routing.Providers), len(routing.Rules))
	return routing
}

// UpstreamProxy is the egress proxy every upstream request is dialed through.
// The gateway used to assume SOCKS5 unconditionally, so a config with
// "type": "http" looked valid in the UI but failed at dial time.
type UpstreamProxy struct {
	Type string
	Host string
	Port int
}

// Address returns host:port suitable for a dialer.
func (p UpstreamProxy) Address() string {
	return net.JoinHostPort(p.Host, strconv.Itoa(p.Port))
}

func defaultUpstreamProxy() UpstreamProxy {
	return UpstreamProxy{Type: "socks5", Host: "127.0.0.1", Port: 7897}
}

// proxyConfigPath resolves proxy_config.json the same way for every reader.
func proxyConfigPath() string {
	if configPath := os.Getenv("PROXY_CONFIG"); configPath != "" {
		return configPath
	}
	if configPath := os.Getenv("ANTIGRAVITY_CONFIG"); configPath != "" {
		return configPath
	}
	home, _ := os.UserHomeDir()
	return home + "/.config/antigravity/proxy_config.json"
}

// LoadUpstreamProxy resolves the egress endpoint. Priority:
//  1. UPSTREAM_PROXY="type://host:port" (set by the launcher)
//  2. SOCKS5_PROXY="host:port" (legacy launcher env, SOCKS5 implied)
//  3. proxy_config.json proxy.{type,host,port}
//  4. built-in default (socks5 127.0.0.1:7897)
func LoadUpstreamProxy() UpstreamProxy {
	if raw := strings.TrimSpace(os.Getenv("UPSTREAM_PROXY")); raw != "" {
		if p, ok := parseUpstreamProxy(raw); ok {
			return p
		}
		log.Printf("[Config] Ignoring invalid UPSTREAM_PROXY=%q", raw)
	}
	if raw := strings.TrimSpace(os.Getenv("SOCKS5_PROXY")); raw != "" {
		if p, ok := parseUpstreamProxy(raw); ok {
			p.Type = "socks5"
			return p
		}
	}

	data, err := os.ReadFile(proxyConfigPath())
	if err != nil {
		return defaultUpstreamProxy()
	}

	var cfg struct {
		Proxy struct {
			Type string `json:"type"`
			Host string `json:"host"`
			Port int    `json:"port"`
		} `json:"proxy"`
	}
	if err := json.Unmarshal(data, &cfg); err != nil {
		return defaultUpstreamProxy()
	}

	resolved := defaultUpstreamProxy()
	if host := strings.TrimSpace(cfg.Proxy.Host); host != "" {
		resolved.Host = host
	}
	if cfg.Proxy.Port >= 1 && cfg.Proxy.Port <= 65535 {
		resolved.Port = cfg.Proxy.Port
	}
	if typ := normalizeProxyType(cfg.Proxy.Type); typ != "" {
		resolved.Type = typ
	}
	return resolved
}

// normalizeProxyType maps config/env spellings onto the two transports the
// gateway actually implements: SOCKS5 and HTTP(S).
func normalizeProxyType(raw string) string {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "socks", "socks5", "socks5h":
		return "socks5"
	case "http":
		return "http"
	case "https":
		return "https"
	default:
		return ""
	}
}

// parseUpstreamProxy accepts "type://host:port" or a bare "host:port"
// (interpreted as SOCKS5).
func parseUpstreamProxy(raw string) (UpstreamProxy, bool) {
	raw = strings.TrimSpace(raw)
	if !strings.Contains(raw, "://") {
		raw = "socks5://" + raw
	}

	u, err := url.Parse(raw)
	if err != nil {
		return UpstreamProxy{}, false
	}
	proxyType := normalizeProxyType(u.Scheme)
	host := u.Hostname()
	port, portErr := strconv.Atoi(u.Port())
	if proxyType == "" || host == "" || portErr != nil || port < 1 || port > 65535 {
		return UpstreamProxy{}, false
	}
	return UpstreamProxy{Type: proxyType, Host: host, Port: port}, true
}

// IsModelRoutingEnabled checks proxy_config.json for mitm.model_routing_enabled.
func IsModelRoutingEnabled() bool {
	configPath := proxyConfigPath()

	data, err := os.ReadFile(configPath)
	if err != nil {
		log.Printf("[Config] Cannot read proxy_config at %s, defaulting to passthrough", configPath)
		return false
	}

	var cfg struct {
		Mitm struct {
			ModelRoutingEnabled *bool `json:"model_routing_enabled"`
		} `json:"mitm"`
	}
	if err := json.Unmarshal(data, &cfg); err != nil {
		// 解析失败必须按"未启用"处理：以前返回 true，会让网关在配置损坏时
		// 仍然宣称自己在做映射，排查时看到的是"映射开着但没有任何改写"。
		log.Printf("[Config] proxy_config parse failed at %s, defaulting to passthrough: %v", configPath, err)
		return false
	}

	if cfg.Mitm.ModelRoutingEnabled != nil {
		return *cfg.Mitm.ModelRoutingEnabled
	}
	return false
}

// LoadMitmHosts loads custom MITM host list from proxy_config.json (mitm.hosts field).
// Returns nil if not configured — caller should use defaults.
func LoadMitmHosts() []string {
	configPath := proxyConfigPath()

	data, err := os.ReadFile(configPath)
	if err != nil {
		return nil
	}

	var cfg struct {
		Mitm struct {
			Hosts []string `json:"hosts"`
		} `json:"mitm"`
	}
	if err := json.Unmarshal(data, &cfg); err != nil {
		return nil
	}
	return cfg.Mitm.Hosts
}
