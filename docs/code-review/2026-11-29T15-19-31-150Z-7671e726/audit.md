# CODE-AUDIT/1

## Основание
Linkerino — переносимая программа Windows: переносит папку на новое место и заменяет старый путь символьной ссылкой. Проверялся репозиторий `Z:/T/Linkerino`: рабочая версия — Rust 2.3.4 (`eframe`/`egui`, `windows-sys`), сборка C++17/Win32 1.1 объявлена архивной в [спецификации](../../../docs/superpowers/specs/2026-11-24-linkerino-design.md:96). Источник правил — `AGENTS.md`, спецификация, [карта кода](../../../docs/architecture/CODE_MAP.md) и справочник чистого кода (ID правил ниже). Цель — качество кода: читаемость, структура, переиспользование, связи и типы; поведение читалось как исходная точка. Аудит функциональности, требований и безопасности не проводился.

## Охват
Прочитано полностью: `CMakeLists.txt`; `src/win_util.h`, `src/win_util.cpp`, `src/engine.h`, `src/engine.cpp`, `src/main_win32.cpp`; `rust/Cargo.toml`, `rust/build.rs`, `rust/src/lib.rs`, `rust/src/main.rs`, `rust/src/engine.rs`, `rust/src/win.rs`; `docs/architecture/CODE_MAP.md`; `docs/superpowers/specs/2026-11-24-linkerino-design.md`.
Частично: `src/tests/test_main.cpp` (первые 120 строк и фрагменты сценариев потоков, сборки, ссылок и журналов; все 29 сценариев не перечитывал), `rust/tests/engine_tests.rs` (фрагменты 120–151, 234–257, 663–690; остальные тесты не читал целиком).
Не проверено: `docs/superpowers/plans/*`, `scripts/*.ps1`, `.cargo/config.toml`, `rust/Cargo.lock`, `rust/assets/*`; сборка, ctest, cargo test, смоук-скрипты и само приложение не запускались.
Исключено: `build/` (вывод CMake), `rust/target/` (вывод cargo), `.dsh/`, `docs/code-review/`.
Группы правил: FMT, TXT, FLOW, ARCH, LINK, API; TYPE, BUG и TST — в объёме затронутых цепочек и чтения тестов. Выводы сделаны по чтению; это не полный перечень всех повторов и не проверка корректности продукта. Код, тесты и сборка не запускались.

## Качество кода
Читаемость: в Rust имена и комментарии объясняют причину, окно и движок разделены; в C++ функция `ProbeFilesystem` содержит следы небрежной правки, из-за которых границы блока читаются неверно.
Структура: слои `main → engine → win_util` и `main.rs → engine/win` выражены; один и тот же отказ плана повторён в двух командах CLI, сверка потоков — в двух ветках `verify_entry` в обеих реализациях.
Переиспользование: готовые помощники (`win::join`, `stream_diff`, `CLI_SWITCHES`, `ExeDirectory`) есть; `RestartElevated` заново пишет путь к exe, а в C++ остались мёртвые объявления; C++ предпросмотр вызывает дисковые проверки в UI-потоке.

### AUD-001 — Исправить — ARCH-02
Место: `../../../rust/src/main.rs:1370-1379` (`run_plan`) и `../../../rust/src/main.rs:1394-1403` (`run_transfer`).
Факт: обе команды независимо повторяют один блок: `build_plan`, при `!plan.valid` — JSON в stdout или текст в stderr, затем `EXIT_FAILED`.
Последствие: формат ошибки или код возврата придётся менять в двух местах; ветки уже отличаются только контекстом вызова.
Допуск: готово
Риск: подстановка
Договор: сохранён — stdout/stderr и коды возврата CLI остаются прежними.
Исправление и проверка: вынести `fn plan_or_report(source, dest, flags) -> Option<engine::Plan>`; в `run_plan` и `run_transfer` заменить повтор на вызов и `return EXIT_FAILED` при `None`. Проверка — SC-001-01 и SC-001-02.

