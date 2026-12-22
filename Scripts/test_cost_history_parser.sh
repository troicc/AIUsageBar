#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
MODULE_CACHE="$TMP/module-cache"
mkdir -p "$MODULE_CACHE"

cp "$ROOT/Scripts/cost_history_parser_regression.swift" "$TMP/main.swift"
swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/CostHistoryPayload.swift" \
  "$TMP/main.swift" \
  -o "$TMP/cost-history-regression"
"$TMP/cost-history-regression"

cp "$ROOT/Scripts/quota_trend_store_regression.swift" "$TMP/main.swift"
swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/LocalQuotaTrendStore.swift" \
  "$TMP/main.swift" \
  -o "$TMP/quota-trend-regression"
"$TMP/quota-trend-regression"

cp "$ROOT/Scripts/reset_description_regression.swift" "$TMP/main.swift"
swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$TMP/main.swift" \
  -o "$TMP/reset-description-regression"
"$TMP/reset-description-regression"

cp "$ROOT/Scripts/local_spend_history_regression.swift" "$TMP/main.swift"
swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/ProviderFinance.swift" \
  "$ROOT/Sources/AIUsageBar/LocalSpendHistoryStore.swift" \
  "$TMP/main.swift" \
  -o "$TMP/local-spend-regression"
"$TMP/local-spend-regression"

cp "$ROOT/Scripts/token_history_store_regression.swift" "$TMP/main.swift"
swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/CostHistoryPayload.swift" \
  "$ROOT/Sources/AIUsageBar/LocalTokenHistoryStore.swift" \
  "$TMP/main.swift" \
  -o "$TMP/token-history-regression"
"$TMP/token-history-regression"

cp "$ROOT/Scripts/model_attribution_regression.swift" "$TMP/main.swift"
swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/CostHistoryPayload.swift" \
  "$ROOT/Sources/AIUsageBar/LocalTokenHistoryStore.swift" \
  "$TMP/main.swift" \
  -o "$TMP/model-attribution-regression"
"$TMP/model-attribution-regression"

swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/CostHistoryPayload.swift" \
  "$ROOT/Sources/AIUsageBar/CurrencyDisplay.swift" \
  "$ROOT/Scripts/usage_value_regression.swift" \
  -o "$TMP/usage-value-regression"
"$TMP/usage-value-regression"

swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/SubscriptionTiming.swift" \
  "$ROOT/Scripts/subscription_timing_regression.swift" \
  -o "$TMP/subscription-timing-regression"
"$TMP/subscription-timing-regression"

swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaHistory.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaInsights.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaForecast.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaAllowance.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeAccountUsage.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeCloudCredit.swift" \
  "$ROOT/Scripts/claude_quota_history_regression.swift" \
  -o "$TMP/claude-quota-history-regression"
"$TMP/claude-quota-history-regression"

swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaHistory.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaInsights.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaForecast.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaAllowance.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaTrendFacts.swift" \
  "$ROOT/Scripts/quota_trend_facts_regression.swift" \
  -parse-as-library \
  -o "$TMP/quota-trend-facts-regression"
"$TMP/quota-trend-facts-regression"

swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaHistory.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaInsights.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaForecast.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaAllowance.swift" \
  "$ROOT/Scripts/quota_forecast_regression.swift" \
  -parse-as-library \
  -o "$TMP/quota-forecast-regression"
"$TMP/quota-forecast-regression"

cp "$ROOT/Scripts/refresh_diagnostics_regression.swift" "$TMP/main.swift"
swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaHistory.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaInsights.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaForecast.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaAllowance.swift" \
  "$ROOT/Sources/AIUsageBar/RefreshDiagnosticsLog.swift" \
  "$TMP/main.swift" \
  -o "$TMP/refresh-diagnostics-regression"
"$TMP/refresh-diagnostics-regression"

cp "$ROOT/Scripts/system_proxy_environment_regression.swift" "$TMP/main.swift"
swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/SystemProxyEnvironment.swift" \
  "$TMP/main.swift" \
  -o "$TMP/system-proxy-environment-regression"
"$TMP/system-proxy-environment-regression"

cp "$ROOT/Scripts/refresh_schedule_regression.swift" "$TMP/main.swift"
swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/LaunchAtLoginController.swift" \
  "$ROOT/Sources/AIUsageBar/Preferences.swift" \
  "$TMP/main.swift" \
  -o "$TMP/refresh-schedule-regression"
"$TMP/refresh-schedule-regression"

cp "$ROOT/Scripts/antigravity_local_usage_regression.swift" "$TMP/main.swift"
swiftc -module-cache-path "$MODULE_CACHE" \
  "$ROOT/Sources/AIUsageBar/Models.swift" \
  "$ROOT/Sources/AIUsageBar/Formatting.swift" \
  "$ROOT/Sources/AIUsageBar/JSONHelpers.swift" \
  "$ROOT"/Sources/AIUsageBar/L10n*.swift \
  "$ROOT/Sources/AIUsageBar/CostHistoryPayload.swift" \
  "$ROOT/Sources/AIUsageBar/CurrencyDisplay.swift" \
  "$ROOT/Sources/AIUsageBar/ProviderFinance.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaHistory.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeQuotaInsights.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaForecast.swift" \
  "$ROOT/Sources/AIUsageBar/QuotaAllowance.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeAccountUsage.swift" \
  "$ROOT/Sources/AIUsageBar/ClaudeCloudCredit.swift" \
  "$ROOT/Sources/AIUsageBar/SubscriptionTiming.swift" \
  "$ROOT/Sources/AIUsageBar/DashboardModels.swift" \
  "$ROOT/Sources/AIUsageBar/DashboardParser.swift" \
  "$ROOT/Sources/AIUsageBar/LocalTokenHistoryStore.swift" \
  "$ROOT/Sources/AIUsageBar/AntigravityProtoReader.swift" \
  "$ROOT/Sources/AIUsageBar/AntigravityLocalUsage.swift" \
  "$ROOT/Sources/AIUsageBar/ProviderActivity.swift" \
  "$ROOT/Sources/AIUsageBar/SystemProxyEnvironment.swift" \
  "$ROOT/Sources/AIUsageBar/LaunchAtLoginController.swift" \
  "$ROOT/Sources/AIUsageBar/Preferences.swift" \
  "$ROOT/Sources/AIUsageBar/LegacyMigration.swift" \
  "$ROOT/Sources/AIUsageBar/ProviderAuthentication.swift" \
  "$ROOT/Sources/AIUsageBar/ProviderConfigStore.swift" \
  "$ROOT/Sources/AIUsageBar/AntigravityCLIIdentity.swift" \
  "$ROOT/Sources/AIUsageBar/CLIClient.swift" \
  "$TMP/main.swift" \
  -o "$TMP/antigravity-local-usage-regression"
"$TMP/antigravity-local-usage-regression"

# The engine's model of the terminal screen lives in a patch: take it from there.
git init -q "$TMP/engine-screen"
git -C "$TMP/engine-screen" apply \
  --include='Sources/CodexBarCore/Providers/Claude/ClaudeTerminalScreen.swift' \
  "$ROOT/Patches/EngineClaudeUsageScreen.patch"
cp "$ROOT/Scripts/claude_terminal_screen_regression.swift" "$TMP/main.swift"
swiftc -module-cache-path "$MODULE_CACHE" \
  "$TMP/engine-screen/Sources/CodexBarCore/Providers/Claude/ClaudeTerminalScreen.swift" \
  "$TMP/main.swift" \
  -o "$TMP/claude-terminal-screen-regression"
"$TMP/claude-terminal-screen-regression"
