# CODE-AUDIT/1

## Основание

Linkerino — переносимая программа Windows: переносит выбранную папку на другой диск и оставляет на старом месте символьную ссылку каталога. Копия сверяется по набору путей, метаданным и SHA-256 до публикации; резерв удаляется только после повторной проверки на том же дескрипторе; журнал восстановления лежит в `%LOCALAPPDATA%\Linkerino`. Рабочая версия — 2.3.2 на Rust (`eframe`/`egui`, `windows-sys`), точка входа `rust/src/main.rs` (окно и CLI). Сборка C++17/Win32 1.1 (`src/`, `src/tests/`) объявлена архивной в README и в карте кода.

Цель — проверить читаемость, структуру, переиспользование, связи и типы и подготовить план исправлений без изменения поведения. Источник правил — справочник навыка (`clean-code-reference.md`) вместе с правилами проекта (`AGENTS.md`, `README.md`, `docs/architecture/CODE_MAP.md`); правила проекта не расширяют полномочия ревью.

## Охват

- Прочитано полностью: `rust/src/engine.rs` (2393 строки), `rust/src/win.rs` (1134), `rust/src/main.rs` (1678), `rust/src/lib.rs`, `rust/build.rs`, `rust/tests/engine_tests.rs` (891), `rust/Cargo.toml`, `CMakeLists.txt`, `src/engine.h`, `README.md`, `docs/architecture/CODE_MAP.md`, `AGENTS.md`.
- Не проверено: реализация C++ 1.1 (`src/win_util.*`, `src/engine.cpp`, `src/main_win32.cpp`, `src/tests/test_main.cpp`) — по README и карте кода архивная, дальше `src/engine.h` не читалась; скрипты `scripts/*`; спецификация и план `docs/superpowers/*`; конфигурация CI.
- Исключено с причиной: `build/`, `rust/target/` (сборочный вывод), `rust/assets/`, `docs/images/` (бинарные файлы), `docs/code-review/` (кроме этого отчёта).
- Группы правил: основной проход по ARCH, FLOW, TXT, API, TST; LINK, TYPE, BUG, FMT — в применимых местах прочитанного кода. Подтверждённых нарушений TYPE и BUG не зафиксировано; корректность поведения отдельно не аудировалась.
- Проверки не запускались: сборка, тесты, скрипты и приложение не выполнялись. Выводы получены чтением исходников и существующих тестов; чтение теста не равно запуску.

## Качество кода
Читаемость: имена и комментарии точные; мешают дубли мелких правил и два значения, оставшиеся после правок.
Структура: слои разделены по ответственности; в длинных функциях есть повторяющиеся блоки отказа и одна недостижимая проверка.
Переиспользование: готовые средства есть, но часть мест обходит их и повторяет то же правило второй раз.

### AUD-001 — Исправить — ARCH-02

Место: `../../../rust/src/engine.rs` — сборка пути по относительному пути: 474, 517, 842, 856, 862, 936, 987, 1087, 1100, 1192, 1576–1577, 1600.

Факт: в двенадцати местах повторено `if <rel>.is_empty() { base } else { win::join(base, <rel>) }`, хотя `win::join` уже возвращает `base` при пустом втором аргументе и `name` при пустом первом. Там же, в `verify_reparse`, тот же путь собирается прямым вызовом `win::join`.

Последствие: правило «пустой относительный путь означает корень» записано дважды в каждом месте. Новое место легко напишет `format!` с разделителем, а изменение правила придётся вносить в двенадцать ветвей.

Допуск: готово
Риск: подстановка
Договор: сохранён — для непустого `rel` `win::join` даёт то же `base\rel`; для пустого возвращает `base` без изменений, как и текущая ветка.

Исправление и проверка: заменить все двенадцать условий вызовом `win::join`; проверку `if !rel.is_empty()` (845) оставить — она решает, создавать ли каталог, а не как собрать путь.

#### EV-001-01

Источник: `../../../rust/src/win.rs:1056-1064`
Подтверждает: `win::join` уже обрабатывает оба пустых аргумента, поэтому внешнее условие ничего не добавляет.

    pub fn join(base: &str, name: &str) -> String {
        if base.is_empty() {
            return name.to_string();
        }
        if name.is_empty() {
            return base.to_string();
        }
        format!("{}\\{}", base.trim_end_matches('\\'), name)
    }

#### EV-001-02

Источник: `../../../rust/src/engine.rs:474`
Подтверждает: при сканировании путь ребёнка собирается через условие на пустой `rel`.

        let plain = if rel.is_empty() { root.to_string() } else { win::join(root, rel) };

#### EV-001-03

