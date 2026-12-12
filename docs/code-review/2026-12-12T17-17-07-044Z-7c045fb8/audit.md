# CODE-AUDIT/1

## Основание

**Проект и корень.** `Z:\T\Linkerino` — Linkerino 2.3.14: переносит папку на другой диск и оставляет на старом месте символьную ссылку каталога. Рабочая версия — Rust (edition 2021, `eframe`/`egui`, `windows-sys`), один бинарник `Linkerino` работает и окном, и командной строкой. Видимый срез — Rust-версия: `rust/src/lib.rs`, `rust/src/engine.rs` (2850 строк, движок), `rust/src/win.rs` (1142, слой Win32), `rust/src/main.rs` (1843, окно, CLI, консоль), `rust/tests/engine_tests.rs` (1400 строк, 49 интеграционных тестов), `rust/build.rs`, `rust/Cargo.toml`, `.cargo/config.toml`; 14 модульных тестов — в `engine.rs`, `win.rs` и `main.rs`.

**Цель.** Проверить качество исходников Rust-версии и подготовить план исправлений. Про ускорение: замер не выполнялся, поэтому выводов о скорости и предложений по оптимизации нет (TST-06); для такого замера в проекте есть `scripts/bench-rust.ps1`.

**Источник правил.** Справочник чистого кода: введение (строки 1–35) и все разделы правил (58–269) прочитаны полностью. Соглашения проекта: код и идентификаторы английские, сообщения русские; «один код на одно правило» (`docs/superpowers/specs/2026-11-24-linkerino-design.md`, 2.3.3 и 2.3.14); карта кода — `docs/architecture/CODE_MAP.md`.

## Охват

Прочитано полностью: `rust/src/lib.rs` (2 строки), `rust/src/engine.rs` (2850), `rust/src/win.rs` (1142), `rust/src/main.rs` (1843), `rust/tests/engine_tests.rs` (1400), `rust/build.rs` (20), `rust/Cargo.toml`, `.cargo/config.toml`, `docs/architecture/CODE_MAP.md` (106), `docs/superpowers/specs/2026-11-24-linkerino-design.md` (148), правила проекта `AGENTS.md`.

Не проверено: поведение на приёмниках exFAT/FAT32/ReFS/SMB, Windows 7/8/8.1/11, сбой питания и отключение USB — эти ветки не покрыты тестами и требуют стенда (так же записано в карте кода); производительность не измерялась; C++-версия 1.1 не проверялась — она вне запроса.

Исключено: `rust/target/`, `build/`, `src/` (архивная C++ 1.1), `docs/code-review/` (прошлые отчёты не использованы как основание), `scripts/` — только поиск строк состояния журнала, целиком не читались. История и планы в `docs/superpowers/plans/` не использовались как доказательство текущего поведения.

Проверки не запускались: ни `cargo build`, ни `cargo test`, ни `clippy`, ни `scripts/smoke-rust.ps1`, ни окно. Всё ниже — выводы по чтению исходников и тестов; чтение теста не равно запуску (TST-05). Записанные решения выпуска 2.3.14 (состояния журнала остаются строками, `execute` не делится, три обхода ACL не сводятся) не пересматривались.

## Качество кода
Читаемость: комментарии объясняют причины и ограничения, имена передают роль; мешают одиннадцать копий текста отмены, повтор длинного типа набора созданных объектов в восьми подписях, лишний псевдоним функции и две инструкции в одной строке теста.
Структура: движок, слой Win32 и интерфейс разделены по файлам и вызываются в одном направлении; четыре правила «нельзя переносить» записаны дважды. Дробление `engine.rs` и `main.rs` на модули не предлагается: доказанного дефекта в этом нет.
Переиспользование: помощники `progress_counters`, `missing_levels`, `copy_bytes`, `stream_diff`, `hardlink_key` убирают повторы; остались повтор предиката дескриптора, значения Win32 литералами и копии одного текста отмены.

### AUD-001 — Исправить — ARCH-02, API-02

Место: `rust/src/engine.rs`, четыре правила «нельзя переносить» — `build_plan` (490–509) и `revalidate_plan` (2084–2099).

Факт: запреты «назначение внутри источника», «источник внутри назначения», «системные каталоги Windows», «папка профиля пользователя» записаны дважды — одинаковыми текстами и в одном порядке, но с разными именами переменных (`source`/`dest_parent` и `source_now`/`dest_now`).

Последствие: новое правило или новая формулировка отказа требуют правки в двух местах; расхождение даст разный ответ в предпросмотре и перед первой записью.

Допуск: готово

Риск: подстановка

Договор: сохранён — тексты отказов, их порядок и поля `Plan.error`, `Outcome.message`, `Outcome.detail` остаются прежними на обоих путях.

Исправление и проверка: вынести общее ядро `fn forbidden_location(source: &str, dest_parent: &str, dest_final: &str) -> Option<String>` с теми же четырьмя проверками в том же порядке и теми же `format!`-строками; `build_plan` вызывает его с `(&source, &dest_parent, &dest_final)` вместо строк 490–509, `revalidate_plan` — с `(&source_now, &dest_now, &plan.dest_final)` вместо строк 2084–2099; `Some(text)` записывается в `plan.error` или возвращается как `Err(text)`. Значения, которые каждый путь передаёт, не меняются.

#### EV-001-01

Источник: `../../../rust/src/engine.rs:490-497`
Подтверждает: в `build_plan` первые два правила пары записаны с `plan.error` и `return plan`.

        if under_or_equal(&dest_parent, &source) {
            plan.error = "Папка назначения находится внутри переносимой папки.".into();
            return plan;
        }
        if under_or_equal(&source, &dest_final) {
            plan.error = "Исходная папка находится внутри папки назначения.".into();
            return plan;
        }

#### EV-001-02

Источник: `../../../rust/src/engine.rs:498-509`
Подтверждает: там же — системные каталоги и папка профиля, с теми же текстами.

        if critical_dirs().iter().any(|dir| under_or_equal(&source, dir)) {
            plan.error = format!("Нельзя переносить системные каталоги Windows: {}", source);
            return plan;
        }
        if let Ok(profile) = std::env::var("USERPROFILE") {
            if let Some(canonical_profile) = win::canonical(&profile) {
                if same_path(&source, &canonical_profile) {
                    plan.error = format!("Нельзя переносить папку профиля пользователя целиком: {}", source);
                    return plan;
                }
            }
        }