#### EV-001-01
Источник: `../../../rust/src/main.rs:1370-1379`
Подтверждает: ветка отказа `run_plan` выводит JSON или текст и возвращает общий код.

    fn run_plan(source: &str, dest: &str, flags: &CliFlags) -> i32 {
        let plan = engine::build_plan(source, dest);
        if !plan.valid {
            if flags.json {
                cli_out(&format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&plan.error)));
            } else {
                cli_err(&plan.error);
            }
            return EXIT_FAILED;
        }

#### EV-001-02
Источник: `../../../rust/src/main.rs:1394-1403`
Подтверждает: `run_transfer` повторяет тот же блок без изменений.

    fn run_transfer(source: &str, dest: &str, flags: &CliFlags) -> i32 {
        let plan = engine::build_plan(source, dest);
        if !plan.valid {
            if flags.json {
                cli_out(&format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&plan.error)));
            } else {
                cli_err(&plan.error);
            }
            return EXIT_FAILED;
        }

#### EV-001-03
Источник: `../../../rust/src/engine.rs:280-283`
Подтверждает: пустой источник даёт конкретную причину отказа, которую печатает `run_plan`.

        if source_text.is_empty() {
            plan.error = "Укажите папку, которую нужно перенести.".into();
            return plan;
        }

#### EV-001-04
Источник: `../../../rust/tests/engine_tests.rs:670-676`
Подтверждает: тест запускает перенос с `--json` и журналом внутри будущей копии.

        let output = std::process::Command::new(env!("CARGO_BIN_EXE_Linkerino"))
            .env("LINKERINO_JOURNAL_DIR", &journal_dir)
            .args(["--transfer", "--json", "--quiet"])
            .arg(&source)
            .arg(&dest_parent)
            .output()
            .expect("run Linkerino with a journal folder inside the future copy");

#### EV-001-05
Источник: `../../../rust/tests/engine_tests.rs:684-685`
Подтверждает: ожидаемый исход — код 1 и диагностика в stdout.

        assert_eq!(output.status.code(), Some(1), "expected a refusal: {stdout}");
        assert!(stdout.to_lowercase().contains("журнал"), "expected a journal diagnostic: {stdout}");

#### SC-001-01
Сценарий: обычный
Вход: `linkerino --plan "" "C:/"` без `--json`; источник пуст, поэтому план невалиден.
Получатель: stderr.
Способ: разбор
- EV-001-03: `build_plan` возвращает `plan.error = "Укажите папку, которую нужно перенести."`.
- EV-001-01: ветка `!plan.valid` без `--json` вызывает `cli_err(&plan.error)` и возвращает `EXIT_FAILED` (1).
Результат: в stderr строка «Укажите папку, которую нужно перенести.»; код 1; stdout не пишется.
Сохранение: извлечённый помощник выполняет те же `cli_err` и `EXIT_FAILED`; `run_plan` не меняет вывод и код.

#### SC-001-02
Сценарий: ошибка
Вход: `--transfer --json --quiet <source> <dest>`, `LINKERINO_JOURNAL_DIR = dest/Data/journals`; журнал внутри будущей копии, план невалиден.
Получатель: stdout и код процесса.
Способ: разбор
- EV-001-04: тест запускает ту же команду с `--json` и журналом внутри `dest/Data`.
- EV-001-02: ветка `flags.json` пишет объект `{"ok":false,"error":...}` через `cli_out` и возвращает 1.
- EV-001-05: тест проверяет код 1 и наличие «журнал» в stdout.
Результат: stdout содержит JSON с `"ok":false` и текстом ошибки, где есть «журнал»; код 1.
Сохранение: помощник пишет тот же JSON и возвращает `None`; `run_transfer` по-прежнему возвращает 1.

