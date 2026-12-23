# Развёртывание GORENIE EXAM

## GitHub Pages

1. В GitHub открой Settings → Pages.
2. В Build and deployment выбери GitHub Actions.
3. Workflow `.github/workflows/pages.yml` запустится после push в `main`.
4. После успешного workflow GitHub покажет URL сайта в Settings → Pages.

## Supabase

Подключённый production project ref: `ponwbjoeqgfytiaiajcy`.

- В проекте уже есть другие приложения. Все таблицы экзамена изолированы префиксом `gorenie_`.
- В production созданы таблицы, политики RLS, RPC и шесть учебных тем.
- Первый существующий пользователь проекта назначен администратором.
- Локальный JSON-банк содержит 1000 заданий. В облачную таблицу вопросы ещё не импортированы. После публикации актуальной сборки и входа администратором открой «Администрирование» и нажми «Синхронизировать локальный банк»; приложение отправит записи пакетами по 100. Альтернатива — выполнить полный `supabase/seed.sql` в SQL Editor.
- Используется публичный publishable key в `config.js`. `service_role` и secret keys в клиент не помещаются.

Для нового Supabase project выполни в SQL Editor миграции по порядку:

1. `supabase/migrations/202612230002_gorenie_isolated_schema.sql`
2. `supabase/migrations/202612230003_gorenie_security_and_leaderboard.sql`

`202612230001_initial_schema.sql` — архивная заглушка, её запуск не требуется.

В Auth → URL Configuration добавь production URL и `http://localhost:8000` в Redirect URLs. Leaked Password Protection рекомендуется включить в настройках Auth.

## Загрузка банка вопросов

`supabase/seed.sql` создаётся скриптом `python scripts/build_seed.py` и содержит UPSERT для всех 1000 вопросов и шести тем. Для текущего production-проекта предпочтительнее синхронизация из админ-панели после входа администратора. После импорта проверь `select count(*) from public.gorenie_questions where is_published = true;` — ожидается 1000.

## Локальный запуск

`python -m http.server 8000`, затем `http://localhost:8000`.