#### EV-001-03

Источник: `../../../rust/src/engine.rs:2084-2092`
Подтверждает: в `revalidate_plan` первые три правила повторены с теми же текстами и порядком.

        if under_or_equal(&dest_now, &source_now) {
            return Err("Папка назначения находится внутри переносимой папки.".into());
        }
        if under_or_equal(&source_now, &plan.dest_final) {
            return Err("Исходная папка находится внутри папки назначения.".into());
        }
        if critical_dirs().iter().any(|dir| under_or_equal(&source_now, dir)) {
            return Err(format!("Нельзя переносить системные каталоги Windows: {}", source_now));
        }

#### EV-001-04

Источник: `../../../rust/src/engine.rs:2093-2099`
Подтверждает: четвёртое правило повторено с тем же текстом.

        if let Ok(profile) = std::env::var("USERPROFILE") {
            if let Some(canonical_profile) = win::canonical(&profile) {
                if same_path(&source_now, &canonical_profile) {
                    return Err(format!("Нельзя переносить папку профиля пользователя целиком: {}", source_now));
                }
            }
        }

#### EV-001-05

Источник: `../../../rust/src/engine.rs:203-214`
Подтверждает: вложенность определяется общим правилом `under_or_equal`, поэтому оба набора проверок одинаково решают «внутри».

    fn under_or_equal(child: &str, parent: &str) -> bool {
        if parent.is_empty() || child.is_empty() {
            return false;
        }
        let child = path_key(child);
        let parent = path_key(parent);
        if same_path(child, parent) {
            return true;
        }
        // Byte slices only: cutting a UTF-8 string at a byte index used to panic on wide characters.
        win::under_prefix(child, parent)
    }

#### EV-001-06

Источник: `../../../rust/tests/engine_tests.rs:459-463`
Подтверждает: существующий тест фиксирует отказ плана по первому правилу.

        let dest_parent = source.join("sub").join("deeper");
        let plan = engine::build_plan(&source.to_string_lossy(), &dest_parent.to_string_lossy());
        cleanup(&root);
        assert!(!plan.valid, "a destination inside the source must be refused");
        assert!(plan.error.contains("внутри переносимой папки"), "unexpected: {}", plan.error);

#### EV-001-07

Источник: `../../../rust/src/engine.rs:2073-2083`
Подтверждает: `revalidate_plan` сравнивает канонизированный источник, а не введённую строку.

        let Some(source_now) = win::canonical(&plan.source) else {
            return Err(format!("Не удалось открыть исходную папку: {}", plan.source));
        };
        let dest_now = match win::canonical(&plan.dest_parent) {
            Some(value) => value,
            // A folder that is still missing is compared by its resolved future name.
            None => match resolve_future(Path::new(&plan.dest_parent)) {
                Some(value) => value,
                None => return Err(format!("Не удалось открыть папку назначения: {}", plan.dest_parent)),
            },
        };

#### EV-001-08

Источник: `../../../rust/src/engine.rs:308-318`
Подтверждает: список критических каталогов читается из окружения при каждом вызове и канонизируется.

    fn critical_dirs() -> Vec<String> {
        let mut result = Vec::new();
        for name in ["SystemRoot", "ProgramFiles", "ProgramFiles(x86)", "ProgramW6432", "ProgramData"] {
            if let Ok(value) = std::env::var(name) {
                if let Some(canonical) = win::canonical(&value) {
                    result.push(canonical);
                }
            }
        }
        result
    }

#### EV-001-09

Источник: `../../../rust/src/engine.rs:2166-2170`
Подтверждает: отказ `revalidate_plan` превращается в итог «условия изменились», а причина уходит в `detail`.

        if let Err(error) = revalidate_plan(plan) {
            outcome.message = "Условия переноса изменились после проверки. Данные не тронуты.".into();
            outcome.detail = error;
            return outcome;
        }

#### SC-001-01

Сценарий: обычный
Вход: source = `<root>\src\Data`, dest = `<root>\src\Data\sub\deeper`; папки `sub` и `deeper` ещё не существуют.
Получатель: `Plan.error`, который получают окно и `--plan`.
Способ: разбор
- EV-001-05: `under_or_equal(dest_parent, source)` для вложенного пути истинно (сравнение ключей путей и `under_prefix`).
- EV-001-01: при истинном условии в `plan.error` записывается ровно «Папка назначения находится внутри переносимой папки.», затем `return plan`.
- EV-001-06: тест на тот же вход уже ожидает отказ с этим текстом.
Результат: `plan.valid = false`, `plan.error = "Папка назначения находится внутри переносимой папки."`
Сохранение: общая функция возвращает ту же строку для той же пары, а `build_plan` записывает её в то же поле в том же месте; остальные проверки плана не двигаются.

#### SC-001-02

Сценарий: граница
Вход: план построен для source = `<root>\src\Data` и dest = `<root>\dest`; после плана переменная `SystemRoot` (или `ProgramFiles`) указывает на `<root>\src` — внешнее условие изменилось между планом и запуском.
Получатель: `Outcome.message` и `Outcome.detail` после `execute` (окно и командная строка).
Способ: разбор
- EV-001-08: `critical_dirs()` читает переменные окружения при каждом вызове и канонизирует их, поэтому новое значение попадает в проверку.
- EV-001-07: `source_now` — канонизированный исходный путь `<root>\src\Data`.
- EV-001-03: `under_or_equal(source_now, dir)` для `<root>\src` истинно, возвращается `Err("Нельзя переносить системные каталоги Windows: <root>\src\Data")`.
- EV-001-09: `execute` записывает «Условия переноса изменились после проверки. Данные не тронуты.» и причину в `detail`.
Результат: `outcome.message = "Условия переноса изменились после проверки. Данные не тронуты."`, `outcome.detail = "Нельзя переносить системные каталоги Windows: <root>\src\Data"`, записи нет.
Сохранение: общая функция вызывается в том же месте с теми же значениями (`source_now`, `dest_now`, `plan.dest_final`) и возвращает тот же текст; ветка `execute` не меняется.

### AUD-002 — Исправить — ARCH-02, TXT-05

Место: `rust/src/engine.rs`, текст «Отменено пользователем» — 11 мест: 754, 789, 1057, 1151, 1210, 1225, 1402, 1409, 1472, 1513, 2439.