### AUD-002 — Исправить — ARCH-02
Место: `../../../rust/src/engine.rs:1118-1132` и `../../../rust/src/engine.rs:1139-1153` (`verify_entry`).
Факт: сверка потоков файла и каталога написана дважды: `list_streams`, `stream_diff`, цикл хэшей и четыре сообщения.
Последствие: новое сообщение или проверка легко попадёт только в одну ветку; при объединении важно не потерять различие «файла/каталога».
Допуск: готово
Риск: подстановка
Договор: внутренний — результат сверки и тексты ошибок остаются прежними.
Исправление и проверка: вынести `fn verify_streams(plain, expected, is_dir, ctx) -> Result<(), String>`; в обеих ветках вызвать её под прежними флагами `caps.streams` и `caps.dir_streams`; сообщения выбирать по `is_dir`, сохранив текущую асимметрию (у файла «Содержимое потока», у каталога «Содержимое потока каталога»). Проверка — SC-002-01 и SC-002-02.

#### EV-002-01
Источник: `../../../rust/src/engine.rs:1118-1124`
Подтверждает: ветка файла сравнивает набор потоков и выбирает сообщения «файла».

            if caps.streams {
                let actual = list_streams(&plain)?;
                match stream_diff(&actual, &entry.streams) {
                    StreamDiff::Same => {}
                    StreamDiff::Length => return Err(format!("Набор потоков файла не совпадает: {}", plain)),
                    StreamDiff::Names => return Err(format!("Имена потоков файла не совпадают: {}", plain)),
                }

#### EV-002-02
Источник: `../../../rust/src/engine.rs:1125-1132`
Подтверждает: ветка файла хэширует каждый поток и сообщает о расхождении содержимого.

                for stream in entry.streams.iter() {
                    let path = stream_path(&plain, &stream.name);
                    let hash = hash_file(&path, ctx).map_err(|e| format!("Ошибка сверки потока {}: {}", path, e))?;
                    if hash != stream.hash {
                        return Err(format!("Содержимое потока не совпадает: {}", path));
                    }
                }
            }

#### EV-002-03
Источник: `../../../rust/src/engine.rs:1139-1145`
Подтверждает: ветка каталога повторяет ту же проверку с сообщениями «каталога».

            if caps.dir_streams {
                let actual = list_streams(&plain)?;
                match stream_diff(&actual, &entry.streams) {
                    StreamDiff::Same => {}
                    StreamDiff::Length => return Err(format!("Набор потоков каталога не совпадает: {}", plain)),
                    StreamDiff::Names => return Err(format!("Имена потоков каталога не совпадают: {}", plain)),
                }

#### EV-002-04
Источник: `../../../rust/src/engine.rs:1146-1153`
Подтверждает: цикл хэшей каталога отличается от файлового только словами в сообщении.

                for stream in entry.streams.iter() {
                    let path = stream_path(&plain, &stream.name);
                    let hash = hash_file(&path, ctx).map_err(|e| format!("Ошибка сверки потока {}: {}", path, e))?;
                    if hash != stream.hash {
                        return Err(format!("Содержимое потока каталога не совпадает: {}", path));
                    }
                }
            }

#### EV-002-05
Источник: `../../../rust/tests/engine_tests.rs:139-145`
Подтверждает: перенос файла с потоком завершается успешно и поток оказывается в копии.

        let outcome = engine::execute(&plan, None, &Faults::default());
        assert!(outcome.ok, "execute failed: {} / {}", outcome.message, outcome.detail);
        assert!(link_points_to(&source, Path::new(&plan.dest_final)), "source is not a link to the copy");
        assert!(read(&dest_parent.join("Data").join("hello.txt")) == b"hello linkerino");
        assert!(read(&source.join("hello.txt")) == b"hello linkerino");
        let copied_stream = format!("{}:Zone.identifier:$DATA", dest_parent.join("Data").join("hello.txt").to_string_lossy());
        assert!(read(Path::new(&copied_stream)).starts_with(b"[ZoneTransfer]"));

#### SC-002-01
Сценарий: обычный
Вход: файл `hello.txt` с потоком `Zone.identifier` = `[ZoneTransfer]` + `ZoneId=3`; копия и источник на NTFS, `caps.streams = true`.
Получатель: ветка файла в `verify_entry` и итог `outcome`.
Способ: разбор
- EV-002-01: `caps.streams` истинно; `stream_diff` возвращает `Same`.
- EV-002-02: хэш потока совпадает, ошибки нет.
- EV-002-05: тест получает `outcome.ok` и копию потока, начинающуюся с `[ZoneTransfer]`.
Результат: `outcome.ok == true`, скопированный поток присутствует.
Сохранение: помощник делает те же `list_streams`, `stream_diff` и хэш; вызов остаётся под `caps.streams`, тексты файла не меняются.

