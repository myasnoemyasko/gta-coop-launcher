# Подключение GitHub

Локальный проект готов, но удалённый репозиторий ещё не создан. Эти шаги выполняет
владелец аккаунта `myasnoemyasko` вручную.

## 1. Публичный форк

1. Откройте https://github.com/Karimov-Akbar/sa-coop и нажмите **Fork**.
2. Owner — `myasnoemyasko`, Repository name — `Gta-coop-mode-launcher-Myasko-k4d3in0sl4v`.
3. Галочку «Copy the main branch only» можно оставить: лаунчер работает с `main`.

## 2. Соединение локального проекта с форком

Локальная история (`077de11` и следующие коммиты) не связана с историей автора.
Её нужно один раз слить с форком:

```
git remote add origin https://github.com/myasnoemyasko/Gta-coop-mode-launcher-Myasko-k4d3in0sl4v.git
git remote add upstream https://github.com/Karimov-Akbar/sa-coop.git
git fetch origin
git merge origin/main --allow-unrelated-histories
```

Вероятные конфликты — `README.md` и `.gitignore` в корне (они есть и у автора).
Решение: оставить текст автора и добавить ссылку на `coop-sync/`; в `.gitignore`
объединить строки. Папка `coop-sync/` у автора отсутствует, конфликтов в ней не будет.
После слияния: `git push -u origin main`.

Обновления автора позже: `git fetch upstream` → `git merge upstream/main`.

## 3. Соавтор

Settings → Collaborators → **Add people** → `k4d3in0sl4v` → роль **Write**.
Приглашение нужно принять на стороне `k4d3in0sl4v`.

## Что ещё не сделано

- Форк не создан, локальная история не слита и не отправлена (`git push`).
- Приглашение `k4d3in0sl4v` не отправлено.
- В `manifest/retired.txt` нет SHA-256 прежних сборок (архивов этих сборок нет), поэтому
  перечисленные там файлы лаунчер у игроков не убирает, а только предупреждает. Если
  найдутся файлы прежних сборок, допишите их хэши (`путь | sha256`) и пересоберите манифест.

## 4. Проверка автообновления

1. После `git push` откройте
   `https://raw.githubusercontent.com/myasnoemyasko/Gta-coop-mode-launcher-Myasko-k4d3in0sl4v/main/coop-sync/manifest/managed.json` —
   должен открыться манифест.
2. На копии папки игры: `Update-Coop.bat -DryRun`.

## Ограничения GitHub

- Без токена API GitHub даёт 60 запросов в час с одного IP. Лаунчер делает один запрос
  к API за запуск; при отказе берёт ветку `main` напрямую.
- Файлы больше 100 МБ GitHub не принимает, от 50 МБ предупреждает. Скины из
  `coop/skins/` (до 45 МБ каждый) поэтому в сборку пока не входят.
- Git LFS не используется: `raw.githubusercontent.com` отдаёт для LFS-файлов указатель
  вместо содержимого.
