# Работа с GitHub и проверка обновлений

Основная ветка проекта — [main](https://github.com/myasnoemyasko/gta-coop-launcher/tree/main). Соавтор с доступом на запись может работать в своей ветке этого репозитория. Подключать отдельный форк для этого не нужно.

## Получить проект

Если локальной копии ещё нет, в PowerShell выполни команды ниже.

```powershell
git clone https://github.com/myasnoemyasko/gta-coop-launcher.git
Set-Location gta-coop-launcher
git switch -c feature/launcher-check
```

Если проект уже открыт, проверь `git status -sb` и `git remote -v`. Не перезаписывай чужие изменения. Дальше следуй [AGENTS.md](../../AGENTS.md).

## Проверить план обновления

Для автономного теста без установленной игры используй `Test-Launcher.ps1` из инструкции выше. Для просмотра плана на **тестовой копии** установленной игры закрой игру и процессы SA:COOP. Запусти PowerShell из корня проекта и укажи путь к копии без кавычек, когда появится запрос.

```powershell
$game = Read-Host 'Полный путь к тестовой копии GTA San Andreas'
if (-not [IO.Directory]::Exists($game)) { throw 'Папка не найдена' }
$launcher = '.\coop-sync\launcher\CoopLauncher.ps1'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $launcher -GameDir $game -Source "$PWD" -DryRun -NoPause
```

Параметр `-Source` указывает на корень репозитория, где находится папка `coop-sync`. Режим `-DryRun` показывает план без установки обновлений. Он не подтверждает, что скачивание и откат работают.

Для сравнения с [опубликованным манифестом](https://github.com/myasnoemyasko/gta-coop-launcher/blob/main/coop-sync/manifest/managed.json) выполни в той же сессии команду без `-Source`.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $launcher -GameDir $game -Owner myasnoemyasko -Repo gta-coop-launcher -Branch main -DryRun -NoPause
```

В версии `1bb1339` параметр `-Repo` по умолчанию указывает на `Gta-coop-mode-launcher-Myasko-k4d3in0sl4v`. Явные параметры выше действуют только для этого запуска. Они не меняют настройки окна или адрес Git remote. Для проверки локальной версии через окно отметь «Брать файлы из локальной папки проекта вместо GitHub» и нажми «Проверить обновления».

## Передать изменения

Проверь список файлов и тесты по [инструкции разработчика](../../AGENTS.md). Если разработчик поручил публикацию, отправь свою ветку командой `git push -u origin HEAD` и открой pull request в `main`. Укажи, какие проверки прошли и затрагивается ли содержимое `mod/`. Изменения ветки станут доступны через источник `main` после слияния.
