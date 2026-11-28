# Zen Browser

Настройки и стили Zen (форк Firefox). Живой профиль:
`~/.config/zen/<id>.Default (release)/` (см. `~/.config/zen/profiles.ini`, поле `Default=` в `[Install…]`).

| Файл | Куда | Как |
|---|---|---|
| `user.js` | `<профиль>/user.js` | копия, правится вручную |
| `chrome/userChrome.css` | `<профиль>/chrome/userChrome.css` | копия: только `@import`'ы |
| `chrome/custom.css` | `<профиль>/chrome/custom.css` | симлинк на этот файл |
| `scripts/zen-test.py` | — | тестовый Zen через Marionette |
| `autoconfig/` | `/opt/zen-browser-bin/` | JS-патч Ctrl+Tab, ставит `scripts/install-autoconfig.sh` (sudo) |

## Как грузятся стили

- Нужен `toolkit.legacyUserProfileCustomizations.stylesheets = true` (есть в `user.js`).
- `userChrome.css` — интерфейс браузера (панели, попапы, Ctrl+Tab, вкладки, адресная строка).
  `userContent.css` — страницы (`about:*`, сайты через `@-moz-document domain(...)`).
- Тему генерирует noctalia (шаблон `zen-browser` в `noctalia/settings.toml`) в
  `~/.cache/noctalia/zen-browser/zen-user{Chrome,Content}.css`. Эти файлы не править:
  перезапишутся. Свои стили — в `custom.css`, импорт **после** noctalia.
- Цвета noctalia доступны как переменные: `--base --surface --overlay --hl_low --hl_med
  --hl_high --outline --muted --subtle --text --primary --secondary --tertiary --error`
  (меняются вместе с обоями).
- Изменения применяются только после перезапуска Zen. Живая правка: Browser Toolbox.

## Отладка

- **Browser Toolbox**: `Ctrl+Alt+Shift+I` (нужен `devtools.chrome.enabled`, есть в `user.js`).
  Для попапов: меню «⋯» тулбокса → *Disable Popup Auto-Hide*, иначе панель закроется
  при клике в инспектор. Style Editor правит `custom.css` вживую.
- **Исходники интерфейса** лежат в `/opt/zen-browser-bin/browser/omni.ja` (zip) и
  `/opt/zen-browser-bin/omni.ja` (toolkit: `popup.css`, `panel.js`):
  ```sh
  mkdir -p .scratch/omni && unzip -oq /opt/zen-browser-bin/browser/omni.ja -d .scratch/omni
  # разметка: chrome/browser/content/browser/browser.xhtml
  # Ctrl+Tab: chrome/browser/content/browser/tabbrowser/browser-ctrlTab.js
  #           chrome/browser/skin/classic/browser/tabbrowser/ctrlTab.css
  ```
  Каталог `omni` после распаковки грепать через `grep`, а не `rg`: rtk-обёртка над
  `rg` падает на путях с пробелами.
- **Автотест без участия человека**: `scripts/zen-test.py` (ниже).

## scripts/zen-test.py

Поднимает отдельный Zen с одноразовым профилем `.scratch/zen-test-profile`
(noctalia + `chrome/custom.css`), основной браузер не трогает.

```sh
zen/scripts/zen-test.py ctrltab --tabs 12        # открыть 12 вкладок, Ctrl+Tab, геометрия + скрин
zen/scripts/zen-test.py ctrltab --keep           # держать тестовый Zen до Ctrl+C
zen/scripts/zen-test.py ctrltab --url https://archlinux.org --url https://github.com   # реальные сайты
echo 'return getComputedStyle(document.getElementById("ctrlTab-panel")).width' \
  | zen/scripts/zen-test.py js                   # любой chrome-JS в запущенном тестовом Zen
```

Нюансы Marionette:
- Chrome-контекст (доступ к `document` окна браузера, `gBrowser`, `Services`) включается
  **только** переменной окружения `MOZ_REMOTE_ALLOW_SYSTEM_ACCESS=1`. Флаг
  `--remote-allow-system-access` не помогает; без переменной `SetContext` отвечает
  *unsupported operation* и скрипты падают с `Services is not defined`.
- Второй экземпляр рядом с основным: `--new-instance --no-remote --profile <dir>`, свой
  `marionette.port` (у нас 2829).
- Удобная интроспекция: `InspectorUtils.getMatchingCSSRules(el)` показывает, какие правила
  (и из какого файла) реально применились к элементу.
- Скрин через `niri msg action screenshot-screen --path …` (grim не установлен); он же
  кладёт картинку в буфер обмена. Попапы — отдельные поверхности, поэтому снимок окна
  средствами браузера их не покажет; только снимок экрана.
- После `ctrlTab.open()` без нажатий клавиш ничего не выбрано — `ctrlTab.advanceFocus(true)`
  имитирует Tab.
- `zen-browser` — обёртка, которая может завершиться раньше браузера, поэтому `--keep` следит
  за портом Marionette, а не за процессом.
- Мерцания и анимации ловятся записью экрана: `gpu-screen-recorder -w screen -f 60 -o rec.mp4`,
  дальше `ffmpeg ... -vf crop=w:h:x:y,signalstats` по кадрам (яркость участка) и
  `ffmpeg -ss <t> -frames:v N` для конкретных кадров. Записывается текущий экран: если
  тестовое окно на другом воркспейсе, его на записи не будет.

