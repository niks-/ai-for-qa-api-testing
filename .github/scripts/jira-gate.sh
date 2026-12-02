#!/usr/bin/env bash
# Jira gate для щотижневої регресії.
#
# 1. Перевіряє, що задано JIRA_EMAIL і JIRA_API_TOKEN (без них — помилка, а не тихий пропуск).
# 2. Перевіряє справжній вхід через /rest/api/3/myself: Jira може відповісти анонімно
#    (200 і 0 тікетів на пошук), тож без підтвердженого акаунта gate падає.
# 3. Шукає тікети через /rest/api/3/search/jql і пише їх з посиланнями в summary запуску.
# 4. Виставляє output has_tickets=true|false.
#
# Обов'язкові змінні: JIRA_BASE_URL, JIRA_JQL, JIRA_EMAIL, JIRA_API_TOKEN.
set -euo pipefail

: "${JIRA_BASE_URL:?JIRA_BASE_URL не задано}"
: "${JIRA_JQL:?JIRA_JQL не задано}"
JIRA_BASE_URL="${JIRA_BASE_URL%/}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
OUTPUT="${GITHUB_OUTPUT:-/dev/null}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() {
  echo "::error title=Jira gate::$1"
  { echo "### ❌ Jira gate"; echo; echo "$1"; } >> "$SUMMARY"
  echo "has_tickets=false" >> "$OUTPUT"
  exit 1
}

# --- 1. Секрети -------------------------------------------------------------
missing=()
[[ -n "${JIRA_EMAIL:-}" ]] || missing+=("JIRA_EMAIL")
[[ -n "${JIRA_API_TOKEN:-}" ]] || missing+=("JIRA_API_TOKEN")
if (( ${#missing[@]} )); then
  fail "Не задано секрет(и): ${missing[*]}. Додайте їх у Settings → Secrets and variables → Actions. Без них щотижнева регресія не може перевірити Jira."
fi

jira() { # jira <output-file> <curl args...> → друкує HTTP-код
  local out="$1"; shift
  curl -sS -o "$out" -w '%{http_code}' --max-time 30 \
    -u "${JIRA_EMAIL}:${JIRA_API_TOKEN}" -H 'Accept: application/json' "$@"
}

# --- 2. Справжній вхід ------------------------------------------------------
code="$(jira "$TMP/myself.json" "$JIRA_BASE_URL/rest/api/3/myself")" \
  || fail "Не вдалося з'єднатися з $JIRA_BASE_URL."
if [[ "$code" != "200" ]]; then
  fail "/rest/api/3/myself повернув HTTP $code — вхід у Jira не виконано. Перевірте JIRA_EMAIL і JIRA_API_TOKEN (токен має належати акаунту з JIRA_EMAIL)."
fi
account_id="$(jq -r '.accountId // empty' "$TMP/myself.json" 2>/dev/null || true)"
account_type="$(jq -r '.accountType // empty' "$TMP/myself.json" 2>/dev/null || true)"
display_name="$(jq -r '.displayName // empty' "$TMP/myself.json" 2>/dev/null || true)"
account_email="$(jq -r '.emailAddress // empty' "$TMP/myself.json" 2>/dev/null || true)"
if [[ -z "$account_id" || "$account_type" != "atlassian" ]]; then
  fail "/rest/api/3/myself не підтвердив вхід (accountId='${account_id}', accountType='${account_type}'). Схоже на анонімну відповідь — пошуку тікетів не можна довіряти."
fi
if [[ -n "$account_email" && "${account_email,,}" != "${JIRA_EMAIL,,}" ]]; then
  fail "Токен належить іншому акаунту, ніж вказано в JIRA_EMAIL."
fi

# --- 3. Пошук тікетів -------------------------------------------------------
body="$(jq -n --arg jql "$JIRA_JQL" '{jql: $jql, fields: ["summary", "status"], maxResults: 100}')"
code="$(jira "$TMP/search.json" -X POST -H 'Content-Type: application/json' \
  --data "$body" "$JIRA_BASE_URL/rest/api/3/search/jql")" \
  || fail "Не вдалося виконати пошук у $JIRA_BASE_URL."
if [[ "$code" != "200" ]]; then
  details="$(jq -r '[(.errorMessages // [])[], ((.errors // {}) | to_entries[] | "\(.key): \(.value)")] | join("; ")' "$TMP/search.json" 2>/dev/null || true)"
  fail "/rest/api/3/search/jql повернув HTTP $code. ${details}"
fi
count="$(jq '.issues | length' "$TMP/search.json")"
more=""
[[ "$(jq -r '.isLast // true' "$TMP/search.json")" == "true" ]] || more=" (показано перші 100)"

# --- 4. Summary і output ----------------------------------------------------
{
  echo "### Jira gate"
  echo
  echo "- Вхід: **${display_name}** (\`${account_id}\`)"
  echo "- JQL: \`${JIRA_JQL}\`"
  echo "- Знайдено тікетів: **${count}**${more}"
  echo
  if (( count > 0 )); then
    echo "| Тікет | Summary | Статус |"
    echo "|---|---|---|"
    jq -r --arg base "$JIRA_BASE_URL" '.issues[] |
      "| [\(.key)](\($base)/browse/\(.key)) | \(.fields.summary | gsub("\\|"; "\\|")) | \(.fields.status.name) |"' \
      "$TMP/search.json"
    echo
    echo "✅ Регресія запускається."
  else
    echo "⏭️ Тікетів, готових до QA, немає — регресію пропущено."
  fi
} >> "$SUMMARY"

if (( count > 0 )); then
  echo "has_tickets=true" >> "$OUTPUT"
  echo "Jira gate: знайдено ${count} тікет(ів) — запускаю регресію."
else
  echo "has_tickets=false" >> "$OUTPUT"
  echo "::notice title=Jira gate::Тікетів за JQL немає — регресію пропущено."
fi
