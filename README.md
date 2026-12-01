# AI for QA — API testing

API-регресія публічного [Swagger Petstore v3](https://petstore3.swagger.io/)
(`https://petstore3.swagger.io/api/v3`, OpenAPI: [`openapi.json`](https://petstore3.swagger.io/api/v3/openapi.json)).

## Що перевіряється

Колекція `collections/petstore-collection.json` (Postman Collection v2.1) проходить повний життєвий цикл запису `Pet`:

| # | Запит | Ендпоінт | Очікуваний статус (за OpenAPI) |
|---|-------|----------|--------------------------------|
| 1 | Create pet | `POST /pet` | 200 Successful operation |
| 2 | Get pet (after create) | `GET /pet/{petId}` | 200 Successful operation |
| 3 | Update pet | `PUT /pet` | 200 Successful operation |
| 4 | Get pet (after update) | `GET /pet/{petId}` | 200 Successful operation |
| 5 | Delete pet | `DELETE /pet/{petId}` | 200 Pet deleted |
| 6 | Verify deletion | `GET /pet/{petId}` | 404 Pet not found |

У кожному запиті перевіряються:

- **статус** відповіді за документацією;
- **схема** відповіді (JSON Schema, побудована з `components.schemas.Pet`) і `Content-Type: application/json`;
- **узгодженість даних**: `id`, `name`, `status`, `category`, `photoUrls`, `tags` збігаються з тим, що надіслано або збережено на попередньому кроці.

### Тестові дані

- `baseUrl` — змінна колекції.
- `petId` генерується унікальний у pre-request запиту *Create pet* (`Date.now() * 1000 + random`), разом з унікальними `name`, `category`, `tags`. Фіксованих даних немає, тож паралельні або повторні запуски не конфліктують.

### Прибирання

- *Delete pet* видаляє створений запис, *Verify deletion* підтверджує 404.
- Якщо запис після цього все ще існує, *Verify deletion* видаляє його повторно і очищає змінні запуску (`petId`, `createdPet`, `updatedPet`, `petCreated`).
- Якщо попередній запуск обірвався посередині, pre-request колекції видаляє залишений запис перед новим *Create pet*.

## Як запустити

Запити залежать один від одного, тому запускайте **всю колекцію послідовно**, а не окремі запити.

### Postman

1. **Import** → оберіть `collections/petstore-collection.json`.
2. На колекції натисніть **Run** → **Run Petstore v3 — Pet CRUD regression**.

### Newman (командний рядок)

Потрібен [Node.js](https://nodejs.org/) 18+.

```bash
npx newman run collections/petstore-collection.json \
  --reporters cli,junit,json \
  --reporter-junit-export results/junit.xml \
  --reporter-json-export results/run.json
```

HTML-звіт у `reports/`:

```bash
npx -p newman -p newman-reporter-htmlextra newman run collections/petstore-collection.json \
  --reporters cli,htmlextra \
  --reporter-htmlextra-export reports/petstore-report.html
```

Інший стенд можна задати без зміни файлу: `--env-var baseUrl=https://<host>/api/v3`.

### GitHub Actions

Workflow **API regression (Newman)** (`.github/workflows/newman.yml`) має три jobs: `jira-gate` → `newman` → `deploy-report`.

| Запуск | Jira gate | Регресія |
|---|---|---|
| `push` у `main` (зміни в `collections/**`, `.github/scripts/**` або workflow) | не виконується | завжди |
| Вручну: **Actions → API regression (Newman) → Run workflow** | не виконується | завжди |
| Вручну з прапорцем **jira_gate** | виконується | лише якщо gate знайшов тікети |
| Щопонеділка о **07:00 UTC** (`schedule`) | виконується | лише якщо gate знайшов тікети |

#### Jira gate

Скрипт `.github/scripts/jira-gate.sh`:

1. Перевіряє, що задано секрети `JIRA_EMAIL` і `JIRA_API_TOKEN`. Без них **gate падає** (щотижневий запуск червоний), а не пропускає регресію мовчки.
2. Перевіряє справжній вхід через `GET /rest/api/3/myself`: потрібні HTTP 200, `accountId` і `accountType = atlassian`, а email акаунта має збігатися з `JIRA_EMAIL`. Інакше gate падає з явною помилкою — бо Jira може відповісти анонімно (200 і 0 тікетів), і тоді «тікетів немає» було б неправдою.
3. Шукає тікети через `POST /rest/api/3/search/jql` за JQL:

   ```
   project = SCRUM AND labels = "api-testing" AND status = "Ready for QA" ORDER BY key ASC
   ```

4. Пише в **summary запуску** акаунт, JQL і таблицю знайдених тікетів з посиланнями на Jira.
5. Є тікети → регресія запускається; немає → регресію пропущено, запуск зелений з поміткою в summary.

Сайт Jira і JQL задані в `env` workflow (`JIRA_BASE_URL`, `JIRA_JQL`).

#### Секрети

У **Settings → Secrets and variables → Actions** мають бути:

- `JIRA_EMAIL` — email Atlassian-акаунта, якому належить токен;
- `JIRA_API_TOKEN` — API-токен цього акаунта (<https://id.atlassian.com/manage-profile/security/api-tokens>, **Create API token** без scopes).

Задати з терміналу (токен буде запитано інтерактивно й не потрапить в історію команд):

```bash
gh secret set JIRA_EMAIL --repo niks-/ai-for-qa-api-testing
gh secret set JIRA_API_TOKEN --repo niks-/ai-for-qa-api-testing
```

#### Регресія і звіт

1. `newman` запускає колекцію на Node 20 з `newman@6`, репортери `cli`, `json` і `htmlextra`.
2. Завантажує артефакти: `newman-report` (JSON) і `newman-html-report` (HTML).
3. На `main` job **Publish HTML report to GitHub Pages** публікує HTML-звіт через `actions/deploy-pages` — **лише якщо Newman справді відпрацював і створив звіт**, але **навіть коли assertions падають**. Сам job з тестами при цьому лишається червоним.

**Останній звіт:** <https://niks-.github.io/ai-for-qa-api-testing/>

Для публікації в репозиторії має бути ввімкнено **Settings → Pages → Build and deployment → Source: GitHub Actions**.

## Структура

```
.github/workflows/newman.yml   CI: Jira gate, запуск колекції, артефакти, публікація звіту на Pages
.github/scripts/jira-gate.sh   перевірка входу в Jira і пошук тікетів «Ready for QA»
collections/                   Postman-колекція
results/                       машинні результати запусків (junit, json) — не комітяться
reports/                       HTML-звіти — не комітяться
```

## Відомі особливості стенда

Petstore3 — публічний спільний демостенд: дані інших користувачів і періодичні скидання бази можуть впливати на результати. Тому колекція працює лише з власним, щойно створеним записом.
