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

Workflow **API regression (Newman)** (`.github/workflows/newman.yml`) запускається:

- на `push` у `main`, коли змінюється `collections/**` або сам workflow;
- вручну: **Actions → API regression (Newman) → Run workflow**.

Що робить:

1. Запускає колекцію на Node 20 з `newman@6`, репортери `cli`, `json` і `htmlextra`.
2. Завантажує артефакти запуску: `newman-report` (JSON) і `newman-html-report` (HTML).
3. На `main` окремий job **Publish HTML report to GitHub Pages** публікує HTML-звіт через `actions/deploy-pages` — **навіть коли assertions падають**. Сам job з тестами при цьому лишається червоним.

**Останній звіт:** <https://niks-.github.io/ai-for-qa-api-testing/>

Для публікації в репозиторії має бути ввімкнено **Settings → Pages → Build and deployment → Source: GitHub Actions**.

## Структура

```
.github/workflows/newman.yml   CI: запуск колекції, артефакти, публікація звіту на Pages
collections/                   Postman-колекція
results/                       машинні результати запусків (junit, json) — не комітяться
reports/                       HTML-звіти — не комітяться
```

## Відомі особливості стенда

Petstore3 — публічний спільний демостенд: дані інших користувачів і періодичні скидання бази можуть впливати на результати. Тому колекція працює лише з власним, щойно створеним записом.
