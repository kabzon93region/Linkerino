# CODE-AUDIT/1

## Основание

- Корень: `Z:\T\Linkerino`. Проверена Rust-ветка 2.3.13: библиотека `linkerino` и бинарник `Linkerino` (`rust/Cargo.toml`).
- Запрос: проверить код Rust-версии и подготовить план исправлений; этот отчёт — первый этап, план строится по нему.
- Видимый срез: все собственные исходники Rust — `rust/src/main.rs` (1815 строк), `rust/src/engine.rs` (2813), `rust/src/win.rs` (1142), `rust/src/lib.rs` (2), `rust/build.rs` (20), `rust/tests/engine_tests.rs` (1400), `rust/Cargo.toml`.
- `docs/architecture/CODE_MAP.md` прочитан как оглавление; названия и контракты сверялись с исходниками. Правила проекта из `AGENTS.md` использованы как рамки.
- Источник правил: справочник навыка проверки кода; в заголовках AUD — точные ID.
- Код, сборка и тесты не запускались: выводы сделаны по чтению.

## Охват

Прочитано полностью: `rust/src/main.rs`, `rust/src/engine.rs`, `rust/src/win.rs`, `rust/src/lib.rs`, `rust/build.rs`, `rust/tests/engine_tests.rs`, `rust/Cargo.toml`, `docs/architecture/CODE_MAP.md`.

Исключено: `rust/target/` (сборочный вывод и сторонние крейты), `build/` (артефакты CMake), `rust/assets/` (двоичные иконки), `docs/code-review/` (прежние отчёты; доказательствами не служат), `src/` и `scripts/` (C++-версия и PowerShell вне запроса).

Не проверено: поведение на exFAT/FAT32/SMB и сетевых томах, реальное окно и снимки, сценарии с правами администратора; запуск сборки и тестов.

Проверенные группы правил: FMT, TXT, FLOW, ARCH, LINK, API, TYPES, BUG, TST; FIX — при проверке безопасности предлагаемых правок.

## Качество кода

Читаемость: комментарии в основном объясняют причину (порядок атрибутов и потоков, граница отмены), имена передают роль, сообщения единообразны; мешают метод `App::update` на 317 строк и необъяснённый порог `248` в `win::symlink`.

Структура: слои разделены — `win.rs` (Win32), `engine.rs` (операция), `main.rs` (окно и CLI); при этом `engine::execute` (485 строк) ведёт все фазы и отказы в одном теле, а `App::update` смешивает опрос каналов, закрытие окна, снимок и отрисовку.

Переиспользование: общие помощники есть (`progress_counters`, `stream_diff`, `Guard`, `Journal`), но обход хвоста назначения, цикл копирования байт и конверт JSON-ошибки продублированы, а три цикла по ACE в `win.rs` повторяют одну проверку границ.

### AUD-001 — Исправить — ARCH-02

Место: `rust/src/engine.rs:353-392` — будущий путь назначения и создание его недостающих уровней.
Факт: `destination_future` и `create_destination_dirs` независимо делят путь на существующего предка и хвост, идут по хвосту одним и тем же циклом и отказывают, когда на месте уровня стоит файл; различаются действие (проверить или создать) и текст отказа.
Последствие: правило «уровни ниже предка разбираются по одному; файл на пути — отказ до записи» задано дважды. Новая проверка (например, ещё один вид занятого объекта) попадёт в одно место и будет пропущена в другом, и предпросмотр с созданием разойдутся.
Допуск: готово
Риск: подстановка
Договор: сохранён — оба вызывающих сохраняют свои тексты отказа и порядок проверок; `destination_future` по-прежнему только читает, `create_destination_dirs` создаёт те же уровни тем же `win::create_dir`.
Исправление и проверка: вынести обход в `fn missing_levels(parent: &str) -> Result<Vec<String>, String>`: `Ok` — отсутствующие уровни от предка вниз, `Err` — путь объекта, который не папка. `destination_future` вызывает её ради отказа и возвращает прежний `resolved`; `create_destination_dirs` создаёт уровни по списку и на отказе `create_dir` возвращает прежний текст. Приёмка — существующие тесты на те же входы и чтение обеих ветвей.

