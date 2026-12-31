package config

import "testing"

func TestFindMatchingRuleSkipsRetiredLLMRouterRules(t *testing.T) {
	rc := &RoutingConfig{
		Rules: []RoutingRule{
			{SourceModelPattern: "claude-sonnet-5-5", TargetProviderID: "llm_router", Enabled: true},
			{SourceModelPattern: "claude-sonnet-5-5", TargetProviderID: "codebuddy", TargetModel: "deepseek-v4-flash", Enabled: true},
		},
	}

	rule := rc.FindMatchingRule("claude-sonnet-5-5", "anthropic")
	if rule == nil || rule.TargetProviderID != "codebuddy" {
		t.Fatalf("应跳过已下线的 llm_router 规则并命中紧随其后的固定目标规则，实际 %+v", rule)
	}
}

func TestFindMatchingRuleOnlyRetiredRouterRuleReturnsNil(t *testing.T) {
	rc := &RoutingConfig{
		Rules: []RoutingRule{
			{SourceModelPattern: "claude-sonnet-5-5", TargetProviderID: "llm_router", Enabled: true},
		},
	}

	if rule := rc.FindMatchingRule("claude-sonnet-5-5", "anthropic"); rule != nil {
		t.Fatalf("只指向已下线 llm_router 的规则应被忽略，实际 %+v", rule)
	}
}