#### SC-002-02
Сценарий: ошибка
Вход: каталог с одним ожидаемым потоком `DirStream`; в копии потоков 0; `caps.dir_streams = true`.
Получатель: ветка каталога в `verify_entry`.
Способ: разбор
- EV-002-03: `stream_diff` возвращает `StreamDiff::Length`, и ветка возвращает `Err("Набор потоков каталога не совпадает: ...")`.
Результат: ошибка «Набор потоков каталога не совпадает: C:/copy/Data».
Сохранение: помощник сохраняет это сообщение для `is_dir`; вызов остаётся под `caps.dir_streams`; ветка файла не затрагивается.

### AUD-003 — Исправить — FMT-02, FMT-04, FMT-05
Место: `../../../src/win_util.cpp:293-294`, `337-357`, `448-453` (`ProbeFilesystem`).
Факт: в функции остались три следа небрежной правки: объявление `caps` стоит в строке сигнатуры; `caps.supports_streams` присваивается второй раз без нового значения; закрывающая скобка блока потоков оказалась после блока каталогов, поэтому отступ не отражает вложенность.
Последствие: читатель видит неверные границы блока, а повторное присваивание маскирует намерение; при следующей правке легко закрыть не тот блок.
Допуск: готово
Риск: локальный
Договор: внутренний — значения `FsCapabilities` и порядок проб не меняются.
Исправление и проверка: вынести `FsCapabilities caps;` на новую строку; удалить строку `caps.supports_streams =` и оставить выражение на следующей; закрыть блок потоков после строки 357 и убрать лишнюю закрывающую скобку после блока каталогов (строка 453), поправив отступ. Проверка — SC-003-01 и SC-003-02.

#### EV-003-01
Источник: `../../../src/win_util.cpp:293-294`
Подтверждает: объявление `caps` стоит на одной строке с сигнатурой функции.

    FsCapabilities ProbeFilesystem(const std::wstring& parent, std::wstring& error) {    FsCapabilities caps;
        error.clear();

#### EV-003-02
Источник: `../../../src/win_util.cpp:337-341`
Подтверждает: блок проверки потоков открывается здесь и содержит пробный файл и writer.

        {
            const std::wstring stream_path = file + L":probe:$DATA";
            Handle writer(CreateFileW(ApiPath(stream_path).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                                      FILE_ATTRIBUTE_NORMAL, nullptr));
            if (writer.valid()) {

#### EV-003-03
Источник: `../../../src/win_util.cpp:349-357`
Подтверждает: `supports_streams` присваивается второй раз, а закрывающие скобки не соответствуют отступу.

                if (reader.valid()) {
                    char buffer[8] = {0};
                    DWORD read = 0;
                    caps.supports_streams =
                    caps.supports_streams = wrote != FALSE &&
                                            ReadFile(reader.get(), buffer, 5, &read, nullptr) != FALSE && read == 5 &&
                                            memcmp(buffer, payload, 5) == 0;
            }
        }

#### EV-003-04
Источник: `../../../src/win_util.cpp:448-453`
Подтверждает: лишняя закрывающая скобка стоит после блока каталогов, а функция продолжается.

                    }
                }
                RemoveDirectoryW(ApiPath(probe_dir).c_str());
            }
            }
        }

#### EV-003-05
Источник: `../../../src/engine.cpp:1900-1906`
Подтверждает: результат `supports_streams` сразу определяет, будут ли копироваться потоки.

        DestinationOptions options;
        options.copy_acl = destination_caps.supports_acl;
        options.copy_streams = destination_caps.supports_streams;
        options.copy_hardlinks = destination_caps.supports_hardlinks;
        options.checks_creation_time = destination_caps.checks_creation_time;
        options.copy_dir_streams = destination_caps.supports_dir_streams;
        options.time_tolerance_ms = destination_caps.time_tolerance_ms;