#### EV-001-01
Источник: `../../../rust/src/engine.rs:356-366`
Подтверждает: `destination_future` сам обходит хвост и отказывает на файле своим текстом.

        let ancestor = existing_ancestor(&resolved)
            .ok_or_else(|| format!("Не удалось найти существующую папку на пути назначения: {}", text))?;
        let tail = resolved.strip_prefix(&ancestor).unwrap_or("").trim_start_matches('\\');
        let mut current = ancestor;
        for part in tail.split('\\').filter(|part| !part.is_empty()) {
            current = win::join(&current, part);
            if win::path_exists(&current) && !win::is_dir(&current) {
                return Err(format!("На пути к папке назначения стоит файл: {}", current));
            }
        }
        Ok(resolved)

#### EV-001-02
Источник: `../../../rust/src/engine.rs:379-389`
Подтверждает: создание уровней повторяет тот же обход и ту же проверку файла, но своим текстом и с созданием папки.

        for part in tail.split('\\').filter(|part| !part.is_empty()) {
            current = win::join(&current, part);
            if win::is_dir(&current) {
                continue;
            }
            if win::path_exists(&current) {
                return Err(format!("На пути назначения стоит файл: {}", current));
            }
            if !win::create_dir(&current) {
                return Err(format!("Не удалось создать папку {}: {}", current, win::error_text(win::last_error())));
            }

#### EV-001-03
Источник: `../../../rust/tests/engine_tests.rs:437-448`
Подтверждает: тест на файл посреди пути назначения проверяет отказ до записи и слово «стоит файл» в причине.

    fn destination_path_through_a_file_is_refused() {
        let root = temp_root();
        require_symlinks(&root);
        let source = root.join("src").join("Data");
        write(&source.join("file.txt"), b"payload");
        let blocker = root.join("blocker.txt");
        write(&blocker, b"not a folder");
        let plan = engine::build_plan(&source.to_string_lossy(), &blocker.join("deeper").to_string_lossy());
        let source_is_link = win::is_reparse(&source.to_string_lossy());
        cleanup(&root);
        assert!(!plan.valid, "a file in the destination path must be refused");
        assert!(plan.error.contains("стоит файл"), "unexpected: {}", plan.error);

#### EV-001-04
Источник: `../../../rust/tests/engine_tests.rs:419-430`
Подтверждает: тест недостающей папки назначения фиксирует, что предпросмотр её не создаёт, а `execute` создаёт уровни и копирует данные.

        let root = temp_root();
        require_symlinks(&root);
        let source = root.join("src").join("Data");
        write(&source.join("file.txt"), b"payload");
        let dest_parent = root.join("drop").join("deeper").join("place");
        let plan = engine::build_plan(&source.to_string_lossy(), &dest_parent.to_string_lossy());
        assert!(plan.valid, "{}", plan.error);
        assert!(!win::path_exists(&dest_parent.to_string_lossy()), "the preview must not create the folder");
        let outcome = engine::execute(&plan, None, &Faults::default());
        assert!(outcome.ok, "{} / {}", outcome.message, outcome.detail);
        assert!(win::is_dir(&dest_parent.to_string_lossy()), "the destination must be created");
        assert_eq!(read(&Path::new(&plan.dest_final).join("file.txt")), b"payload");

#### SC-001-01
Сценарий: обычный
Вход: `dest_parent = E:\drop\deeper\place`; `E:\drop` существует, уровней `deeper` и `place` нет.
Получатель: `build_plan` → `destination_future`.
Способ: разбор
- EV-001-01: предок `E:\drop`, хвост `deeper\place`; для `E:\drop\deeper` и `E:\drop\deeper\place` проверка `path_exists` ложна, отказа нет, возвращается `E:\drop\deeper\place`.
Результат: `plan.dest_parent = E:\drop\deeper\place`, `plan.dest_final = E:\drop\deeper\place\<имя>`; папки не создаются.
Сохранение: `missing_levels` вернёт те же два уровня в том же порядке, `destination_future` оставит возврат `resolved` и не начнёт создавать папки.

#### SC-001-02
Сценарий: граница
Вход: `dest_parent = E:\drop\blocker.txt\deeper`; `E:\drop\blocker.txt` — файл, `deeper` не существует.
Получатель: `build_plan` (текст отказа, который увидит человек).
Способ: разбор
- EV-001-01: на уровне `E:\drop\blocker.txt` проверка `path_exists` истинна, `is_dir` ложна → `Err` с этим путём.
- EV-001-03: тест на тот же вход получает `plan.valid == false` и проверяет вхождение «стоит файл».
Результат: `plan.valid = false`, `plan.error` = «На пути к папке назначения стоит файл: E:\drop\blocker.txt»; данные и папки не тронуты.
Сохранение: помощник возвращает `Err` с тем же путём, `build_plan` формирует прежний текст; утверждение теста остаётся истинным.

#### SC-001-03
Сценарий: обычный
Вход: `dest_parent` — три отсутствующих уровня `drop\deeper\place` под существующим корнем; `plan.valid` истинен.
Получатель: `execute` → `create_destination_dirs`.
Способ: разбор
- EV-001-02: для `drop` `is_dir` ложна, `path_exists` ложна, `create_dir` истинна; для `deeper` и `place` то же самое.
- EV-001-04: тест на тот же вход подтверждает создание папки и копирование `file.txt`.
Результат: уровни создаются от предка вниз, `execute` продолжает копирование и завершает перенос.
Сохранение: помощник отдаёт те же уровни в том же порядке, создание идёт тем же `win::create_dir`; текст ошибки создания остаётся в `create_destination_dirs`.

### AUD-002 — Исправить — ARCH-02

Место: `rust/src/engine.rs:635-655` (`copy_stream`) и `984-1064` (`copy_file`).
Факт: обе функции одинаково читают блоки по 1 МиБ, пишут их, обновляют SHA-256, прибавляют байты к прогрессу и проверяют отмену на каждой итерации; различаются обёртки ошибок и источники читателя и писателя.
Последствие: правило «сколько байт за раз, когда опрашивается отмена и когда сбрасывается запись» задано дважды; изменение придётся повторять, и копия данных файла может разойтись с копией потока.
Допуск: готово
Риск: подстановка
Договор: сохранён — те же байты, тот же hex SHA-256, тот же прирост счётчика и тот же момент отмены; тексты ошибок остаются у вызывающих: файл даёт «Отменено пользователем», поток — `Ошибка копирования потока …: cancelled`, сброс на диск остаётся в вызывающих с их сообщениями.
Исправление и проверка: общий `fn copy_bytes(mut input: impl Read, output: &mut File, ctx: &mut Ctx) -> io::Result<String>` (чтение, запись, хеш, счётчик, прогресс, отмена как `io::Error::new(Interrupted, "cancelled")`). `copy_file` переводит `Interrupted` в прежнюю строку и сохраняет свои `map_err` для чтения и записи; `copy_stream` сохраняет свой `map_err`. Приёмка — существующие тесты на копию файла и потока и чтение ветки отмены.

#### EV-002-01
Источник: `../../../rust/src/engine.rs:645-651`
Подтверждает: `copy_stream` на каждой итерации пишет, хеширует, считает байты и опрашивает отмену.

            output.write_all(&buffer[..read])?;
            hasher.update(&buffer[..read]);
            ctx.add_bytes(read as u64);
            ctx.report(false);
            if ctx.cancel_requested() {
                return Err(std::io::Error::new(std::io::ErrorKind::Interrupted, "cancelled"));
            }

#### EV-002-02
Источник: `../../../rust/src/engine.rs:1016-1022`
Подтверждает: `copy_file` повторяет те же шаги, отличаются только обёртки ошибок.

                output.write_all(&buffer[..read]).map_err(|e| format!("Ошибка записи {}: {}", target, e))?;
                hasher.update(&buffer[..read]);
                ctx.add_bytes(read as u64);
                ctx.report(false);
                if ctx.cancel_requested() {
                    return Err("Отменено пользователем".into());
                }

#### EV-002-03
Источник: `../../../rust/src/engine.rs:1045-1052`
Подтверждает: поток копируется через `copy_stream`, и вызывающий оборачивает любую ошибку своим текстом.

        if caps.streams {
            for stream in entry.streams.iter_mut() {
                let source_stream = stream_path(source, &stream.name);
                let target_stream = stream_path(target, &stream.name);
                stream.hash = copy_stream(&source_stream, &target_stream, ctx)
                    .map_err(|e| format!("Ошибка копирования потока {}: {}", source_stream, e))?;
            }
        }

#### SC-002-01
Сценарий: обычный
Вход: файл из 2048 байт со значением `0x41`, без потоков.
Получатель: `copy_file` → поле `entry.hash` и счётчик `Progress.bytes_done`.
Способ: разбор
- EV-002-02: запись 2048 байт, `hasher.update(2048 × 0x41)`, `add_bytes(2048)`, отмена не запрошена.
Результат: `entry.hash` — hex от SHA-256 последовательности 2048 × `0x41`, `bytes_done` вырос на 2048.
Сохранение: помощник хеширует ровно те байты, которые записал, и возвращает hex того же дайджеста; `copy_file` кладёт его в то же поле.

#### SC-002-02
Сценарий: граница
Вход: файл больше 1 МиБ, отмена запрошена после первого блока.
Получатель: `copy_file` → текст ошибки в `detail` итога.
Способ: разбор
- EV-002-02: `ctx.cancel_requested()` истинно на первой итерации → `Err("Отменено пользователем")`.
Результат: в `stop_before_publish` уходит строка «Отменено пользователем», она попадает в `Outcome.detail`.
Сохранение: помощник возвращает `Interrupted`, `copy_file` переводит его в ту же строку; тексты «Ошибка чтения …» и «Ошибка записи …» остаются на месте.

#### SC-002-03
Сценарий: граница
Вход: поток `Zone.Identifier` у файла, отмена запрошена после первого блока.
Получатель: `copy_file` → сообщение о копировании потока.
Способ: разбор
- EV-002-01: отмена даёт `Err` с видом `Interrupted` и текстом `cancelled`.
- EV-002-03: вызывающий оборачивает ошибку как «Ошибка копирования потока <файл>:Zone.Identifier:$DATA: cancelled».
Результат: эта строка попадает в `detail`; файл и поток остаются недописанными, временная копия очищается прежним путём.
Сохранение: помощник возвращает тот же `io::Error`, обёртка `copy_stream` не меняется.

### AUD-003 — На усмотрение — ARCH-02

Место: `rust/src/main.rs:1400-1407` (`report_usage_error`) и `1469-1480` (`plan_or_report`).
Факт: обе функции вручную собирают один и тот же объект `{"ok":false,"error":"…"}` с `json_escape` и печатают его только при `--json`.
Последствие: формат машинной ошибки задан дважды; при добавлении поля или смене экранирования один из путей отстанет, и скрипты получат два разных формата отказа.
Допуск: готово
Риск: подстановка
Договор: сохранён — та же одна строка в stdout при `--json`, та же причина и справка в stderr, те же коды 1 и 2.
Исправление и проверка: `fn json_error(message: &str) -> String`; оба места печатают `json_error(...)`, ветки `else` не меняются. Приёмка — тест `json_escaping` и чтение обоих путей.

#### EV-003-01
Источник: `../../../rust/src/main.rs:1400-1407`
Подтверждает: ошибка параметров печатает объект ошибки, собранный на месте.

    fn report_usage_error(args: &[String], message: &str) -> i32 {
        if args.iter().any(|arg| arg == "--json") {
            cli_out(&format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(message)));
        }
        cli_err(message);
        print_help_err();
        EXIT_USAGE
    }

#### EV-003-02
Источник: `../../../rust/src/main.rs:1474-1478`
Подтверждает: отказ плана печатает тот же объект другим кодом.

        if flags.json {
            cli_out(&format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&plan.error)));
        } else {
            cli_err(&plan.error);
        }