Факт: одна и та же фраза служит причиной ошибки, полем `Outcome.detail` и записью `note=` журнала, но написана одиннадцать раз.

Последствие: формулировку нельзя изменить в одном месте; правка текста требует поиска по файлу, а итог и журнал могут разойтись.

Допуск: готово

Риск: локальный

Договор: сохранён — байты текста и ветки не меняются, `Outcome.detail` и `note=` остаются прежними.

Исправление и проверка: `const CANCELLED: &str = "Отменено пользователем";` в `engine.rs`; все `Err("Отменено пользователем".into())` → `Err(CANCELLED.into())`, `CopyStop::Cancelled => CANCELLED.to_string()`, `outcome.detail = CANCELLED.into()`.

#### EV-002-01

Источник: `../../../rust/src/engine.rs:749-755`
Подтверждает: сканирование возвращает отмену этим текстом.

    fn scan_dir(root: &str, rel: &str, depth: u32, entries: &mut Vec<Entry>, ctx: &mut Ctx) -> Result<(), String> {
        if depth > 512 {
            return Err(format!("Слишком глубокая вложенность каталогов: {}", rel));
        }
        if ctx.cancel_requested() {
            return Err("Отменено пользователем".into());
        }

#### EV-002-02

Источник: `../../../rust/src/engine.rs:1150-1152`
Подтверждает: копирование дерева повторяет тот же текст между файлами.

            if ctx.cancel_requested() {
                return Err("Отменено пользователем".into());
            }

#### EV-002-03

Источник: `../../../rust/src/engine.rs:1400-1403`
Подтверждает: обход набора путей при сверке — третья копия.

        fn walk(root: &str, rel: &str, out: &mut Vec<String>, ctx: &mut Ctx) -> Result<(), String> {
            if ctx.cancel_requested() {
                return Err("Отменено пользователем".into());
            }

#### EV-002-04

Источник: `../../../rust/src/engine.rs:1054-1060`
Подтверждает: отмена, замеченная внутри `copy_bytes`, переводится в тот же текст.

        {
            let mut output = guard.as_file();
            let hash = copy_bytes(&mut reader, &mut output, ctx).map_err(|stop| match stop {
                CopyStop::Cancelled => "Отменено пользователем".to_string(),
                CopyStop::Read(error) => format!("Ошибка чтения {}: {}", source, error),
                CopyStop::Write(error) => format!("Ошибка записи {}: {}", target, error),
            })?;

#### EV-002-05

Источник: `../../../rust/src/engine.rs:2149-2155`
Подтверждает: ветка отмены кладёт текст в `detail` и в `note=` журнала, поэтому текст — часть наблюдаемого результата.

        cleanup_staging(outcome, plan, staging_id, created);
        outcome.cancelled = true;
        outcome.message = cancelled_message.to_string();
        outcome.detail = error.clone();
        journal.leftover = outcome.leftover.clone();
        let _ = journal.save("cancelled", &format!("error={}", error));
    }

#### EV-002-06

Источник: `../../../rust/src/engine.rs:2435-2445`
Подтверждает: отдельная точка отмены перед публикацией пишет тот же текст в `detail` напрямую.

        if ctx.cancel_requested() {
            cleanup_staging(&mut outcome, plan, staging_id, &created);
            outcome.cancelled = true;
            outcome.message = "Отменено до переключения. Оригинал на месте.".into();
            outcome.detail = "Отменено пользователем".into();
            // The cleanup can leave an object behind: the record has to name it, or the next start
            // would not show what stayed on disk.
            journal.leftover = outcome.leftover.clone();
            let _ = journal.save("cancelled", "cancelled before publish");
            return outcome;
        }

#### SC-002-01

Сценарий: обычный
Вход: отмена запрошена до запуска (`Sink::cancelled` возвращает `true`), перенос папки с одним файлом.
Получатель: `Outcome.detail` (окно показывает его при неуспехе, CLI печатает сообщение) и запись журнала `note=`.
Способ: разбор
- EV-002-01: первая же проверка отмены на сканировании возвращает `Err("Отменено пользователем")`.
- EV-002-05: ветка отмены записывает `outcome.detail = error` и `journal.save("cancelled", "error=…")`.
Результат: `outcome.cancelled = true`, `outcome.detail = "Отменено пользователем"`, в журнале `state=cancelled` и `note=error=Отменено пользователем`; временная папка убрана (это же проверяет `cancel_keeps_the_original`).
Сохранение: константа содержит ровно ту же строку, поэтому все поля получают те же байты.

#### SC-002-02

Сценарий: граница
Вход: отмена приходит во время копирования — между файлами, после создания первого файла копии.
Получатель: те же `Outcome.detail` и журнал.
Способ: разбор
- EV-002-02: проверка в цикле копирования возвращает тот же текст.
- EV-002-05: ветка отмены записывает его в `detail` и в журнал.
Результат: `outcome.cancelled = true`, `outcome.detail = "Отменено пользователем"`, состояние журнала `cancelled`.
Сохранение: другой участок даёт тот же литерал; после замены на константу текст и поле не меняются.

### AUD-003 — Исправить — LINK-01, ARCH-01

Место: `rust/src/main.rs`: `write_line` (1360–1371) и уже существующий `handle_is_valid` (1231–1233, используется в `ensure_console`, 1250–1251).

Факт: признак «дескриптор пригоден» уже есть в этом же файле, но `write_line` повторяет его своей проверкой `!handle.is_null() && handle as isize != INVALID_HANDLE` и заводит вторую локальную константу `INVALID_HANDLE = -1`.

Последствие: одна и та же проверка записана в двух формах; изменение признака (например, ещё одно недопустимое значение) требует правки в двух местах.

Допуск: готово

Риск: подстановка

Договор: сохранён — таблица истинности та же (`null` → ложь, `INVALID_HANDLE_VALUE` → ложь, любой другой дескриптор → истина), `GetConsoleMode` вызывается в тех же случаях и в том же порядке.

Исправление и проверка: в `write_line` заменить условие на `if handle_is_valid(handle) && GetConsoleMode(handle, &mut mode) != 0` и удалить локальную `const INVALID_HANDLE: isize = -1;`.

#### EV-003-01

Источник: `../../../rust/src/main.rs:1231-1233`
Подтверждает: готовый предикат уже определён и учитывает оба недопустимых значения.

    fn handle_is_valid(handle: windows_sys::Win32::Foundation::HANDLE) -> bool {
        !handle.is_null() && handle != windows_sys::Win32::Foundation::INVALID_HANDLE_VALUE
    }

#### EV-003-02

Источник: `../../../rust/src/main.rs:1250-1254`
Подтверждает: этот предикат уже используется по назначению в `ensure_console`.

                let output_missing = !handle_is_valid(GetStdHandle(STD_OUTPUT_HANDLE));
                let errors_missing = !handle_is_valid(GetStdHandle(STD_ERROR_HANDLE));
                if output_missing || errors_missing {
                    owned_console = AllocConsole() != 0;
                }

#### EV-003-03

Источник: `../../../rust/src/main.rs:1360-1371`
Подтверждает: `write_line` заново объявляет `INVALID_HANDLE` и повторяет проверку.

    fn write_line(std_id: u32, line: &str) {
        use std::io::Write;
        use windows_sys::Win32::System::Console::{
            GetConsoleMode, GetStdHandle, WriteConsoleW, STD_OUTPUT_HANDLE,
        };
        const INVALID_HANDLE: isize = -1;
        unsafe {
            let handle = GetStdHandle(std_id);
            let mut mode: u32 = 0;
            if !handle.is_null()
                && handle as isize != INVALID_HANDLE
                && GetConsoleMode(handle, &mut mode) != 0

#### EV-003-04

Источник: `../../../rust/src/main.rs:1381-1388`
Подтверждает: при ложном предикате строка уходит в обычный поток.

        let stream: &mut dyn Write = if std_id == STD_OUTPUT_HANDLE {
            &mut std::io::stdout()
        } else {
            &mut std::io::stderr()
        };
        let _ = writeln!(stream, "{}", line);
        let _ = stream.flush();
    }

#### EV-003-05

Источник: `../../../rust/src/main.rs:1372-1380`
Подтверждает: при истинном предикате строка пишется в консоль через `WriteConsoleW`.

            {
                let mut units: Vec<u16> = line.encode_utf16().collect();
                units.push(b'\r' as u16);
                units.push(b'\n' as u16);
                let mut written: u32 = 0;
                WriteConsoleW(handle, units.as_ptr(), units.len() as u32, &mut written, std::ptr::null_mut());
                return;
            }
        }

#### SC-003-01

Сценарий: обычный
Вход: `write_line` с рабочим консольным дескриптором (`GetConsoleMode` возвращает ненулевое значение), например вывод `--version` в консоли родителя.
Получатель: консоль вызывающего.
Способ: разбор
- EV-003-03: предикат истинен, `GetConsoleMode` вызывается и завершается успешно.
- EV-003-05: строка кодируется в UTF-16 с `\r\n` и уходит в `WriteConsoleW`.
Результат: строка выводится в консоль, как и раньше.
Сохранение: `handle_is_valid` для рабочего дескриптора истинен, поэтому ветка и её порядок те же.

#### SC-003-02

Сценарий: граница
Вход: `GetStdHandle` вернул `INVALID_HANDLE_VALUE` (консоли нет, поток перенаправлен).
Получатель: stdout или stderr процесса.
Способ: разбор
- EV-003-03: старая проверка ложна из-за `handle as isize != INVALID_HANDLE`, `GetConsoleMode` не вызывается.
- EV-003-04: строка уходит в `writeln!` и `flush`, ошибка записи игнорируется.
Результат: строка выводится как UTF-8 в стандартный поток.
Сохранение: `handle_is_valid` возвращает ложь на `INVALID_HANDLE_VALUE` (EV-003-01), поэтому новая форма выбирает ту же ветку и не вызывает `GetConsoleMode`.

### AUD-004 — Исправить — TXT-05, ARCH-02

Место: `rust/src/win.rs` (549–550, 491–499, 561–566, 593–597) и `rust/src/engine.rs` (1108, 1117, 2021).

Факт: значения Win32 названы константами в одном модуле и повторены литералами: теги reparse-точек `0xA000000C`/`0xA0000003` объявлены приватно в `win.rs`, но в `engine.rs` записаны числами трижды; код `0x0000000D` (`ERROR_INVALID_DATA`) объявлен локально в трёх функциях `win.rs`.

Последствие: читателю нужно помнить, что `0xA000000C` — символьная ссылка; замена или добавление значения требует правок в нескольких местах, а одинаковые числа в разных ветках легко разойдутся.

Допуск: готово

Риск: подстановка

Договор: сохранён — числовые значения тегов и кода ошибки те же, набор веток копирования, проверки ссылок и очистки не меняется.

Исправление и проверка: сделать `pub const IO_REPARSE_TAG_SYMLINK: u32 = 0xA000000C;` и `pub const IO_REPARSE_TAG_MOUNT_POINT: u32 = 0xA0000003;` доступными из `engine.rs` и использовать их вместо чисел в `copy_reparse` и `link_still_valid`; в `win.rs` объявить один модульный `const INVALID_DATA: u32 = 0x0000_000D;` с существующим комментарием и убрать три локальные копии.

#### EV-004-01

Источник: `../../../rust/src/win.rs:549-552`
Подтверждает: теги уже названы, но видны только внутри модуля.

    const IO_REPARSE_TAG_SYMLINK: u32 = 0xA000000C;
    const IO_REPARSE_TAG_MOUNT_POINT: u32 = 0xA0000003;
    const FSCTL_GET_REPARSE_POINT: u32 = 0x000900A8;
    const FSCTL_SET_REPARSE_POINT: u32 = 0x000900A4;

#### EV-004-02

Источник: `../../../rust/src/engine.rs:1107-1116`
Подтверждает: ветка символьной ссылки сравнивает тег с числом.

    ) -> Result<(), String> {
        if link.tag == 0xA000000C {
            win::symlink(target, &link.link_text, link.is_dir)
                .map_err(|code| format!("Не удалось создать ссылку {}: {}", target, win::error_text(code)))?;
            match win::object_id(target, true) {
                Some(id) => created.insert(id),
                None => return Err(format!("Не удалось подтвердить ссылку {}", target)),
            };
            return Ok(());
        }

#### EV-004-03

Источник: `../../../rust/src/engine.rs:1117-1120`
Подтверждает: ветка junction сравнивает тег со вторым числом.

        if link.tag == 0xA0000003 {
            if !win::create_dir_new(target) {
                return Err(format!("Не удалось создать каталог для junction {}", target));
            }

#### EV-004-04

Источник: `../../../rust/src/engine.rs:2015-2023`
Подтверждает: проверка работоспособности ссылки перед удалением снова сравнивает тег с числом.

    fn link_still_valid(link: &str, target: &str, dest_id: win::ObjectId) -> bool {
        let Some(attrs) = win::attributes(link) else { return false };
        if attrs & win::FILE_ATTRIBUTE_REPARSE_POINT == 0 {
            return false;
        }
        let Ok(reparse) = win::read_reparse(link) else { return false };
        if reparse.tag != 0xA000000C {
            return false;
        }

#### EV-004-05

Источник: `../../../rust/src/win.rs:491-499`
Подтверждает: код ошибки разбора потоков объявлен локально.

        const STREAM_NAME_OFFSET: usize = 24;
        loop {
            const INVALID_DATA: u32 = 0x0000000D;
            let header = match buffer.get(offset..offset + STREAM_NAME_OFFSET) {
                Some(value) => value,
                None => {
                    close(handle);
                    return Err(INVALID_DATA);
                }

#### EV-004-06

Источник: `../../../rust/src/win.rs:561-566`
Подтверждает: вторая локальная копия того же кода в разборе имени ссылки.

    fn read_unicode(raw: &[u8], base: usize, offset: usize, length: usize) -> Result<String, u32> {
        // 0x0D: ERROR_INVALID_DATA - a malformed reparse buffer must never be read past its end.
        const INVALID_DATA: u32 = 0x0000000D;
        if length % 2 != 0 {
            return Err(INVALID_DATA);
        }

#### EV-004-07

Источник: `../../../rust/src/win.rs:593-597`
Подтверждает: третья локальная копия в разборе reparse-блока.

    fn parse_reparse(buffer: &[u8]) -> Result<Reparse, u32> {
        const INVALID_DATA: u32 = 0x0000000D;
        if buffer.len() < 8 {
            return Err(INVALID_DATA);
        }

#### EV-004-08

Источник: `../../../rust/tests/engine_tests.rs:497-503`
Подтверждает: существующий тест фиксирует результат ветки символьной ссылки.

        let plan = engine::build_plan(&source.to_string_lossy(), &dest_parent.to_string_lossy());
        assert!(plan.valid, "{}", plan.error);
        let outcome = engine::execute(&plan, None, &Faults::default());
        assert!(outcome.ok, "{} / {}", outcome.message, outcome.detail);
        let copied = Path::new(&plan.dest_final).join("inner");
        assert!(win::is_reparse(&copied.to_string_lossy()));
        assert!(read(&copied.join("file.txt")) == b"linked payload");

#### EV-004-09

Источник: `../../../rust/tests/engine_tests.rs:1205-1215`
Подтверждает: тест junction фиксирует перезапись цели, то есть работу второй ветки.

        let copied = Path::new(&plan.dest_final).join("mount");
        assert!(win::is_reparse(&copied.to_string_lossy()));
        // The junction must be rewritten to the new location, not copied with the old target text.
        let actual = win::read_reparse(&copied.to_string_lossy()).expect("reparse");
        let expected = win::join(&plan.dest_final, "real");
        assert!(
            win::normalize_target(&actual.substitute).eq_ignore_ascii_case(&expected),
            "junction still points at {}",
            actual.substitute
        );
        assert!(read(&copied.join("file.txt")) == b"inner junction");

#### EV-004-10

Источник: `../../../rust/tests/engine_tests.rs:146-153`
Подтверждает: успешный перенос с проверкой ссылки в очистке удаляет резерв.

        assert!(!win::path_exists(&plan.staging));
        assert!(outcome.message.contains("Готово"), "unexpected message: {}", outcome.message);
        assert!(
            !win::path_exists(&plan.backup),
            "backup must be gone after a successful transfer (leftover: {})",
            outcome.leftover
        );
        assert!(outcome.leftover.is_empty(), "unexpected leftover: {}", outcome.leftover);

#### EV-004-11

Источник: `../../../rust/src/engine.rs:706-708`
Подтверждает: код ошибки потоков попадает в текст отказа, поэтому его значение — часть наблюдаемого результата.

    fn list_streams(path: &str) -> Result<Vec<StreamInfo>, String> {
        let streams = win::streams(path)
            .map_err(|code| format!("Не удалось перечислить потоки {}: {}", path, win::error_text(code)))?;

#### SC-004-01

Сценарий: обычный
Вход: папка с внутренней символьной ссылкой `inner` на `data\file.txt`.
Получатель: опубликованная копия и `Outcome` переноса.
Способ: разбор
- EV-004-02: тег ссылки равен `0xA000000C`, поэтому вызывается `win::symlink` с новой целью.
- EV-004-08: тест на тот же вход подтверждает reparse-точку в копии и читаемое содержимое.
Результат: `outcome.ok = true`, `copied\inner` — ссылка, `file.txt` читается.
Сохранение: `win::IO_REPARSE_TAG_SYMLINK` содержит то же число, ветка и вызовы те же.

#### SC-004-02

Сценарий: граница
Вход: папка с junction `mount` на `real` внутри переносимой папки.
Получатель: копия на новом месте.
Способ: разбор
- EV-004-03: тег `0xA0000003` выбирает ветку junction, блок пересобирается через `junction_block`.
- EV-004-09: тест фиксирует, что цель указывает на `<новое место>\real`, а содержимое читается.
Результат: junction в копии ведёт на новое место.
Сохранение: `win::IO_REPARSE_TAG_MOUNT_POINT` содержит то же число, порядок веток прежний.

#### SC-004-03

Сценарий: обычный
Вход: успешный перенос, при котором очистка решает, работает ли ссылка на старом месте.
Получатель: решение об удалении резерва (`Outcome.leftover`, `Outcome.ok`).
Способ: разбор
- EV-004-04: ссылка считается рабочей только при теге `0xA000000C` и совпадении цели и идентификатора.
- EV-004-10: тест подтверждает, что после успеха резерв удалён и остатка нет.
Результат: `outcome.ok = true`, `plan.backup` отсутствует, `outcome.leftover` пуст.
Сохранение: именованная константа содержит то же значение, проверка и её место не меняются.

#### SC-004-04

Сценарий: граница
Вход: ответ системы о потоках, в котором длина имени нечётна (буфер повреждён или подменён); такая форма отклоняется защитной проверкой.
Получатель: `win::streams` → `list_streams` → текст отказа.
Способ: разбор
- EV-004-05: `name_bytes % 2 == 0` не выполняется, возвращается `Err(0x0000000D)`.
- EV-004-06: та же защита в разборе имени ссылки использует тот же код.
- EV-004-07: `parse_reparse` использует его же на коротком блоке.
- EV-004-11: код попадает в текст «Не удалось перечислить потоки <путь>: code 13: <системный текст>».
Результат: `Err(0x0000000D)` и отказ с кодом 13; других изменений нет.
Сохранение: общая константа равна `0x0000_000D`, поэтому код и текст ошибки те же; сценарий проверен разбором ветки, потому что такой вход даёт только сбой или подмена ответа системы.

### AUD-005 — На усмотрение — TXT-01, FMT-04

Место: `rust/src/engine.rs`: подписи с `created: &std::collections::HashSet<win::ObjectId>` — 1037, 1106, 1147, 1765, 1774, 1781, 2121, 2139; создание — 2229.

Факт: полный путь типа повторяется в восьми подписях, а роль набора («объекты, созданные этой операцией») в типе не видна.

Последствие: читатель разбирает длинный тип в каждой подписи; при смене типа правка нужна в восьми местах.

Допуск: готово

Риск: локальный

Договор: внутренний — псевдоним типа не меняет ни одного значения и ни одной ветки.

Исправление и проверка: `type CreatedObjects = std::collections::HashSet<win::ObjectId>;` рядом с `Entry`/`Caps`; в подписях `created: &CreatedObjects` и `created: &mut CreatedObjects`, создание — `let mut created: CreatedObjects = CreatedObjects::new();`.

#### EV-005-01

Источник: `../../../rust/src/engine.rs:1031-1039`
Подтверждает: тип набора записан полностью в подписи копирования файла.

    fn copy_file(
        source: &str,
        target: &str,
        entry: &mut Entry,
        ctx: &mut Ctx,
        caps: &Caps,
        created: &mut std::collections::HashSet<win::ObjectId>,
        faults: &Faults,
    ) -> Result<(), String> {

#### EV-005-02

Источник: `../../../rust/src/engine.rs:1141-1148`
Подтверждает: та же запись в подписи копирования дерева.

    fn copy_tree(
        plan: &Plan,
        entries: &mut [Entry],
        ctx: &mut Ctx,
        faults: &Faults,
        caps: &Caps,
        created: &mut std::collections::HashSet<win::ObjectId>,
    ) -> Result<(), String> {

#### EV-005-03

Источник: `../../../rust/src/engine.rs:1761-1770`
Подтверждает: и в очистке временной папки.

    fn cleanup_staging(
        outcome: &mut Outcome,
        plan: &Plan,
        staging_id: win::ObjectId,
        created: &std::collections::HashSet<win::ObjectId>,
    ) {
        if !remove_tree(&plan.staging, staging_id, created) {
            outcome.leftover = plan.staging.clone();
        }
    }

#### EV-005-04

Источник: `../../../rust/src/engine.rs:2116-2127`
Подтверждает: повторяется и в помощнике отказа до публикации.

    fn fail_before_publish(
        outcome: &mut Outcome,
        journal: &mut Journal,
        plan: &Plan,
        staging_id: win::ObjectId,
        created: &std::collections::HashSet<win::ObjectId>,
        message: &str,
        error: String,
    ) {
        cleanup_staging(outcome, plan, staging_id, created);
        fail_transfer(outcome, journal, message.to_string(), error, "failed");
    }

#### EV-005-05

Источник: `../../../rust/src/engine.rs:2229-2230`
Подтверждает: тот же полный тип и в месте создания набора.

        let mut created: std::collections::HashSet<win::ObjectId> = std::collections::HashSet::new();
        created.insert(staging_id);

#### EV-005-06

Источник: `../../../rust/src/engine.rs:1047-1050`
Подтверждает: идентификатор созданного файла сразу попадает в набор.

        // Registered right after creation: a failure below must still be able to clean this object up.
        let created_id = guard.id().ok_or_else(|| format!("Не удалось подтвердить {}", target))?;
        created.insert(created_id);
        if faults.copy_failure_after_create {

#### EV-005-07

Источник: `../../../rust/src/engine.rs:1798-1802`
Подтверждает: очистка удаляет только то, что записано в наборе.

        // A foreign object inside the temporary folder is not ours: keep it and stop, so the path can
        // be shown to the user instead of being deleted silently.
        if !created.contains(&handle_id) {
            return false;
        }

#### SC-005-01

Сценарий: обычный
Вход: папка с одним файлом, перенос на другое место.
Получатель: очистка временной папки и итог переноса.
Способ: разбор
- EV-005-06: после создания файла в наборе появляется его идентификатор.
- EV-005-07: очистка удаляет объект только при наличии идентификатора в наборе.
Результат: временная папка удалена, `outcome.ok = true`; иначе остался бы `outcome.leftover`.
Сохранение: псевдоним типа — то же самое множество с теми же значениями, поэтому `contains` и вставки работают как раньше.

### AUD-006 — На усмотрение — FLOW-02

Место: `rust/src/engine.rs:2189` — `let fail = fail_transfer;`; вызовы через псевдоним — 2197, 2207, 2214, 2225, 2462, 2468, 2478, 2491, 2499, 2511, 2530, 2537, 2558.

Факт: локальный псевдоним ничего не добавляет: он короче имени функции, но не описывает роль, а поиск по `fail_transfer` больше не находит эти вызовы.

Последствие: лишний уровень при чтении `execute`; при поиске всех отказов нужно помнить о псевдониме.

Допуск: готово

Риск: локальный

Договор: внутренний — вызывается та же функция с теми же аргументами в том же порядке.

Исправление и проверка: удалить строку `let fail = fail_transfer;` и вызывать `fail_transfer(...)` в перечисленных местах.

#### EV-006-01

Источник: `../../../rust/src/engine.rs:2189-2198`
Подтверждает: псевдоним объявлен и сразу используется для отказа предпроверки.

        let fail = fail_transfer;

        // Preflight: can we create a directory symlink next to the source?
        ctx.phase = Phase::Validate;
        ctx.item = "Проверка прав на ссылку".into();
        ctx.report(true);
        let probe_link = win::join(&plan.source_parent, &format!(".linkerino-probe-{}", guid()));
        if let Err(code) = win::symlink(&probe_link, &plan.dest_final, true) {
            fail(&mut outcome, &mut journal, "Не удалось проверить возможность создать ссылку. Перенос не начат, данные не тронуты.".into(),
                 win::error_text(code), "failed");

#### EV-006-02

Источник: `../../../rust/src/engine.rs:2525-2532`
Подтверждает: через псевдоним идёт и отказ создания ссылки.

        if let Err(code) = link_result {
            let detail = win::error_text(code);
            let (message, leftover) = undo_link(plan, dest_id, true);
            let state = if leftover == plan.backup { "relink-failed-leftover" } else { "relink-failed" };
            outcome.leftover = leftover;
            fail(&mut outcome, &mut journal, message, detail, state);
            return outcome;
        }

#### EV-006-03

Источник: `../../../rust/src/engine.rs:2670-2677`
Подтверждает: текст этого отказа и путь остатка формирует `undo_link`.

        if restored {
            let message = if creation_failed {
                "Ссылку создать не удалось. Исходная папка восстановлена, проверенная копия осталась на новом месте.".to_string()
            } else {
                "Ссылка не прошла проверку и удалена. Исходная папка восстановлена, проверенная копия осталась на новом месте.".to_string()
            };
            return (message, plan.dest_final.clone());
        }

#### EV-006-04

Источник: `../../../rust/tests/engine_tests.rs:600-605`
Подтверждает: тест на этот вход фиксирует откат источника и сохранённую копию.

        let faults = Faults { link_failure: true, ..Default::default() };
        let outcome = engine::execute(&plan, None, &faults);
        assert!(!outcome.ok);
        assert!(!win::is_reparse(&source.to_string_lossy()), "source must stay a real folder");
        assert!(read(&source.join("file.txt")) == b"payload");
        assert!(Path::new(&plan.dest_final).join("file.txt").exists());

#### SC-006-01

Сценарий: обычный
Вход: `Faults { link_failure: true }` — создание ссылки после переименования оригинала не удаётся.
Получатель: `Outcome` переноса (окно и CLI).
Способ: разбор
- EV-006-02: ветка отказа зовёт `undo_link` и затем `fail(...)`.
- EV-006-03: `undo_link` возвращает точный текст и путь копии.
- EV-006-04: тест на тот же вход подтверждает, что источник снова обычная папка, данные на месте, копия существует.
Результат: `outcome.ok = false`, `outcome.message = "Ссылку создать не удалось. Исходная папка восстановлена, проверенная копия осталась на новом месте."`, `outcome.leftover = plan.dest_final`, исходная папка не ссылка.
Сохранение: после удаления псевдонима вызывается та же `fail_transfer` с теми же аргументами в том же месте.

### AUD-007 — На усмотрение — FMT-04

Место: `rust/tests/engine_tests.rs:1340`.

Факт: объявление функции и первая инструкция тела стоят в одной строке.

Последствие: нарушен стиль файла (одна инструкция на строку); такая строка хуже читается и даёт шум в diff.

Допуск: готово

Риск: локальный

Договор: внутренний — перенос строки не меняет инструкции и их порядок.

Исправление и проверка: разбить строку 1340 на `fn hard_link_outside_the_folder_is_reported() {` и `    let root = temp_root();`.

#### EV-007-01

Источник: `../../../rust/tests/engine_tests.rs:1339-1341`
Подтверждает: две инструкции в одной строке.

    #[test]
    fn hard_link_outside_the_folder_is_reported() {    let root = temp_root();
        require_symlinks(&root);

#### EV-007-02

Источник: `../../../rust/tests/engine_tests.rs:1351-1358`
Подтверждает: что именно проверяет этот тест, чтобы правка не задела ожидания.

        let outcome = engine::execute(&plan, None, &Faults::default());
        let notes = outcome.notes.clone();
        let backup_exists = win::path_exists(&plan.backup);
        cleanup(&root);
        assert!(outcome.ok, "{} / {}", outcome.message, outcome.detail);
        assert!(notes.contains("за пределы папки"), "the report must mention the unsaved link: {:?}", notes);
        // Nothing was lost: the outside name kept the object, so the backup is not kept for it.
        assert!(!backup_exists, "the backup is not needed when no data was lost");

#### SC-007-01

Сценарий: обычный
Вход: папка `Data` с файлом `inside.txt`, у которого есть второе имя `outside.txt` вне папки.
Получатель: `Outcome.notes` и `Outcome.ok`.
Способ: разбор
- EV-007-01: перенос строки касается только объявления функции.
- EV-007-02: тест на этот вход ожидает `outcome.ok = true` и упоминание «за пределы папки» в `notes`.
Результат: `outcome.ok = true`, `notes` содержит «Жёсткие ссылки за пределы папки не сохранены: 1 файл(ов)…», резерв удалён.
Сохранение: инструкции и их порядок те же, меняется только расположение перевода строки.

### AUD-008 — На усмотрение — FLOW-01, ARCH-08

Место: `rust/src/engine.rs:2134-2144` (`stop_before_publish`), вызовы — 2245, 2368, 2415, 2427.

Факт: у помощника девять параметров и `#[allow(clippy::too_many_arguments)]`; каждый отказ до публикации передаёт один и тот же набор (`outcome`, `journal`, `plan`, `staging_id`, `created`) плюс две строки сообщений и ошибку.

Последствие: новый вид отказа требует повторить семь аргументов; рядом стоят две строки с похожим смыслом (`cancelled_message` и `message`), которые легко перепутать.

Допуск: сверка

Ограничение: форма группировки (структура контекста, методы или отдельный тип отчёта) — решение о внутреннем API; правка затронет около пятнадцати мест вызова и не проверена отдельным сценарием, поэтому в план не включена.

#### EV-008-01

Источник: `../../../rust/src/engine.rs:2133-2144`
Подтверждает: девять параметров и подавление предупреждения.

    #[allow(clippy::too_many_arguments)]
    fn stop_before_publish(
        outcome: &mut Outcome,
        journal: &mut Journal,
        plan: &Plan,
        staging_id: win::ObjectId,
        created: &std::collections::HashSet<win::ObjectId>,
        cancelled: bool,
        cancelled_message: &str,
        message: &str,
        error: String,
    ) {

#### EV-008-02

Источник: `../../../rust/src/engine.rs:2414-2420`
Подтверждает: типичный вызов повторяет весь набор и две строки подряд.

        if let Err(error) = verify_tree(&plan.staging, &entries, &mut ctx, &caps) {
            stop_before_publish(&mut outcome, &mut journal, plan, staging_id, &created, ctx.cancelled,
                "Отменено во время сверки. Оригинал на месте.",
                "Сверка копии не прошла. Оригинал не изменён.",
                error);
            return outcome;
        }

### AUD-009 — На усмотрение — FLOW-02

Место: `rust/src/engine.rs:930-1000` — `probe_caps`.

Факт: одна функция последовательно выполняет шесть проб (именованные потоки, потоки каталога, ACL, жёсткие ссылки, сохранение даты создания, ссылка), каждая создаёт и удаляет объекты и меняет поля `Caps`.

Последствие: основной сценарий пробы читается тяжело; при добавлении пробы легко нарушить порядок создания и удаления объектов.

Допуск: сверка

Ограничение: пробы выполняются только на приёмнике, который не является локальным NTFS (ранний возврат для локального NTFS), а такие ветки тестами не покрыты; выделение проб требует проверки на exFAT/ReFS/SMB, поэтому в план не включено.

#### EV-009-01

Источник: `../../../rust/src/engine.rs:930-941`
Подтверждает: ранний возврат для локального NTFS и объявление всех полей возможностей.

    fn probe_caps(parent: &str) -> Result<Caps, String> {
        let info = win::volume_info(parent).ok_or_else(|| format!("Не удалось определить том: {}", parent))?;
        let fs_name = info.fs.clone();
        let is_ntfs = fs_name.eq_ignore_ascii_case("NTFS");
        let mut caps = Caps {
            fs: fs_name.clone(),
            remote: info.remote,
            attr_mask: if is_ntfs { ATTR_MASK_NTFS } else { ATTR_MASK_FAT },
            tolerance_ms: if is_ntfs { if info.remote { 2000 } else { 0 } } else { 2000 },
            check_created: is_ntfs,
            ..Default::default()
        };

#### EV-009-02

Источник: `../../../rust/src/engine.rs:961-971`
Подтверждает: проба потоков каталога с вложенными условиями и удалением объекта.

        // Directory streams: create a temporary directory and write a stream into it.
        let probe_dir = win::join(parent, &format!(".linkerino-dirprobe-{}", guid()));
        if win::create_dir(&probe_dir) {
            let dir_stream = stream_path(&probe_dir, "probe");
            if win::write_whole(&dir_stream, b"dirprobe") {
                if let Some(data) = win::read_whole(&dir_stream) {
                    caps.dir_streams = data == b"dirprobe";
                }
            }
            let _ = win::delete_dir(&probe_dir);
        }

#### EV-009-03

Источник: `../../../rust/src/engine.rs:983-991`
Подтверждает: ещё одна проба с собственным порогом и удалением объекта.

        // Creation time persistence.
        let stamp: u64 = 125911584000000000; // 2000-01-01 in FILETIME units
        if win::set_times(&probe_file, stamp, stamp, stamp) {
            if let Some(info) = win::file_info(&probe_file, false) {
                let difference = info.created.abs_diff(stamp);
                caps.check_created = difference <= 2000 * 10_000;
            }
        }
        let _ = win::delete_file(&probe_file);

### AUD-010 — На усмотрение — API-04, FIX-04

Место: `rust/src/engine.rs:13-24` (`Phase`), `33-39` (его тексты), `rust/src/win.rs:343-349` (`Guard::sync`).

Факт: `Phase::Done`, `Phase::Failed` и `Phase::Cancelled` объявлены публично и имеют русские тексты, но не присваиваются: `execute` выставляет только семь фаз (2192, 2240, 2362, 2406, 2457, 2486, 2553), а последняя выставленная фаза — `Cleanup`. `win::Guard::sync` тоже не вызывается ни в исходниках, ни в тестах.

Последствие: читатель `Phase::text()` видит тексты «Готово», «Ошибка», «Отменено», которых в интерфейсе не бывает; мёртвый публичный метод расширяет API без причины.

Допуск: сверка

Ограничение: элементы публичные (`pub enum Phase`, `pub fn sync`), внешних потребителей библиотеки проверить нельзя, а удаление — изменение публичного API. Нужно решение: удалить или оставить с пояснением; в план не включено.

#### EV-010-01

Источник: `../../../rust/src/engine.rs:13-24`
Подтверждает: три варианта объявлены наравне с рабочими.

    #[derive(Clone, Copy, PartialEq, Eq, Debug)]
    pub enum Phase {
        Validate,
        Scan,
        Copy,
        Verify,
        Publish,
        Link,
        Cleanup,
        Done,
        Failed,
        Cancelled,

#### EV-010-02

Источник: `../../../rust/src/engine.rs:33-39`
Подтверждает: для них есть русские тексты.

                Phase::Verify => "Сверка копии",
                Phase::Publish => "Публикация копии",
                Phase::Link => "Создание ссылки",
                Phase::Cleanup => "Удаление старого экземпляра",
                Phase::Done => "Готово",
                Phase::Failed => "Ошибка",
                Phase::Cancelled => "Отменено",

#### EV-010-03

Источник: `../../../rust/src/engine.rs:2552-2555`
Подтверждает: последняя выставляемая фаза — `Cleanup`, а не `Done`.

        // Cleanup.
        ctx.phase = Phase::Cleanup;
        ctx.item = plan.dest_final.clone();
        ctx.report(true);

#### EV-010-04

Источник: `../../../rust/src/win.rs:343-349`
Подтверждает: публичный метод, у которого нет вызовов в крейте.

        pub fn set_dacl_from(&self, source: &str) -> bool {
            copy_dacl_to_handle(source, self.handle)
        }

        pub fn sync(&self) -> bool {
            unsafe { FlushFileBuffers(self.handle) != 0 }
        }
