param(
  [string]$ProjectRef = "vijprnklytybngmizkje",
  [switch]$SkipTests,
  [switch]$SkipWeb,
  [switch]$SkipSupabase
)

$ErrorActionPreference = "Stop"

Write-Host "==> 1. Bundle owner-assistant Edge Function" -ForegroundColor Cyan
npx --yes esbuild supabase/functions/owner-assistant/index.ts `
  --bundle --format=esm --external:npm:* --external:jsr:* `
  --outfile=.claude/bundle/index.ts

if (-not $SkipTests) {
  Write-Host "==> 2. Run Edge Function tests" -ForegroundColor Cyan
  node --test supabase/functions/owner-assistant/*_test.ts supabase/functions/owner-assistant/llm/*_test.ts

  if (Test-Path ".claude/sqlrun/run.mjs") {
    Write-Host "==> 3. Run SQL tests" -ForegroundColor Cyan
    node .claude/sqlrun/run.mjs database/tests/98_assistant.sql database/tests/96_admin.sql
  }

  Write-Host "==> 4. Run Flutter assistant & contract tests" -ForegroundColor Cyan
  flutter test --no-pub test/features/assistant test/database_error_codes_test.dart test/features/database_contract_test.dart
}

if (-not $SkipSupabase) {
  $supabaseCmd = Get-Command supabase -ErrorAction SilentlyContinue
  if ($supabaseCmd) {
    Write-Host "==> 5. Deploy Edge Functions to Supabase ($ProjectRef)" -ForegroundColor Cyan
    supabase functions deploy owner-assistant --project-ref $ProjectRef --use-api
    supabase functions deploy send-owner-push --project-ref $ProjectRef --use-api
  } else {
    Write-Warning "Supabase CLI not found in PATH. Bundle is ready at .claude/bundle/index.ts for Supabase Dashboard deploy."
  }
}

if (-not $SkipWeb) {
  if (-not (Test-Path "env.json")) {
    throw "Missing env.json for Flutter web build."
  }
  Write-Host "==> 6. Build Flutter Web & deploy Firebase Hosting" -ForegroundColor Cyan
  flutter build web --release --dart-define-from-file=env.json --no-pub
  firebase deploy --only hosting
}

Write-Host "==> Done!" -ForegroundColor Green