#### EV-003-03
Источник: `../../../rust/src/engine.rs:398-401`
Подтверждает: пустой источник даёт точный текст ошибки, который использует сценарий.

        if source_text.is_empty() {
            plan.error = "Укажите папку, которую нужно перенести.".into();
            return plan;
        }

#### EV-003-04
Источник: `../../../rust/src/main.rs:1112-1114`
Подтверждает: неизвестный ключ даёт точную причину для ошибки параметров.

            if arg != "-" && arg != "--" && arg.starts_with('-') && !is_cli_switch(arg) {
                return Err(format!("Неизвестный параметр: {}", arg));
            }

#### SC-003-01
Сценарий: обычный
Вход: `--plan "" E:\dest --json`.
Получатель: `run_plan` → `plan_or_report` → stdout.
Способ: разбор
- EV-003-03: пустой источник → `plan.valid` ложен, `plan.error` = «Укажите папку, которую нужно перенести.».
- EV-003-02: `flags.json` истинен → `cli_out` с объектом ошибки.
Результат: одна строка `{"ok":false,"error":"Укажите папку, которую нужно перенести."}`; код возврата 1.
Сохранение: `json_error(&plan.error)` даёт ту же строку; ветка `else` и код не меняются.

#### SC-003-02
Сценарий: граница
Вход: `--nonsense --json`.
Получатель: `main` → `report_usage_error` (stdout и stderr).
Способ: разбор
- EV-003-04: `parse_cli` возвращает `Err` с текстом «Неизвестный параметр: --nonsense».
- EV-003-01: в аргументах есть `--json` → объект ошибки в stdout, затем причина и справка в stderr, код 2.
Результат: stdout — `{"ok":false,"error":"Неизвестный параметр: --nonsense"}`, stderr — та же причина и справка; код 2.
Сохранение: `json_error(message)` даёт ту же строку, порядок выводов и код прежние.