Источник: `../../../rust/src/engine.rs:948-949`
Подтверждает: соседняя функция в том же файле обходится без условия и вызывает `win::join` напрямую.

    fn verify_reparse(root: &str, entry: &Entry, caps: &Caps) -> Result<(), String> {
        let plain = win::join(root, &entry.rel);

#### EV-001-04

Источник: `../../../rust/src/engine.rs:1576-1577`
Подтверждает: во время удаления резерва та же сборка пути повторена снова, уже для пути копии.

            let dest_plain =
                if entry.rel.is_empty() { plan.dest_final.clone() } else { win::join(&plan.dest_final, &entry.rel) };

#### SC-001-01

Сценарий: обычный
Вход: относительный путь `nested\more.txt`, корень `C:\dest\Data`.
Получатель: чтение объекта при сверке копии (`win::file_info` в `verify_entry`).
Способ: разбор
- EV-001-02: при непустом `rel` текущая ветка вызывает `win::join(root, rel)`.
- EV-001-01: `join` собирает `format!("{}\\{}", base.trim_end_matches('\\'), name)` → `C:\dest\Data\nested\more.txt`.
Результат: `C:\dest\Data\nested\more.txt`
Сохранение: замена убирает только внешнее условие; для непустого `rel` вызывается тот же `win::join` с теми же аргументами.

#### SC-001-02

Сценарий: граница
Вход: относительный путь пуст (корневая запись), корень `C:\dest\Data`.
Получатель: тот же.
Способ: разбор
- EV-001-04: текущая ветка при пустом `rel` возвращает копию `base`.
- EV-001-01: `join` при пустом `name` возвращает `base.to_string()`.
Результат: `C:\dest\Data`
Сохранение: `join` сам обрабатывает пустое имя и не добавляет завершающий разделитель — именно этим замена отличается от записи через `format!`.

### AUD-002 — Исправить — ARCH-02

Место: `../../../rust/src/main.rs` — доля прогресса: окно 525–532, командная строка 1177–1184.

Факт: обе реализации одинаково выбирают пару счётчиков — байты, иначе файлы, иначе ноль — и каждая делит по-своему: окно как `f32` с ограничением 0..1, CLI целочисленно в проценты.

Последствие: изменение правила (приоритет счётчиков, учёт пропущенных жёстких ссылок) требует двух правок; окно и консоль начнут показывать разную долю одного и того же переноса.

Допуск: готово
Риск: подстановка
Договор: сохранён — хелпер возвращает только выбранную пару; окно по-прежнему делит как `f32` и ограничивает 0..1, CLI — целочисленно и с шагом 10%.

Исправление и проверка: `fn progress_counters(&engine::Progress) -> (u64, u64)` рядом с `Msg`; окно и `CliSink::progress` берут пару из него, форматирование остаётся у каждого получателя.

#### EV-002-01

Источник: `../../../rust/src/main.rs:525-532`
Подтверждает: окно выбирает счётчики, делит их как `f32` и ограничивает результат.

                            let percent = if progress.bytes_total > 0 {
                                progress.bytes_done as f32 / progress.bytes_total as f32
                            } else if progress.files_total > 0 {
                                progress.files_done as f32 / progress.files_total as f32
                            } else {
                                0.0
                            };
                            self.percent = percent.clamp(0.0, 1.0);

#### EV-002-02

Источник: `../../../rust/src/main.rs:1177-1183`
Подтверждает: CLI выбирает те же счётчики и делит их целочисленно в проценты.

            let percent = if progress.bytes_total > 0 {
                (progress.bytes_done.saturating_mul(100) / progress.bytes_total) as u32
            } else if progress.files_total > 0 {
                (progress.files_done.saturating_mul(100) / progress.files_total) as u32
            } else {
                0
            };

#### EV-002-03

Источник: `../../../rust/src/main.rs:794-796`
Подтверждает: подпись окна — это `self.percent`, умноженный на 100 и округлённый.

                                    ui.add_space(12.0);
                                    let percent = (self.percent * 100.0).round() as i32;
                                    ui.label(egui::RichText::new(format!("{}%", percent)).size(10.5).color(self.palette.muted));

#### EV-002-04

Источник: `../../../rust/src/main.rs:1196-1204`
Подтверждает: CLI печатает процент и пропускает строку только при том же шаге 10% и той же фазе.

            if !phase_changed && self.last_bucket.load(Ordering::Relaxed) == bucket {
                return;
            }
            self.last_bucket.store(bucket, Ordering::Relaxed);
            if progress.item.is_empty() {
                cli_err(&format!("[{}] {}%", progress.phase.text(), percent));
            } else {
                cli_err(&format!("[{}] {}% {}", progress.phase.text(), percent, shorten_path(&progress.item, 70)));
            }

#### SC-002-01

Сценарий: обычный
Вход: `phase = Copy`, `bytes_done = 250`, `bytes_total = 1000`, `files_done = 1`, `files_total = 4`.
Получатель: `App::pump` → `self.percent` и подпись процента в окне.
Способ: разбор
- EV-002-01: `bytes_total > 0`, поэтому берётся `bytes_done / bytes_total` → 250 / 1000 = 0.25, затем `clamp(0.0, 1.0)` оставляет 0.25.
- EV-002-03: подпись — `(0.25 * 100.0).round() as i32` → 25.
Результат: 0.25 в полосе и «25%» в подписи.
Сохранение: хелпер возвращает ту же пару (250, 1000); окно продолжает делить как `f32` и ограничивать 0..1.

#### SC-002-02

Сценарий: граница
Вход: `bytes_done = 0`, `bytes_total = 0`, `files_done = 1`, `files_total = 4`.
Получатель: тот же.
Способ: разбор
- EV-002-01: первая ветка не выполняется (`bytes_total` не больше нуля), работает вторая → 1 / 4 = 0.25.
- EV-002-03: подпись → 25.
Результат: 0.25 и «25%».
Сохранение: хелпер выбирает ту же вторую ветку, окно делит так же.

#### SC-002-03

Сценарий: обычный
Вход: `phase = Copy`, `bytes_done = 250`, `bytes_total = 1000`, `item = "file.bin"`.
Получатель: `CliSink::progress` → строка в stderr.
Способ: разбор
- EV-002-02: `bytes_total > 0` → 250 * 100 / 1000 = 25.
- EV-002-04: шаг 20 отличается от прежнего значения, `item` не пуст → печатается `[Копирование] 25% file.bin`.
Результат: `[Копирование] 25% file.bin`
Сохранение: целочисленное деление и шаг 10% остаются у CLI; хелпер даёт ту же пару счётчиков.

#### SC-002-04

Сценарий: граница
Вход: `bytes_done = 0`, `bytes_total = 0`, `files_done = 1`, `files_total = 4`, `item = ""`.
Получатель: тот же.
Способ: разбор
- EV-002-02: первая ветка не выполняется, работает вторая → 1 * 100 / 4 = 25.
- EV-002-04: `item` пуст → печатается `[Копирование] 25%`.
Результат: `[Копирование] 25%`
Сохранение: та же ветка выбора счётчиков и тот же формат строки.

### AUD-003 — Исправить — ARCH-02

Место: `../../../rust/src/engine.rs` — потоки: сбор и хэширование 492–500 и 590–598; сравнение набора имён 1029–1035, 1056–1062 и 1510–1516.

Факт: перечисление потоков с хэшированием и сравнение длины с отсортированными именами написаны по одному образцу в пяти местах; различаются только объект (файл, каталог, резерв) и тексты ошибок.

Последствие: правка образца (новое поле `StreamInfo`, другой способ чтения ошибки) не доходит до остальных мест; тексты уже расходятся и поддерживаются вручную.

Допуск: готово
Риск: подстановка
Договор: сохранён — хелперы выполняют те же операции в том же порядке: `win::streams`, затем `hash_file` по `stream_path` для каждого потока; сравнение — та же длина и те же отсортированные имена; свои тексты ошибок остаются у вызывающих.

Исправление и проверка: `collect_streams(path, ctx)` для сбора; `stream_diff(actual, expected) -> Same | Length | Names` для сравнения; каждый вызывающий отображает вариант в свой текст.

#### EV-003-01

Источник: `../../../rust/src/engine.rs:492-500`
Подтверждает: при сканировании каталог собирает потоки и тут же считает хэш каждого.

        dir.streams = win::streams(&plain)
            .map_err(|code| format!("Не удалось перечислить потоки {}: {}", plain, win::error_text(code)))?
            .into_iter()
            .map(|s| StreamInfo { name: s.name, size: s.size, hash: String::new() })
            .collect();
        for stream in dir.streams.iter_mut() {
            let path = stream_path(&plain, &stream.name);
            stream.hash = hash_file(&path, ctx).map_err(|e| format!("Ошибка чтения потока {}: {}", path, e))?;
        }

#### EV-003-02

Источник: `../../../rust/src/engine.rs:590-598`
Подтверждает: файл собирает потоки тем же кодом с теми же текстами ошибок.

            file.streams = win::streams(&child_plain)
                .map_err(|code| format!("Не удалось перечислить потоки {}: {}", child_plain, win::error_text(code)))?
                .into_iter()
                .map(|s| StreamInfo { name: s.name, size: s.size, hash: String::new() })
                .collect();
            for stream in file.streams.iter_mut() {
                let path = stream_path(&child_plain, &stream.name);
                stream.hash = hash_file(&path, ctx).map_err(|e| format!("Ошибка чтения потока {}: {}", path, e))?;
            }

#### EV-003-03

Источник: `../../../rust/src/engine.rs:1029-1035`
Подтверждает: сверка файла сравнивает длину и отсортированные имена потоков.

                let mut actual_names: Vec<&str> = actual.iter().map(|stream| stream.name.as_str()).collect();
                let mut expected_names: Vec<&str> = entry.streams.iter().map(|stream| stream.name.as_str()).collect();
                actual_names.sort();
                expected_names.sort();
                if actual_names != expected_names {
                    return Err(format!("Имена потоков файла не совпадают: {}", plain));
                }

#### EV-003-04

Источник: `../../../rust/src/engine.rs:1056-1062`
Подтверждает: ветка каталога повторяет то же сравнение с тем же порядком шагов.

                let mut actual_names: Vec<&str> = actual.iter().map(|stream| stream.name.as_str()).collect();
                let mut expected_names: Vec<&str> = entry.streams.iter().map(|stream| stream.name.as_str()).collect();
                actual_names.sort();
                expected_names.sort();
                if actual_names != expected_names {
                    return Err(format!("Имена потоков каталога не совпадают: {}", plain));
                }

#### EV-003-05

Источник: `../../../rust/src/engine.rs:1510-1516`
Подтверждает: проверка резерва перед удалением повторяет то же сравнение ещё раз.

        let mut actual_names: Vec<&str> = actual.iter().map(|stream| stream.name.as_str()).collect();
        let mut expected_names: Vec<&str> = expected.iter().map(|stream| stream.name.as_str()).collect();
        actual_names.sort();
        expected_names.sort();
        if actual_names != expected_names {
            return Err(format!("Имена потоков изменились: {}", path));
        }

#### EV-003-06

Источник: `../../../rust/tests/engine_tests.rs:135-141`
Подтверждает: перенос файла с потоком доходит до успеха, то есть сверка потоков на этом входе проходит.

        let outcome = engine::execute(&plan, None, &Faults::default());
        assert!(outcome.ok, "execute failed: {} / {}", outcome.message, outcome.detail);
        assert!(link_points_to(&source, Path::new(&plan.dest_final)), "source is not a link to the copy");
        assert!(read(&dest_parent.join("Data").join("hello.txt")) == b"hello linkerino");
        assert!(read(&source.join("hello.txt")) == b"hello linkerino");
        let copied_stream = format!("{}:Zone.identifier:$DATA", dest_parent.join("Data").join("hello.txt").to_string_lossy());
        assert!(read(Path::new(&copied_stream)).starts_with(b"[ZoneTransfer]"));

#### EV-003-07

Источник: `../../../rust/tests/engine_tests.rs:240-247`
Подтверждает: поток каталога копируется, а сверка каталога на этом входе проходит.

        let stream = format!("{}:DirStream:$DATA", source.to_string_lossy());
        write(Path::new(&stream), b"dir-stream-payload");
        let plan = engine::build_plan(&source.to_string_lossy(), &dest_parent.to_string_lossy());
        assert!(plan.valid, "{}", plan.error);
        let outcome = engine::execute(&plan, None, &Faults::default());
        assert!(outcome.ok, "{} / {}", outcome.message, outcome.detail);
        let copied = format!("{}:DirStream:$DATA", plan.dest_final);
        assert_eq!(read(Path::new(&copied)), b"dir-stream-payload");

#### SC-003-01

Сценарий: обычный
Вход: `Data\hello.txt` с потоком `Zone.identifier`.
Получатель: `verify_entry` → `verify_tree` внутри `execute`.
Способ: разбор
- EV-003-01: сбор даёт `StreamInfo` с именем и хэшем; хелпер выполняет те же `win::streams` и `hash_file`.
- EV-003-03: сравниваются длина и отсортированные имена, затем хэш каждого потока.
- EV-003-06: на этом входе тест требует `outcome.ok` и наличие потока в копии.
Результат: `outcome.ok` истинно, поток в копии совпадает.
Сохранение: хелпер сохраняет порядок «перечислить → хэшировать каждый» и те же тексты ошибок; сравнение остаётся множественным.

#### SC-003-02

Сценарий: граница
Вход: корень `Data` с потоком `DirStream`.
Получатель: ветка каталога в `verify_entry`.
Способ: разбор
- EV-003-01: каталог собирает потоки тем же кодом, что и файл.
- EV-003-04: ветка каталога сравнивает длину и отсортированные имена.
- EV-003-07: на этом входе тест требует `outcome.ok` и `dir-stream-payload` в копии.
Результат: сверка каталога проходит, поток скопирован.
Сохранение: хелпер возвращает то же перечисление и тот же результат сравнения; ветка каталога продолжает сверять свой набор.

#### SC-003-03

Сценарий: граница
Вход: объект с потоками `[b, a]` в копии и `[a, b]` в ожидании.
Получатель: `verify_entry`.
Способ: разбор
- EV-003-03: обе стороны сортируются, поэтому наборы равны и ошибки нет.
- EV-003-04: для каталога правило то же — сравнение после `sort`.
Результат: расхождения нет.
Сохранение: общий хелпер сортирует оба набора перед сравнением; замена на сравнение без сортировки дала бы ложное «Имена потоков… не совпадают».

### AUD-004 — На усмотрение — FLOW-02, ARCH-02

Место: `../../../rust/src/engine.rs` — `execute`: 1843–1850, 1956–1966, 1986–1991, 2003–2013.

Факт: четыре раза повторён один блок «очистить временную папку; если отмена — записать её в итог и журнал; иначе `fail`; вернуть итог». Ветка сверки при отмене не заполняет `outcome.detail`, остальные три заполняют.

Последствие: новая точка отказа легко пропустит очистку или запись журнала, а расхождение в `detail` уже появилось и незаметно при чтении.

Допуск: сверка
Ограничение: чтобы вынести общий блок, нужно решить, должен ли путь отмены на сверке заполнять `outcome.detail` (сейчас нет). Это наблюдаемое поле итога, поэтому без решения владельца правка не готова; четыре блока к тому же не совпадают дословно.

#### EV-004-01

Источник: `../../../rust/src/engine.rs:1843-1850`
Подтверждает: после сканирования очистка, проверка отмены и запись журнала собраны в один блок.

            cleanup_staging(&mut outcome, plan, staging_id, &created);
            if ctx.cancelled {
                outcome.cancelled = true;
                outcome.message = "Отменено до изменения исходной папки. Оригинал на месте.".into();
                outcome.detail = error.clone();
                let _ = journal.save("cancelled", &format!("error={}", error));
                return outcome;
            }

#### EV-004-02

Источник: `../../../rust/src/engine.rs:1986-1991`
Подтверждает: в ветке сверки тот же путь отмены обходится без `outcome.detail`.

            if ctx.cancelled {
                cleanup_staging(&mut outcome, plan, staging_id, &created);
                outcome.cancelled = true;
                outcome.message = "Отменено во время сверки. Оригинал на месте.".into();
                let _ = journal.save("cancelled", &format!("error={}", error));
                return outcome;

#### EV-004-03

Источник: `../../../rust/src/engine.rs:2003-2013`
Подтверждает: после повторной проверки источника блок повторён ещё раз с заполнением `detail`.

            cleanup_staging(&mut outcome, plan, staging_id, &created);
            if ctx.cancelled {
                outcome.cancelled = true;
                outcome.message = "Отменено во время повторной проверки. Оригинал на месте.".into();
                outcome.detail = error.clone();
                let _ = journal.save("cancelled", &format!("error={}", error));
                return outcome;
            }
            fail(&mut outcome, &journal, "Исходная папка изменилась во время переноса. Оригинал не тронут.".into(), error, "failed");
            return outcome;
        }

### AUD-005 — Исправить — ARCH-02

Место: `../../../rust/src/main.rs` — список ключей CLI: проверка режима 1467–1485 и разбор `parse_cli` 998–1009.

Факт: четырнадцать ключей перечислены дважды: в `parse_cli`, где каждому назначено действие, и в `main`, где решается, включать ли режим командной строки.

Последствие: новый ключ, добавленный только в разбор, не включит CLI — программа ответит «Неизвестные параметры»; ключ, убранный из разбора, но оставленный в проверке, приведёт к ошибке разбора. Оба места обязаны меняться вместе.

Допуск: готово
Риск: подстановка
Договор: сохранён — тот же набор ключей, те же тексты ошибок и то же поведение `--` как разделителя; `--screenshot` и прочие служебные ключи остаются вне списка.

Исправление и проверка: один `const CLI_SWITCHES: &[&str]`; `main` проверяет по нему, `parse_cli` отвергает неизвестный ключ по нему же, тест проверяет, что каждый ключ списка разбирается.

#### EV-005-01

Источник: `../../../rust/src/main.rs:1467-1478`
Подтверждает: `main` держит собственный список ключей, по которым включается CLI.

        let cli = args.iter().any(|arg| {
            matches!(
                arg.as_str(),
                "--transfer"
                    | "/transfer"
                    | "--plan"
                    | "--journals"
                    | "--version"
                    | "-V"
                    | "--help"
                    | "-h"
                    | "/?"

#### EV-005-02

Источник: `../../../rust/src/main.rs:1479-1485`
Подтверждает: список продолжается флагами и закрывается, то есть он не выводится из разбора.

                    | "--dry-run"
                    | "-n"
                    | "--json"
                    | "--quiet"
                    | "-q"
            )
        });

#### EV-005-03

Источник: `../../../rust/src/main.rs:998-1009`
Подтверждает: `parse_cli` перечисляет те же ключи второй раз и сам отвергает незнакомый ключ.

            match arg.as_str() {
                "--" => positional_only = true,
                "--json" => flags.json = true,
                "--quiet" | "-q" => flags.quiet = true,
                "--dry-run" | "-n" => flags.dry_run = true,
                "--transfer" | "/transfer" => set_verb(&mut verb, "transfer")?,
                "--plan" => set_verb(&mut verb, "plan")?,
                "--journals" => set_verb(&mut verb, "journals")?,
                "--version" | "-V" => set_verb(&mut verb, "version")?,
                "--help" | "-h" | "/?" => set_verb(&mut verb, "help")?,
                other if other.starts_with('-') && other != "-" => {
                    return Err(format!("Неизвестный параметр: {}", other));

#### SC-005-01

Сценарий: обычный
Вход: аргументы `["--plan", "C:\\Games\\Example", "E:\\Backup"]`.
Получатель: ветка CLI в `main`, затем `run_cli` → `CliCommand::Plan`.
Способ: разбор
- EV-005-01: список содержит `--plan`, поэтому `cli = true`.
- EV-005-03: `parse_cli` разбирает `--plan` как команду плана и два позиционных пути → `CliCommand::Plan`.
Результат: выполняется проверка путей, окно не открывается.
Сохранение: `CLI_SWITCHES` содержит тот же `--plan`, поэтому ветка и результат прежние.

#### SC-005-02

Сценарий: граница
Вход: аргументы `["--screenshot", "out.png"]`.
Получатель: ветка окна и снимка.
Способ: разбор
- EV-005-01: ключа `--screenshot` в списке нет, поэтому `cli = false`.
- EV-005-02: оставшаяся часть списка тоже не содержит служебных ключей окна.
- EV-005-03: `parse_cli` отверг бы его как неизвестный параметр, но до разбора управление не доходит.
Результат: окно сохраняет снимок в `out.png`.
Сохранение: `CLI_SWITCHES` содержит ровно прежние ключи, `--screenshot` остаётся вне списка; замена правила на «любой аргумент с `-` — это CLI» сломала бы этот вход.

### AUD-006 — На усмотрение — TXT-08

Место: `../../../rust/src/engine.rs:948-983` (`verify_reparse`), `../../../rust/src/win.rs:593-627` (`parse_reparse`).

Факт: параметр `caps` в `verify_reparse` не используется (`let _ = caps;`), первый элемент разбора `(base, substitute, relative)` тоже отбрасывается (`let _ = base;`), хотя оба значения остались в подписи и в коде.

Последствие: подпись обещает зависимость от возможностей файловой системы, которой нет; читатель ищет несуществующее влияние и передаёт лишний аргумент.

Допуск: готово
Риск: удаление
Договор: сохранён — проверка ссылки возвращает те же результаты и тексты; `read_unicode` уже получает смещение имени литералами 20 и 16.

Исправление и проверка: убрать `caps` из `verify_reparse` и из вызова; убрать `base` из кортежа и оставить существующие литералы в вызовах `read_unicode`.

#### EV-006-01

Источник: `../../../rust/src/engine.rs:978-983`
Подтверждает: функция проверки ссылки объявляет `caps`, но только отбрасывает его.

        let expected_relative = if link.internal { false } else { link.relative };
        if actual.relative != expected_relative {
            return Err(format!("Вид ссылки (относительная или абсолютная) не совпадает: {}", plain));
        }
        let _ = caps;
        Ok(())

#### EV-006-02

Источник: `../../../rust/src/engine.rs:986-990`
Подтверждает: вызов один, и `caps` передаётся в него только потому, что стоит в подписи.

    fn verify_entry(root: &str, entry: &Entry, ctx: &mut Ctx, caps: &Caps) -> Result<(), String> {
        let plain = if entry.rel.is_empty() { root.to_string() } else { win::join(root, &entry.rel) };
        if entry.reparse.is_some() {
            return verify_reparse(root, entry, caps);
        }

#### EV-006-03

Источник: `../../../rust/src/win.rs:606-614`
Подтверждает: разбор возвращает смещение имени как первый элемент кортежа, а вызывает `read_unicode` с литералом.

        let (base, substitute, relative) = if tag == IO_REPARSE_TAG_SYMLINK {
            // Tag header: 4 offsets/lengths (8 bytes) + flags (4 bytes).
            if total < 20 {
                return Err(INVALID_DATA);
            }
            let offset = u16::from_le_bytes([buffer[8], buffer[9]]) as usize;
            let length = u16::from_le_bytes([buffer[10], buffer[11]]) as usize;
            let flags = u32::from_le_bytes([buffer[16], buffer[17], buffer[18], buffer[19]]);
            (20usize, read_unicode(&buffer[..total], 20, offset, length)?, (flags & 1) != 0)

#### EV-006-04

Источник: `../../../rust/src/win.rs:626-627`
Подтверждает: первый элемент разбора явно отбрасывается перед возвратом результата.

        let _ = base;
        Ok(Reparse { tag, substitute, relative, raw: buffer[..total].to_vec() })

#### EV-006-05

Источник: `../../../rust/tests/engine_tests.rs:847-851`
Подтверждает: перенос с относительной ссылкой внутри папки завершается успешно, значит проверка ссылки на этом входе проходит.

        win::symlink(&link.to_string_lossy(), "data", true).expect("symlink");
        let plan = engine::build_plan(&source.to_string_lossy(), &dest_parent.to_string_lossy());
        assert!(plan.valid, "{}", plan.error);
        let outcome = engine::execute(&plan, None, &Faults::default());
        assert!(outcome.ok, "{} / {}", outcome.message, outcome.detail);

#### EV-006-06

Источник: `../../../rust/tests/engine_tests.rs:875-878`
Подтверждает: перенос с junction внутри папки тоже завершается успешно, то есть проходит вторая ветка разбора.

        let plan = engine::build_plan(&source.to_string_lossy(), &dest_parent.to_string_lossy());
        assert!(plan.valid, "{}", plan.error);
        let outcome = engine::execute(&plan, None, &Faults::default());
        assert!(outcome.ok, "{} / {}", outcome.message, outcome.detail);

#### SC-006-01

Сценарий: обычный
Вход: ссылка `inner` внутри папки с относительной целью `data`.
Получатель: `verify_entry` → `verify_reparse`.
Способ: разбор
- EV-006-02: вызов один, `caps` передаётся в него.
- EV-006-01: `caps` ни разу не читается, только отбрасывается.
- EV-006-05: тест на этом входе требует `outcome.ok`.
Результат: проверка ссылки проходит, перенос успешен.
Сохранение: удаление параметра не меняет ни одной ветки — функция его не читает; вызов остаётся один.

#### SC-006-02

Сценарий: граница
Вход: junction `mount` внутри папки (тег `0xA0000003`).
Получатель: тот же.
Способ: разбор
- EV-006-03: для symlink смещение 20, для junction — 16, и оба числа передаются в `read_unicode` литералами.
- EV-006-04: значение `base` из кортежа нигде не используется.
- EV-006-06: тест на этом входе требует `outcome.ok`.
Результат: junction пересоздан, сверка прошла.
Сохранение: отброшенное значение не участвовало в разборе; литералы в вызовах остаются прежними.

### AUD-007 — На усмотрение — ARCH-02

Место: `../../../rust/src/engine.rs:1658-1660`.

Факт: после ветки «объект резерва — каталог», которая всегда заканчивается `continue` (1655), стоит ещё одна проверка «это каталог»; до неё не доходит ни один вход.

Последствие: мёртвая ветка обещает защиту, которой нет; при правке первой ветки её легко принять за действующую и поддерживать в согласии.

Допуск: готово
Риск: удаление
Договор: сохранён — каталог уходит в ветку 1634–1656, файл не проходит условие на 1658, поэтому удаление трёх строк не меняет ни один результат.

Исправление и проверка: удалить проверку 1658–1660; первая проверка каталога и проверка типа внутри неё остаются.

#### EV-007-01

Источник: `../../../rust/src/engine.rs:1634-1641`
Подтверждает: для каталога есть отдельная ветка со своими проверками типа, идентификатора и потоков.

            if info.attrs & win::FILE_ATTRIBUTE_DIRECTORY != 0 {
                if info.attrs & win::FILE_ATTRIBUTE_REPARSE_POINT != 0 {
                    return Err(stop(format!("Тип объекта в резерве изменился: {}", plain)));
                }
                if info.id() != expected {
                    return Err(stop(format!("Каталог резерва подменён: {}", plain)));
                }
                check_streams(&plain, &entry.streams, expected).map_err(|error| backup_at(error, &plain))?;

#### EV-007-02

Источник: `../../../rust/src/engine.rs:1651-1660`
Подтверждает: ветка каталога заканчивается `continue`, поэтому следующая проверка каталога недостижима.

                drop(guard);
                if win::path_exists(&plain) {
                    return Err(stop(format!("Каталог резерва остался на месте: {}", plain)));
                }
                continue;
            }

            if info.attrs & win::FILE_ATTRIBUTE_DIRECTORY != 0 {
                return Err(stop(format!("Тип объекта в резерве изменился: {}", plain)));
            }

#### SC-007-01

Сценарий: обычный
Вход: запись каталога (`is_dir = true`, `reparse = None`), объект резерва — каталог.
Получатель: `delete_backup`.
Способ: разбор
- EV-007-01: условие каталога истинно, управление входит в первую ветку.
- EV-007-02: ветка заканчивается `continue`, до второй проверки управление не доходит.
Результат: каталог проверен и удалён в первой ветке; удаление недостижимой проверки ничего не меняет.
Сохранение: до 1658 нет ни одного пути исполнения.

#### SC-007-02

Сценарий: граница
Вход: запись файла, объект резерва — файл.
Получатель: тот же.
Способ: разбор
- EV-007-01: условие каталога ложно, ветка не выполняется.
- EV-007-02: проверка 1658 тоже ложна, управление идёт к проверкам файла.
Результат: файл проверен по идентификатору, размеру, дате и хэшу и удалён; поведение прежнее.
Сохранение: мёртвая ветка не исполнялась ни на одном входе, поэтому её удаление не меняет результат.

### AUD-008 — На усмотрение — ARCH-03

Место: `../../../rust/src/win.rs` — `local_dacl` и его потребители: 798–805, 866–893, 897–902, 904–909.

Факт: дескриптор, выделенный `GetNamedSecurityInfoW`, освобождается вручную в каждом потребителе; в `apply_acl` — на двух путях, включая ранний возврат.

Последствие: у ресурса нет одного владельца. Новый потребитель обязан помнить про `LocalFree` и про ранние возвраты, иначе получит утечку; порядок «освободить после использования» держится на дисциплине.

Допуск: готово
Риск: подстановка
Договор: сохранён — дескриптор живёт до конца операции и освобождается один раз; строки подписи и результаты `apply_acl` не меняются.

Исправление и проверка: `local_dacl` возвращает владеющую обёртку с `Drop { LocalFree }`, потребители работают с её полями; ранний возврат в `apply_acl` больше не освобождает вручную.

#### EV-008-01

Источник: `../../../rust/src/win.rs:798-805`
Подтверждает: подпись ACL считается по дескриптору, который затем освобождается вручную.

    pub fn acl_signature(path: &str) -> Option<String> {
        let (acl, descriptor, _) = local_dacl(path)?;
        let signature = acl_signature_from(acl);
        unsafe {
            LocalFree(descriptor as *mut _);
        }
        Some(signature)
    }

#### EV-008-02

Источник: `../../../rust/src/win.rs:875-880`
Подтверждает: на пути раннего возврата `apply_acl` освобождает дескриптор отдельной строкой.

            } else {
                match protected_copy(acl) {
                    None => {
                        LocalFree(descriptor as *mut _);
                        return false;
                    }

#### EV-008-03

Источник: `../../../rust/src/win.rs:897-902`
Подтверждает: третий потребитель повторяет ту же последовательность «взять, применить, освободить».

    fn copy_dacl_to_handle(source: &str, target: HANDLE) -> bool {
        let Some((acl, descriptor, _)) = local_dacl(source) else { return false };
        let applied = set_handle_dacl(acl, target);
        unsafe { LocalFree(descriptor as *mut _) };
        applied
    }

#### EV-008-04

Источник: `../../../rust/src/win.rs:904-909`
Подтверждает: даже короткий запрос освобождает дескриптор внутри замыкания `map`.

    pub fn dacl_protected(path: &str) -> bool {
        local_dacl(path).map(|(_, descriptor, protected)| {
            unsafe { LocalFree(descriptor as *mut _) };
            protected
        }).unwrap_or(false)
    }

#### EV-008-05

Источник: `../../../rust/src/win.rs:738-744`
Подтверждает: при ошибке чтения DACL дескриптор не возвращается — обёртка должна обрабатывать этот случай так же.

        let result = unsafe {
            GetNamedSecurityInfoW(name.as_ptr(), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION, std::ptr::null_mut(),
                                  std::ptr::null_mut(), &mut acl, std::ptr::null_mut(), &mut descriptor)
        };
        if result != ERROR_SUCCESS as u32 {
            return None;
        }

#### EV-008-06

Источник: `../../../rust/src/engine.rs:998-1000`
Подтверждает: подпись копии сравнивается с записанной подписью источника, поэтому значение строки важно.

            let signature = win::acl_signature(&plain).ok_or_else(|| format!("Не удалось прочитать права доступа: {}", plain))?;
            if Some(&signature) != entry.dacl.as_ref() {
                return Err(format!("Права доступа не совпадают: {}", plain));

#### EV-008-07

Источник: `../../../rust/src/engine.rs:855-859`
Подтверждает: отказ `apply_acl` останавливает копирование до публикации.

            if caps.acl {
                let source = if rel.is_empty() { plan.source.clone() } else { win::join(&plan.source, &rel) };
                if !win::apply_acl(&source, &target) {
                    return Err(format!("Не удалось сохранить права доступа для {}", target));
                }

#### SC-008-01

Сценарий: обычный
Вход: папка `Data` с читаемым DACL на локальном NTFS.
Получатель: `acl_signature` при сканировании, `apply_acl` при копировании, `acl_signature` при сверке.
Способ: разбор
- EV-008-01: подпись строится по ACL, затем дескриптор освобождается.
- EV-008-06: подпись копии сравнивается с подписью источника.
- EV-008-07: при отказе `apply_acl` копирование останавливается.
Результат: подписи совпадают, сверка проходит, перенос завершается.
Сохранение: обёртка освобождает тот же дескриптор в конце области; строка подписи строится до освобождения, значение не меняется.

#### SC-008-02

Сценарий: граница
Вход: источник с нечитаемым DACL (`GetNamedSecurityInfoW` возвращает ошибку).
Получатель: `local_dacl` → `apply_acl`.
Способ: разбор
- EV-008-05: `local_dacl` возвращает `None`, дескриптора нет.
- EV-008-02: на этом пути `apply_acl` возвращает `false` без освобождения (освобождать нечего).
- EV-008-07: копирование останавливается с «Не удалось сохранить права доступа».
Результат: отказ до публикации, данные не тронуты.
Сохранение: обёртка возвращает `None` в том же случае и не освобождает ничего; ветка отказа остаётся прежней.