#### SC-003-01
Сценарий: обычный
Вход: приёмник — удалённый NTFS или ReFS; проба создаёт поток `probe`, запись `probe` (5 байт) проходит, чтение возвращает 5 байт и те же данные.
Получатель: `FsCapabilities.supports_streams` → `DestinationOptions.copy_streams`.
Способ: разбор
- EV-003-02: создаётся пробный файл и поток, writer валиден.
- EV-003-03: выражение `wrote != FALSE && read == 5 && memcmp(...) == 0` истинно; повторное присваивание не меняет результат.
- EV-003-05: `options.copy_streams = destination_caps.supports_streams`.
Результат: `supports_streams = true`, `copy_streams = true`.
Сохранение: удаляется только повторная запись того же значения; выражение, чтение и закрытие дескрипторов те же; блок закрывается раньше, но все его локальные значения используются до этого места.

#### SC-003-02
Сценарий: граница
Вход: тот же пробный поток; writer валиден и записал 5 байт, reader валиден, но `ReadFile` вернул 0 байт.
Получатель: тот же.
Способ: разбор
- EV-003-02: пробный файл и поток создаются.
- EV-003-03: `read == 5` ложно, поэтому выражение даёт `false`.
- EV-003-05: `copy_streams = false`.
Результат: `supports_streams = false`, `copy_streams = false`.
Сохранение: выражение и его операнды не меняются; удалена только первая запись; ветка отказа остаётся ложной.

### AUD-004 — Исправить — ARCH-02
Место: `../../../src/engine.cpp:1063-1083` и `../../../src/engine.cpp:1085-1105` (`VerifyEntry`).
Факт: сверка потоков файла и каталога повторена почти дословно, различаются только флаги `copy_streams`/`copy_dir_streams` и слова в сообщениях.
Последствие: правка одной ветки (новое сообщение, проверка) не попадает в другую; четыре текста ошибки легко разойдутся.
Допуск: готово
Риск: подстановка
Договор: внутренний — результат сверки и тексты ошибок прежние.
Исправление и проверка: вынести `VerifyStreams(plain, entry, is_dir, context, error)`; вызывать под прежними флагами; сообщения выбирать по `is_dir`, сохранив текущую асимметрию (у файла «Содержимое потока», у каталога «Содержимое потока каталога»). Проверка — SC-004-01 и SC-004-02.