### AUD-004 — На усмотрение — TXT-05

Место: `rust/src/win.rs:436-445` (`symlink`).
Факт: порог `248` решает, добавлять ли к цели ссылки префикс `\\?\`, и нигде не объяснён.
Последствие: читатель не может отличить осмысленный предел от случайного числа и проверить, что длинная цель не потеряет префикс.
Допуск: готово
Риск: локальный
Договор: внутренний — сравнение `target.len() >= 248` и обе ветки остаются прежними, меняются только имя и комментарий.
Исправление и проверка: именованная константа (например, `LONG_TARGET_THRESHOLD`) с пояснением, что это граница, начиная с которой цель передаётся с префиксом `\\?\`; литерал заменить. Приёмка — тесты, создающие ссылки, и чтение обеих ветвей.

#### EV-004-01
Источник: `../../../rust/src/win.rs:436-445`
Подтверждает: длина цели сравнивается с литералом 248, и от этого зависит вид переданного имени.

    pub fn symlink(link: &str, target: &str, directory: bool) -> Result<(), u32> {
        use windows_sys::Win32::Storage::FileSystem::{SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE,
                                                      SYMBOLIC_LINK_FLAG_DIRECTORY};
        let link_name = api(link);
        let target_name = if target.len() >= 248 && (target.starts_with("\\\\") || target.as_bytes().get(1) == Some(&b':'))
        {
            api(target)
        } else {
            wide(target)
        };

#### SC-004-01
Сценарий: граница
Вход: цель ссылки `C:\` и 245 символов `a` (длина 248), каталог ссылки `E:\dest`.
Получатель: `win::symlink` → `CreateSymbolicLinkW`.
Способ: разбор
- EV-004-01: `target.len() >= 248` истинно, второй байт `:` → выбрана ветка `api(target)`.
Результат: цель передаётся с префиксом `\\?\`; для цели из 247 символов остаётся `wide(target)`.
Сохранение: константа равна 248, сравнение `>=` и обе ветки прежние.

### AUD-005 — Исправить — FLOW-01, FLOW-02

Место: `rust/src/main.rs:738-1055` (`impl eframe::App for App::update`).
Факт: один метод (317 строк) опрашивает каналы, планирует перерисовку, обрабатывает закрытие окна и снимок, рисует страницу и два окна — подтверждение и журналы.
Последствие: порядок обработки кадра (закрытие до отрисовки, подтверждение после) виден только при чтении всего метода; правка интерфейса соседствует с логикой остановки переноса, и случайная перестановка блоков меняет поведение.
Допуск: готово
Риск: локальный
Договор: сохранён — тот же порядок вызовов в кадре, те же условия и те же команды окна; меняется только расположение блоков по методам.
Исправление и проверка: вынести блоки в приватные методы (`poll_background`, `request_repaints`, `handle_close`, `capture_screenshot`, `draw_page`, `draw_confirm_window`, `draw_journals_window`) и вызвать их в прежнем порядке из `update`. Приёмка — существующие юнит-тесты `main.rs` и чтение порядка вызовов; оконного автотеста нет, поэтому сценарий закрытия проверяется вручную после правки.

#### EV-005-01
Источник: `../../../rust/src/main.rs:738-749`
Подтверждает: кадр начинается с опроса фоновых ответов и расписания перерисовки.

    impl eframe::App for App {
        fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
            self.pump();
            self.start_preview_if_due();
            self.pump_preview();
            self.pump_journals();
            // While a check is scheduled or a background answer is pending, wake up regularly: there is
            // no event for either of them.
            if self.preview_rx.is_some()
                || self.preview_wanted
                || self.journals_rx.is_some()
                || self.confirm_rx.is_some()

#### EV-005-02
Источник: `../../../rust/src/main.rs:756-766`
Подтверждает: закрытие во время переноса ставит отмену, откладывает закрытие и отменяет его в этом кадре, а закрывает окно только после остановки движка.

            // A running transfer must not be killed by closing the window: the click asks it to stop
            // and the window closes as soon as the engine is back at a safe point.
            if ctx.input(|input| input.viewport().close_requested()) && self.running {
                self.cancel.store(true, Ordering::Relaxed);
                self.status = "Останавливаю перенос… Окно закроется, когда это станет безопасно.".to_string();
                self.close_when_idle = true;
                ctx.send_viewport_cmd(egui::ViewportCommand::CancelClose);
            }
            if self.close_when_idle && !self.running {
                ctx.send_viewport_cmd(egui::ViewportCommand::Close);
            }

#### EV-005-03
Источник: `../../../rust/src/main.rs:601-610`
Подтверждает: ответ движка снимает признак переноса, после чего отложенное закрытие срабатывает на следующем кадре.

            if let Some(outcome) = done {
                self.running = false;
                self.rx = None;
                if outcome.ok {
                    self.percent = 1.0;
                }
                self.status = outcome.message.clone();
                self.result = Some(outcome);
                self.scroll_to_result = true;
            }

#### SC-005-01
Сценарий: обычный
Вход: кадр без переноса: `running = false`, все четыре фоновых канала пусты, `screenshot = None`, `close_requested()` ложно.
Получатель: `App::update` → панель окна.
Способ: разбор
- EV-005-01: все четыре условия ложны → перерисовка по 60 мс не запрашивается; `running` ложно → запрос по 100 мс тоже не выполняется.
- EV-005-02: `close_requested()` ложно → отмена не ставится; `close_when_idle` ложно → `Close` не отправляется.
Результат: кадр рисует карточки путей, прогресс и статус «Выберите папку и новое место»; команд окна нет.
Сохранение: вынесенные методы вызываются в том же порядке с теми же условиями; на этом входе ни один эффект не меняется.

#### SC-005-02
Сценарий: граница
Вход: `running = true`, в кадре `close_requested()` истинно; затем движок присылает `Msg::Done`.
Получатель: `App::update` → окно.
Способ: разбор
- EV-005-02: `cancel` = true, статус «Останавливаю перенос… Окно закроется, когда это станет безопасно.», `close_when_idle` = true, отправлен `CancelClose`.
- EV-005-03: следующий кадр забирает `Done`, `running` становится false, `rx` очищается.
- EV-005-02: во втором `if` `close_when_idle` истинно и `running` ложно → отправлен `Close`.
Результат: окно остаётся открытым до ответа движка и закрывается после; перенос останавливается на безопасном шаге.
Сохранение: порядок «закрытие → отрисовка → подтверждение» сохранён; `CancelClose` по-прежнему отправляется раньше `Close`.

### AUD-006 — Нужно уточнить — FLOW-01

Место: `rust/src/engine.rs:2120-2604` (`execute`).
Факт: одна функция (485 строк) проводит девять фаз — проверку, журнал, скан, копию, сверку, публикацию, ссылку, удаление — и на каждый отказ сама выбирает текст, состояние журнала и остаток.
Последствие: чтобы изменить одну фазу, нужно удержать в голове все ветки до и после; инвариант «до публикации ничего не переименовано» держится на порядке строк в одном теле.
Допуск: сверка
Ограничение: у выноса фаз нет различающего сценария, который подтвердит сохранение порядка записей журнала и текстов отказов; для этого нужен прогон интеграционных тестов движка, а он в этом режиме запрещён. Сначала нужно решить, какие фазы выносить и как передавать `Journal`, `created`, `staging_id`, `caps`.

#### EV-006-01
Источник: `../../../rust/src/engine.rs:2120-2130`
Подтверждает: вход и первые отказы уже находятся в одном теле с общей переменной итога.

    pub fn execute(plan: &Plan, sink: Option<&dyn Sink>, faults: &Faults) -> Outcome {
        let mut outcome = Outcome::default();
        if !plan.valid {
            outcome.message = "Проверка путей не пройдена.".into();
            outcome.detail = plan.error.clone();
            return outcome;
        }
        // The plan was approved for concrete objects. If either path now points at another object,
        // nothing is changed and the caller has to preview and confirm again.
        if let Err(error) = revalidate_plan(plan) {
            outcome.message = "Условия переноса изменились после проверки. Данные не тронуты.".into();

#### EV-006-02
Источник: `../../../rust/src/engine.rs:2369-2380`
Подтверждает: в середине той же функции начинается сверка и тут же обрабатывается её отказ своим текстом.

        ctx.phase = Phase::Verify;
        ctx.bytes_done = 0;
        ctx.bytes_total = verify_bytes;
        // A tree of empty files has no bytes to show: the verification still walks every name, so its
        // own file counter keeps the bar moving instead of leaving it at zero.
        ctx.files_done = 0;
        ctx.files_total = entries.len() as u64;
        ctx.report(true);
        if let Err(error) = verify_tree(&plan.staging, &entries, &mut ctx, &caps) {
            stop_before_publish(&mut outcome, &mut journal, plan, staging_id, &created, ctx.cancelled,
                "Отменено во время сверки. Оригинал на месте.",
                "Сверка копии не прошла. Оригинал не изменён.",

### AUD-007 — Нужно уточнить — ARCH-02, TXT-04

Место: `rust/src/engine.rs:2664-2679` (`ATTENTION_STATES`), `2693-2712` (`state_text`), записи `journal.save(...)` в `execute`.
Факт: одно множество состояний задано трижды — строкой при записи, списком «требует внимания» и `match` для текста; неизвестное непустое значение получает текст «состояние неизвестно» и попадает в список внимания только при существующем остатке.
Последствие: опечатка в литерале `save(...)` не ловится компилятором: запись перестанет требовать внимания при следующем запуске, а на экране появится «состояние неизвестно».
Допуск: сверка
Ограничение: перевод состояний на перечисление меняет разбор записей неизвестного состояния (сейчас совместимость со старыми и будущими записями держится на строках); без решения о таком разборе правку не начинать.

#### EV-007-01
Источник: `../../../rust/src/engine.rs:2664-2675`
Подтверждает: список состояний, требующих внимания, задан строками.

    const ATTENTION_STATES: [&str; 14] = [
        "start",
        "copying",
        "verified",
        "published",
        "backup",
        "linking",
        "linked",
        "cleanup-partial",
        "cleanup-skipped",
        "cleanup-skipped-durability",
        "cleanup-skipped-metadata",

#### EV-007-02
Источник: `../../../rust/src/engine.rs:2695-2706`
Подтверждает: тот же набор повторён в `match`, а неизвестное значение получает отдельный текст.

        pub fn state_text(&self) -> &'static str {
            match self.state.as_str() {
                "start" | "copying" | "verified" => "перенос не завершён",
                "published" | "backup" => "копия готова, ссылка не создана",
                "linking" => "создавалась ссылка, проверьте папку",
                "linked" => "ссылка создана, резерв мог остаться",
                "cleanup-partial" => "резерв удалён не полностью",
                "cleanup-skipped" | "cleanup-skipped-durability" | "cleanup-skipped-metadata" => {
                    "резерв сохранён намеренно"
                }
                "link-lost" => "ссылка перестала работать, резерв сохранён",
                "relink-failed" => "копия осталась на новом месте, ссылка не создана",

#### EV-007-03
Источник: `../../../rust/src/engine.rs:2544-2547`
Подтверждает: состояние записывается в журнал строковым литералом в теле операции.

            outcome.message = format!("Перенос выполнен, ссылка работает. Старый экземпляр сохранён: {}.", reason);
            outcome.notes.push_str(&format!("Старый экземпляр сохранён: {}.\n", reason));
            let _ = journal.save("cleanup-skipped-durability", reason);
            return outcome;

#### EV-007-04
Источник: `../../../rust/src/engine.rs:2775-2778`
Подтверждает: неизвестное состояние отбрасывается, если рядом нет существующего остатка.

                let recorded = unescape_value(journal_field(&text, "leftover"));
                let leftover = if recorded.is_empty() || !win::path_exists(&recorded) { String::new() } else { recorded };
                if !cut_short && leftover.is_empty() && !ATTENTION_STATES.contains(&state.as_str()) {
                    continue;

### AUD-008 — Нужно уточнить — ARCH-02

Место: `rust/src/win.rs:697-731` (`acl_signature_from`), `780-818` (`protected_copy`), `827-861` (`acl_has_explicit`).
Факт: все три заново получают `ACL_SIZE_INFORMATION`, перебирают ACE через `GetAce` и проверяют границы `AceSize`; две копии снимают флаг наследования `0x10`, третья по нему решает, а при сбое возвращают разные значения.
Последствие: правило «какие ACE допустимы» задано трижды; изменение границы или признака наследования нужно вносить в три места, и расхождение меняет подпись DACL, копию прав и вывод о явных ACE.
Допуск: сверка
Ограничение: у трёх циклов разные значения при сбое (`unreadable`, `None`, `None`) и разное отношение к флагу наследования; общий помощник должен отдавать сырые ACE, а решение о флаге оставить вызывающим. Подтвердить это различающим сценарием без запуска нельзя: прямых тестов ACL-функций в `engine_tests.rs` нет.

#### EV-008-01
Источник: `../../../rust/src/win.rs:712-721`
Подтверждает: подпись DACL перебирает ACE, проверяет размер и снимает флаг наследования.

        for index in 0..info.AceCount {
            let mut ace: *mut std::ffi::c_void = std::ptr::null_mut();
            if unsafe { GetAce(acl, index, &mut ace) } == 0 || ace.is_null() {
                return "unreadable".to_string();
            }
            let header = unsafe { &*(ace as *const ACE_HEADER) };
            let ace_size = header.AceSize as usize;
            if ace_size < std::mem::size_of::<ACE_HEADER>() || ace_size > 64 * 1024 {
                return "unreadable".to_string();
            }

#### EV-008-02
Источник: `../../../rust/src/win.rs:797-806`
Подтверждает: копия DACL повторяет тот же перебор и те же границы, но при сбое возвращает `None`.

        for index in 0..info.AceCount {
            let mut ace: *mut std::ffi::c_void = std::ptr::null_mut();
            if unsafe { GetAce(acl, index, &mut ace) } == 0 || ace.is_null() {
                return None;
            }
            let header = unsafe { &*(ace as *const ACE_HEADER) };
            let ace_size = header.AceSize as usize;
            if ace_size < std::mem::size_of::<ACE_HEADER>() || ace_size > 64 * 1024 {
                return None;
            }

#### EV-008-03
Источник: `../../../rust/src/win.rs:840-851`
Подтверждает: третий цикл снова перебирает ACE и читает тот же флаг наследования, но только для ответа «есть явные ACE».

                for index in 0..info.AceCount {
                    let mut ace: *mut std::ffi::c_void = std::ptr::null_mut();
                    if unsafe { GetAce(acl, index, &mut ace) } == 0 || ace.is_null() {
                        readable = false;
                        break;
                    }
                    let header = unsafe { &*(ace as *const ACE_HEADER) };
                    if (header.AceFlags & 0x10) == 0 {
                        explicit = true;
                        break;
                    }
                }