## Ctrl+Tab: как устроено и грабли

Разметка: `#ctrlTab-panel` → `#ctrlTab-previews` → `button.ctrlTab-preview` →
`.ctrlTab-preview-inner` → (`.ctrlTab-canvas` > img/canvas, `.ctrlTab-favicon-container` >
`.ctrlTab-favicon`, `.ctrlTab-label`); плюс `#ctrlTab-showAll-container`.

Что делает JS (`browser-ctrlTab.js`), и почему CSS «не работает»:
- Работает только при `browser.ctrlTab.sortByRecentlyUsed = true` (в Zen: Settings → Tabs).
- Число превью — `browser.ctrlTab.maxPreviews` (по умолчанию 7; у нас 12). Выгруженные
  (pending) вкладки скрыты, пока не включить `zen.ctrlTab.show-pending-tabs`.
- `canvasWidth = screen.availWidth * 0.85 / 7` — ширина превью ставится **inline-стилем**
  на img → перебивать только `!important`.
- Ширина панели тоже inline: `min(0.99 * screen, canvasWidth * 1.25 * колонки)`, и по ней
  же (и по своей оценке высоты под один ряд) считается позиция `openPopupAtScreen`.
  Если в CSS поменять размер содержимого, панель уедет из центра.

Решение в `custom.css` + `autoconfig/`:
- Панель прозрачная, размер `100vw × 100vh` (всё окно), `margin: 0`.
- Позицию CSS не задаёт: её передаёт JS в `openPopupAtScreen`. Сток считает точку под свой
  маленький размер; большой попап туда не влезает, и композитор (Wayland) **после первых
  кадров** двигает и ужимает его — это прыжок на ~18px и чёрная полоса/прямоугольник на
  2–7 кадров. Замер: на `popupshown` панель y=373 h=1050, через 300 мс y=-8 h=1016.
  Поэтому `autoconfig.cfg` подменяет `ctrlTab._openPanel`: попап открывается ровно поверх
  окна (`mozInnerScreenX/Y`), и ничего не двигается.
- Видимая плашка — `#ctrlTab-previews`, центрируется абсолютно
  (`position: absolute; top: 50%; inset-inline: 0; margin-inline: auto; translateY(-50%)`,
  у панели `position: relative`).
- Раскладка — flex с переносом вместо grid Firefox, ограничение рядов через `max-width`.
  Внимание: у XUL-элементов `box-sizing: border-box`, `max-width` включает padding и рамку.

Что **не** работает (проверено):
- `#ctrlTab-panel::part(content)` из `userChrome.css` не матчится вообще
  (`InspectorUtils` его не показывает), хотя `popup.css` этот part стилизует.
- `justify-content` на самой панели: computed-значение есть, но попап раскладывает
  детей сверху вниз и его игнорирует.
- Zen рисует кнопкам свой фон и рамку — у `.ctrlTab-preview` их надо обнулять.

Задержка появления: в стоке `setTimeout(…, 200)` в `ctrlTab.open` (pref'а нет), замер:
`popupshown` через ~215 мс. `autoconfig.cfg` подменяет `ctrlTab.open` копией с
`CTRLTAB_DELAY_MS = 170` (−15%), замер ~183 мс. Из CSS задержку можно только увеличить
(анимация нулевой длины с `animation-delay` и `opacity: 0`); плавное проявление пробовали —
выглядит плохо.

Меняешь размер
превью — пересчитай `max-width` у `#ctrlTab-previews` (формула в комментарии).

## autoconfig

Firefox грузит `<app>/defaults/pref/*.js`; `autoconfig.js` велит выполнить
`<app>/autoconfig.cfg` с полными правами (без песочницы) при старте. Первая строка .cfg —
обязательно комментарий. Патч вешается на `browser-delayed-startup-finished` для каждого окна.

```sh
zen/scripts/install-autoconfig.sh              # sudo: /opt + /etc/zen-autoconfig + pacman-хук
zen/scripts/install-autoconfig.sh --uninstall
```

Обновление `zen-browser-bin` стирает файлы в `/opt`; хук `zen-autoconfig.hook` кладёт их
обратно из `/etc/zen-autoconfig`. Поменял `autoconfig.cfg` — запусти установку снова.
После обновления Zen сверь копии `open`/`_openPanel` с `browser-ctrlTab.js` из omni.ja.

Проверка без sudo — на копии приложения:
```sh
cp -a /opt/zen-browser-bin .scratch/zen-app
cp zen/autoconfig/autoconfig.cfg .scratch/zen-app/
cp zen/autoconfig/defaults/pref/autoconfig.js .scratch/zen-app/defaults/pref/
zen/scripts/zen-test.py ctrltab --binary .scratch/zen-app/zen-bin
```

## Ссылки

- [psu/zen-mods → better-ctrl-tab](https://github.com/psu/zen-mods/tree/main/better-ctrl-tab) —
  мод Ctrl+Tab, отсюда идея прозрачной панели.
- [aminomancer/uc.css.js → uc-ctrl-tab.css](https://github.com/aminomancer/uc.css.js/blob/master/uc-ctrl-tab.css)
- Исходники Firefox: [ctrlTab.css](https://searchfox.org/mozilla-central/source/browser/themes/shared/tabbrowser/ctrlTab.css),
  [browser-ctrlTab.js](https://searchfox.org/mozilla-central/source/browser/base/content/browser-ctrlTab.js)