#### EV-004-01
Источник: `../../../src/engine.cpp:1063-1074`
Подтверждает: ветка файла перечисляет потоки, сравнивает число и содержит свой текст ошибки.

            if (options.copy_streams) {
                std::vector<EntryStream> streams;
                if (!EnumNamedStreams(plain, streams, error)) {
                    return false;
                }
                if (streams.size() != entry.streams.size()) {
                    return Fail(error, L"Набор потоков файла не совпадает: " + plain);
                }
                for (std::size_t index = 0; index < streams.size(); ++index) {
                    const std::wstring suffix = StreamSuffix(entry.streams[index].name);
                    std::wstring stream_hash;
                    if (!HashFile(plain + suffix, stream_hash, error)) {

#### EV-004-02
Источник: `../../../src/engine.cpp:1085-1096`
Подтверждает: ветка каталога повторяет тот же код с текстом «каталога».

            if (options.copy_dir_streams) {
                std::vector<EntryStream> streams;
                if (!EnumNamedStreams(plain, streams, error)) {
                    return false;
                }
                if (streams.size() != entry.streams.size()) {
                    return Fail(error, L"Набор потоков каталога не совпадает: " + plain);
                }
                for (std::size_t index = 0; index < streams.size(); ++index) {
                    const std::wstring suffix = StreamSuffix(entry.streams[index].name);
                    std::wstring stream_hash;
                    if (!HashFile(plain + suffix, stream_hash, error)) {

#### EV-004-03
Источник: `../../../src/tests/test_main.cpp:270-273`
Подтверждает: тест основного переноса проверяет поток `Zone.Identifier` в копии.

        std::string zone;
        Check(ReadStream(JoinPath(plan.dest_final, L"readme.txt"), L"Zone.Identifier", zone) &&
                  zone.find("ZoneId=3") != std::string::npos,
              L"alternate stream copied");

#### SC-004-01
Сценарий: обычный
Вход: файл `readme.txt` с потоком `Zone.Identifier`; NTFS.
Получатель: ветка файла `VerifyEntry`.
Способ: разбор
- EV-004-01: ветка файла перечисляет потоки, сравнивает число и хэши.
- EV-004-03: тест переноса находит поток в копии.
Результат: `Check` «alternate stream copied» проходит; ошибки сверки нет.
Сохранение: помощник перечисляет тот же набор, сравнивает то же число и хэши; вызов остаётся под `copy_streams`; тексты файла не меняются.

#### SC-004-02
Сценарий: ошибка
Вход: каталог с одним ожидаемым потоком; в копии потоков 0; `options.copy_dir_streams = true`.
Получатель: ветка каталога `VerifyEntry`.
Способ: разбор
- EV-004-02: `streams.size() != entry.streams.size()`, ветка возвращает `Fail(error, L"Набор потоков каталога не совпадает: " + plain)`.
Результат: ошибка «Набор потоков каталога не совпадает: C:/copy/Data»; `VerifyEntry` возвращает false.
Сохранение: помощник сохраняет этот текст для `is_dir`; вызов остаётся под `copy_dir_streams`; ветка файла не затрагивается.

### AUD-005 — Исправить — ARCH-02, LINK-03
Место: `../../../src/win_util.cpp:20-33` (`ExePath`), `../../../src/win_util.cpp:512-515` (`ExeDirectory`), `../../../src/main_win32.cpp:133-150` (`RestartElevated`).
Факт: `RestartElevated` заново реализует цикл `GetModuleFileNameW` с удвоением буфера, который уже есть в `ExePath`; `ExeDirectory` использует существующий помощник.
Последствие: исправление длинных путей или ошибки `GetModuleFileNameW` нужно вносить в двух местах; копия может отстать.
Допуск: готово
Риск: подстановка
Договор: внутренний — путь к exe, сообщение при пустом результате и аргументы `ShellExecuteW` прежние.
Исправление и проверка: объявить `std::wstring ExePath();` в `win_util.h`, вынести определение из анонимного пространства имён и в `RestartElevated` вызвать его, сохранив проверку пустого результата и сообщение. Проверка — SC-005-01, SC-005-02, SC-005-03.

#### EV-005-01
Источник: `../../../src/win_util.cpp:20-30`
Подтверждает: `ExePath` уже содержит нужный цикл получения пути и роста буфера.

    std::wstring ExePath() {
        std::wstring buffer(MAX_PATH, L'\0');
        for (;;) {
            const DWORD length = GetModuleFileNameW(nullptr, &buffer[0], static_cast<DWORD>(buffer.size()));
            if (length == 0) {
                return std::wstring();
            }
            if (length < buffer.size()) {
                buffer.resize(length);
                return buffer;
            }

#### EV-005-02
Источник: `../../../src/main_win32.cpp:135-146`
Подтверждает: `RestartElevated` повторяет тот же цикл, включая сообщение при нулевой длине.

        for (;;) {
            const DWORD length = GetModuleFileNameW(nullptr, &buffer[0], static_cast<DWORD>(buffer.size()));
            if (length == 0) {
                MessageBoxW(window, L"Не удалось определить путь к программе.", L"Перезапуск", MB_OK | MB_ICONWARNING);
                return;
            }
            if (length < buffer.size()) {
                buffer.resize(length);
                break;
            }
            buffer.resize(buffer.size() * 2);
        }

#### EV-005-03
Источник: `../../../src/main_win32.cpp:147-150`
Подтверждает: полученный путь и его родитель передаются в `ShellExecuteW`.

        const std::wstring directory = ParentPath(buffer);
        const HINSTANCE result =
            ShellExecuteW(window, L"runas", buffer.c_str(), nullptr, directory.empty() ? nullptr : directory.c_str(),
                          SW_SHOWNORMAL);

#### EV-005-04
Источник: `../../../src/win_util.cpp:512-515`
Подтверждает: `ExeDirectory` уже использует `ExePath`, то есть помощник доступен внутри модуля.

    std::wstring ExeDirectory() {
        const std::wstring exe = ExePath();
        return exe.empty() ? std::wstring() : ParentPath(exe);
    }

#### SC-005-01
Сценарий: обычный
Вход: `GetModuleFileNameW` возвращает `C:/Program Files/Linkerino/Linkerino.exe` (38 символов, меньше `MAX_PATH`).
Получатель: `ShellExecuteW` в `RestartElevated`.
Способ: разбор
- EV-005-01: `ExePath` видит `length < buffer.size()` и возвращает путь.
- EV-005-02: `RestartElevated` тем же условием заполняет свой буфер.
- EV-005-03: путь и `ParentPath(buffer)` передаются в `ShellExecuteW(..., L"runas", ...)`.
Результат: запрос на запуск того же exe с рабочим каталогом `C:/Program Files/Linkerino`; сообщение не показывается.
Сохранение: `ExePath` возвращает ту же строку; main передаёт её в те же аргументы `ShellExecuteW`; проверка пустого результата остаётся.

#### SC-005-02
Сценарий: граница
Вход: путь к exe длиной 300 символов (больше `MAX_PATH`); первый вызов возвращает размер буфера, второй — полную длину.
Получатель: тот же.
Способ: разбор
- EV-005-01: первый `length == buffer.size()` не даёт вернуть путь, буфер удваивается; второй вызов возвращает полный путь.
- EV-005-02: копия в `RestartElevated` удваивает буфер так же.
- EV-005-03: в `ShellExecuteW` уходит полный путь.
Результат: запускается тот же exe по полному пути, без обрезки.
Сохранение: `ExePath` и `RestartElevated` используют один и тот же цикл роста; результат и аргументы прежние.

#### SC-005-03
Сценарий: ошибка
Вход: `GetModuleFileNameW` возвращает 0.
Получатель: `MessageBoxW` и выход из `RestartElevated`.
Способ: разбор
- EV-005-01: `ExePath` при `length == 0` возвращает пустую строку.
- EV-005-02: текущий `RestartElevated` показывает сообщение и возвращается.
- EV-005-03: до `ShellExecuteW` управление не доходит.
Результат: сообщение «Не удалось определить путь к программе.»; запуск не выполняется.
Сохранение: после подстановки main проверяет пустой результат `ExePath` и показывает то же сообщение; `ShellExecuteW` не вызывается.

### AUD-006 — Нужно уточнить — FLOW-06, ARCH-09
Место: `../../../src/main_win32.cpp:94-104`, `371-374`; `../../../src/engine.cpp:1695-1700`, `1776-1783`; `../../../src/win_util.cpp:269-274`.
Факт: `UpdateResultPreview` вызывается из обработчика `EN_CHANGE` и на каждое изменение текста выполняет `BuildPlan`, который открывает папки (`CanonicalPath` → `CreateFileW`/`GetFinalPathNameByHandleW`) и читает сведения о томе (`CheckVolumeSupported` → `GetVolumeInformationW`) в потоке окна.
Последствие: на медленном или недоступном сетевом пути каждое нажатие клавиши может задерживать перерисовку; спецификация требует держать интерфейс отзывчивым. Замеров отклика нет.
Допуск: сверка
Ограничение: не проверено время отклика и не решено, считается ли это дефектом архивной 1.1; исправление требует фонового потока или дебаунса и меняет момент проверки, поэтому без решения не правим.

#### EV-006-01
Источник: `../../../src/main_win32.cpp:94-96`
Подтверждает: предпросмотр вызывает `BuildPlan` напрямую.

    void UpdateResultPreview() {
        const Plan plan = BuildPlan(GetText(g_source_edit), GetText(g_dest_edit));
        if (plan.valid) {

#### EV-006-02
Источник: `../../../src/main_win32.cpp:371-374`
Подтверждает: предпросмотр запускается на каждое изменение текста в полях.

                if ((id == kIdSourceEdit || id == kIdDestEdit) && code == EN_CHANGE) {
                    if (!g_running) {
                        UpdateResultPreview();
                    }

#### EV-006-03
Источник: `../../../src/engine.cpp:1695-1700`
Подтверждает: `BuildPlan` открывает папки и канонизирует пути.

        const std::wstring source = CanonicalPath(source_text, &error);
        if (source.empty()) {
            plan.error = L"Не удалось открыть исходную папку: " + Win32ErrorText(error);
            return plan;
        }
        const std::wstring dest_parent = CanonicalPath(dest_text, &error);

#### EV-006-04
Источник: `../../../src/engine.cpp:1775-1783`
Подтверждает: `BuildPlan` проверяет том для обоих путей.

        std::wstring volume_error;
        if (!CheckVolumeSupported(source, volume_error)) {
            plan.error = L"Исходная папка: " + volume_error;
            return plan;
        }
        if (!CheckVolumeSupported(dest_parent, volume_error)) {
            plan.error = L"Папка назначения: " + volume_error;
            return plan;
        }

#### EV-006-05
Источник: `../../../docs/superpowers/specs/2026-11-24-linkerino-design.md:29`
Подтверждает: проект прямо требует держать интерфейс отзывчивым.

    - **Всегда:** проверять ошибки Windows, держать интерфейс отзывчивым, запускать тесты на специально созданных файлах. **Согласовать отдельно:** зависимости для запуска, поддержку сетевых дисков/других файловых систем, изменение системных настроек. **Никогда:** использовать реальные папки пользователя как тестовый стенд, удалять непроверенные данные или молча продолжать после неожиданной ошибки.

#### EV-006-06
Источник: `../../../src/win_util.cpp:269-274`
Подтверждает: `CheckVolumeSupported` читает сведения о томе.

        wchar_t file_system[64] = {0};
        if (!GetVolumeInformationW(root.c_str(), nullptr, 0, nullptr, nullptr, nullptr, file_system, 64)) {
            error = L"Не удалось прочитать сведения о томе " + root + L": " + Win32ErrorText(GetLastError());
            return false;
        }
        return true;

### AUD-007 — На усмотрение — API-03
Место: `../../../src/win_util.h:67`; `../../../src/win_util.cpp:277-286`.
Факт: заголовок объявляет `IsLocalNtfs`, но определения в `win_util.cpp` нет; `DaclToSddl` определён, но не объявлен в заголовке и не вызывается в прочитанных исходниках.
Последствие: мёртвая поверхность API; будущий вызов `IsLocalNtfs` даст ошибку компоновки, `DaclToSddl` — лишний код, который никто не проверяет.
Допуск: сверка
Ограничение: поиск по `src/` не нашёл ни определения `IsLocalNtfs`, ни вызовов `DaclToSddl`; внешняя граница статической библиотеки не проверялась, удаление или сужение видимости без отдельной сверки не планируется.

#### EV-007-01
Источник: `../../../src/win_util.h:67`
Подтверждает: функция объявлена в публичном заголовке.

    bool IsLocalNtfs(const std::wstring& plain, std::wstring& error);

#### EV-007-02
Источник: `../../../src/win_util.cpp:277-286`
Подтверждает: рядом есть только определение `DaclToSddl`, которого нет в заголовке.

    std::wstring DaclToSddl(PSECURITY_DESCRIPTOR descriptor) {
        if (descriptor == nullptr) {
            return std::wstring();
        }
        LPWSTR text = nullptr;
        if (!ConvertSecurityDescriptorToStringSecurityDescriptorW(descriptor, SDDL_REVISION_1, DACL_SECURITY_INFORMATION,
                                                                  &text, nullptr)) {
            return std::wstring();
        }
        std::wstring result(text != nullptr ? text : L"");
