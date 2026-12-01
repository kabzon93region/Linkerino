# CODE-AUDIT/1

## Основание
Linkerino (корень `Z:\T\Linkerino`) переносит папку на новое место и оставляет на старом символьную ссылку. В репозитории две реализации: Rust 2.3.6 (`rust/`) — рабочая, и C++ 1.1 (`src/`) — архивная запасная (README.md:67-70, 104). Проверялись читаемость, структура, переиспользование, связи объектов и типы. Источник правил — `clean-code-audit/references/clean-code-reference.md`: прочитаны введение (строки 1–35), порядок работы (36–57) и полностью таблицы FMT, TXT, FLOW, ARCH, REUSE, API, TYPES, BUG, TST, FIX (58–269). Контроль сохранения поведения — `references/refactor-evidence.md`, карта проверки — `references/audit-checklist.md`.

## Охват
Прочитано полностью: `CMakeLists.txt`; `src/engine.h`, `src/win_util.h`, `src/engine.cpp` (2256 строк), `src/win_util.cpp` (641), `src/main_win32.cpp` (648), `src/tests/test_main.cpp` (1138); `rust/Cargo.toml`, `rust/build.rs`, `rust/src/lib.rs`, `rust/src/win.rs` (1142), `rust/src/engine.rs` (2510), `rust/src/main.rs` (1719), `rust/tests/engine_tests.rs` (1025); `README.md`, `AGENTS.md`, `docs/architecture/CODE_MAP.md`, `.cargo/config.toml`.

Не проверено: `scripts/*.ps1` и `scripts/make-icon.py` (оконные, VHD/SMB и дымовые сценарии — не читались), `rust/Cargo.lock`, `docs/images` (бинарные снимки), `LICENSE`.

Исключено с причиной: `build/` и `rust/target/` — сборочный вывод; `.dsh/` (в том числе `.dsh/chat-stats/*.html` и `.dsh/code-map/CODE-MAP.md`) — служебные выгрузки; `docs/superpowers/specs|plans` — история и планы: помогают навигации, но не доказывают текущее поведение, поэтому доказательствами не служили; `docs/code-review/` — отсутствовал до этого прогона.

Группы правил: FMT, TXT, FLOW, ARCH, LINK, API, TYPE — по всему срезу; BUG и TST — выборочно, поскольку запрос о качестве кода, а не об аудите поведения; тесты читались как опора сценариев. API и типы: подтверждённых расхождений аргументов, единиц и результатов по цепочке «план → execute → отчёт» не найдено; отдельные подозрения (например, что `under_prefix` сравнивает имена по ASCII, а `same_path` — по таблице Windows) сценарием не подтверждены и в замечания не включены.

Выводы сделаны по чтению. Код, сборка, `ctest`, `cargo test`, скрипты и тесты не запускались.

## Качество кода
Читаемость: комментарии объясняют причину и ограничение, а не повторяют строку; имена передают роль. Из общего вида выбивается одна диагностическая строка в движке C++.
Структура: этапы движка разнесены по ясным функциям, но крупные файлы повторяют один и тот же ответ на отказ в нескольких местах.
Переиспользование: общие части в основном вынесены, однако три правила существуют в двух–трёх копиях.

### AUD-001 — Исправить — ARCH-02
Место: `rust/src/engine.rs:690-712` (`build_hardlink_groups`), `:679-688` (`count_names_inside`), `:1985-1998` (фильтр `outside_links` в `execute`).
Факт: правило «запись участвует в группе жёстких ссылок» и ключ группы `(serial, index)` записаны трижды: дважды дословно как `entries[index].is_dir || entries[index].reparse.is_some() || entries[index].links <= 1`, третий раз тем же условием внутри замыкания, где вместо `continue` стоит `return false`.
Последствие: при изменении правила кандидатов (например, исключить записи с расходящимся хэшем или с внешними именами) придётся править три места; если одно отстанет, итоговая заметка о жёстких ссылках перестанет соответствовать фактической группировке.
Допуск: готово
Риск: подстановка
Договор: сохранён — ключ остаётся парой «серийный номер тома + индекс файла», каталоги, reparse-объекты и записи с `links <= 1` по-прежнему отбрасываются, число имён внутри папки и признак `hardlink_primary` у вторичных имён не меняются, а различие хэшей по-прежнему решает только `build_hardlink_groups`.
Исправление и проверка: добавить `fn hardlink_key(entry: &Entry) -> Option<(u64, u64)>` и вызвать её в трёх местах; сравнение хэшей оставить там, где оно есть; после правки прогнать `cargo test --release -- --test-threads=1` (в этом ревью не запускалось).

#### EV-001-01
Источник: `../../../rust/src/engine.rs:690-697`
Подтверждает: первое место — `build_hardlink_groups` сам выбирает кандидатов и строит ключ из тех же двух полей.

    fn build_hardlink_groups(entries: &mut [Entry]) {
        use std::collections::HashMap;
        let mut first: HashMap<(u64, u64), usize> = HashMap::new();
        for index in 0..entries.len() {
            if entries[index].is_dir || entries[index].reparse.is_some() || entries[index].links <= 1 {
                continue;
            }
            let key = (entries[index].serial, entries[index].index);

#### EV-001-02
Источник: `../../../rust/src/engine.rs:679-688`
Подтверждает: второе место — подсчёт имён внутри папки повторяет то же условие и тот же ключ.

    fn count_names_inside(entries: &[Entry]) -> std::collections::HashMap<(u64, u64), usize> {
        let mut counts: std::collections::HashMap<(u64, u64), usize> = std::collections::HashMap::new();
        for entry in entries {
            if entry.is_dir || entry.reparse.is_some() || entry.links <= 1 {
                continue;
            }
            *counts.entry((entry.serial, entry.index)).or_insert(0) += 1;
        }
        counts
    }

#### EV-001-03
Источник: `../../../rust/src/engine.rs:1989-1998`
Подтверждает: третье место — фильтр внешних имён повторяет признак через `return false` и снова собирает ключ.

        let outside_links = entries
            .iter()
            .filter(|entry| {
                if entry.is_dir || entry.reparse.is_some() || entry.links <= 1 {
                    return false;
                }
                let inside = inside_names.get(&(entry.serial, entry.index)).copied().unwrap_or(0);
                inside < entry.links as usize
            })
            .count();

#### EV-001-04
Источник: `../../../rust/tests/engine_tests.rs:207-210`
Подтверждает: обычный сценарий зафиксирован тестом — два имени одной жёсткой ссылки в копии имеют общий индекс и число ссылок 2.

        let first = win::file_info(&Path::new(&plan.dest_final).join("one.txt").to_string_lossy(), false).unwrap();
        let second = win::file_info(&Path::new(&plan.dest_final).join("two.txt").to_string_lossy(), false).unwrap();
        assert_eq!(first.index, second.index);
        assert_eq!(first.links, 2);

#### EV-001-05
Источник: `../../../rust/tests/engine_tests.rs:977-981`
Подтверждает: различающий сценарий зафиксирован тестом — одно имя внутри папки при `links = 2` даёт заметку о ссылке за пределы папки.

        let notes = outcome.notes.clone();
        let backup_exists = win::path_exists(&plan.backup);
        cleanup(&root);
        assert!(outcome.ok, "{} / {}", outcome.message, outcome.detail);
        assert!(notes.contains("за пределы папки"), "the report must mention the unsaved link: {:?}", notes);

#### SC-001-01
Сценарий: обычный
Вход: папка с `one.txt`, у которого есть второе имя `two.txt` (одна жёсткая ссылка: одинаковые `serial`/`index`, `links = 2`, одинаковый хэш).
Получатель: сверка копии (`verify_tree`) и поле `Outcome.notes`.
Способ: точное выражение EV-001-04
- EV-001-01: ключ `(serial, index)` уже встречался, хэши равны, поэтому `two.txt` получает `hardlink_primary = Some(one.txt)`.
- EV-001-02: для того же ключа подсчитано 2 имени внутри папки.
- EV-001-03: условие `2 < 2` ложно, поэтому пара не попадает в `outside_links`.
- EV-001-04: тест того же входа фиксирует общий индекс и число ссылок 2.
Результат: assert_eq!(first.links, 2);
Сохранение: `hardlink_key` возвращает тот же `Some((serial, index))` для обоих имён, отбор кандидатов и подсчёт числа имён остаются прежними, заметка о внешних ссылках не появляется.

#### SC-001-02
Сценарий: граница
Вход: папка с одним файлом `inside.txt` (`links = 2`, второе имя — вне переносимой папки).
Получатель: `Outcome.notes` в отчёте о переносе.
Способ: разбор
- EV-001-02: подсчёт даёт 1 имя для ключа файла.
- EV-001-03: `1 < 2` истинно, поэтому `outside_links = 1`, и в заметку попадает «Жёсткие ссылки за пределы папки не сохранены: 1 файл(ов)…».
- EV-001-05: тест того же входа проверяет, что заметка говорит о ссылке за пределы папки.
Результат: заметка содержит «за пределы папки», перенос считается успешным.
Сохранение: `hardlink_key` возвращает тот же ключ, счётчик внутри остаётся 1, сравнение с `links` не меняется, текст заметки складывается в том же месте.

### AUD-002 — Исправить — ARCH-01, ARCH-02
Место: `rust/src/engine.rs:1856-1876` (`stop_before_publish`), повторные пары в `execute`: `:1967-1971`, `:1974-1979`, `:2010-2016`, `:2019-2026`, `:2070-2076`, `:2116-2120`, `:2140-2146`.
Факт: семь участков повторяют пару «`cleanup_staging(...)` затем `fail(...)`» (`fail` — псевдоним `fail_transfer`, объявленный в `:1910`), хотя рядом есть `stop_before_publish`, выполняющая ровно эти два шага в ветке «не отменено».
Последствие: новый шаг перед записью отказа (например, пометка остатка или дополнительная диагностика) требует правки в семи местах; пропущенное место даёт другой итог при том же отказе.
Допуск: готово
Риск: подстановка
Договор: сохранён — порядок «очистка временной папки → `outcome.ok = false`, сообщение, `detail` → запись состояния `failed` в журнал» и все тексты сохраняются; ветка отмены остаётся только у прежних четырёх вызовов `stop_before_publish`.
Исправление и проверка: вынести `fail_before_publish(outcome, journal, plan, staging_id, created, message, error)` (очистка плюс `fail_transfer`) и перевести на неё семь участков, а `stop_before_publish` оставить обёрткой с проверкой отмены; после правки прогнать `low_space_stops_before_copying`, `verify_mismatch_keeps_original`, `copy_failure_keeps_original`, `extra_object_in_copy_is_rejected` (в этом ревью не запускались).

#### EV-002-01
Источник: `../../../rust/src/engine.rs:1867-1876`
Подтверждает: существующий помощник делает те же два шага в порядке «очистка → отказ», отделяя только ветку отмены.

        cleanup_staging(outcome, plan, staging_id, created);
        if cancelled {
            outcome.cancelled = true;
            outcome.message = cancelled_message.to_string();
            outcome.detail = error.clone();
            let _ = journal.save("cancelled", &format!("error={}", error));
            return;
        }
        fail_transfer(outcome, journal, message.to_string(), error, "failed");
    }

#### EV-002-02
Источник: `../../../rust/src/engine.rs:2011-2016`
Подтверждает: участок отказа по потокам повторяет пару вручную, а не вызывает существующий помощник.

            cleanup_staging(&mut outcome, plan, staging_id, &created);
            fail(&mut outcome, &journal,
                 "В папке есть именованные потоки, а новое место их не поддерживает. Оригинал не изменён.".into(),
                 format!("Файлов с потоками: {}. Файловая система назначения: {}.", files_with_streams, caps.fs),
                 "failed");
            return outcome;

#### EV-002-03
Источник: `../../../rust/src/engine.rs:2070-2076`
Подтверждает: второй участок (нехватка места) повторяет ту же пару с другим текстом.

            if total_bytes > free {
                cleanup_staging(&mut outcome, plan, staging_id, &created);
                fail(&mut outcome, &journal, "На новом диске недостаточно свободного места. Оригинал не изменён.".into(),
                     format!("Нужно {} байт, свободно {}", total_bytes, free), "failed");
                return outcome;
            }
        }

#### EV-002-04
Источник: `../../../rust/src/engine.rs:2116-2120`
Подтверждает: третий участок (тестовый сбой сверки) устроен так же.

        if faults.verify_mismatch {
            cleanup_staging(&mut outcome, plan, staging_id, &created);
            fail(&mut outcome, &journal, "Сверка копии не прошла. Оригинал не изменён.".into(), "Тестовый сбой сверки".into(), "failed");
            return outcome;
        }

#### EV-002-05
Источник: `../../../rust/tests/engine_tests.rs:333-339`
Подтверждает: обычный сценарий (нехватка места) зафиксирован тестом: отказ, текст причины, временная папка удалена.

        let faults = Faults { low_space: true, ..Default::default() };
        let outcome = engine::execute(&plan, None, &faults);
        assert!(!outcome.ok);
        assert!(outcome.message.contains("недостаточно свободного места"), "{}", outcome.message);
        assert!(read(&source.join("file.txt")) == b"payload");
        assert!(!win::path_exists(&plan.staging));
        assert!(!win::path_exists(&plan.dest_final));

#### EV-002-06
Источник: `../../../rust/tests/engine_tests.rs:362-368`
Подтверждает: различающий сценарий (сбой сверки) зафиксирован тестом с другим текстом и тем же требованием очистки.

        let faults = Faults { verify_mismatch: true, ..Default::default() };
        let outcome = engine::execute(&plan, None, &faults);
        assert!(!outcome.ok);
        assert!(outcome.message.contains("Сверка копии не прошла"), "{}", outcome.message);
        assert!(!win::is_reparse(&source.to_string_lossy()));
        assert!(!win::path_exists(&plan.dest_final));
        assert!(!win::path_exists(&plan.staging));

#### SC-002-01
Сценарий: обычный
Вход: папка `Data` с двумя файлами и флаг `Faults { low_space: true }`.
Получатель: `Outcome` и временная папка `plan.staging`.
Способ: точное выражение EV-002-05
- EV-002-03: при `total_bytes > 0` вызывается очистка временной папки, затем отказ с текстом «На новом диске недостаточно свободного места. Оригинал не изменён.» и состоянием `failed`.
- EV-002-05: тест того же входа фиксирует итог.
Результат: assert!(outcome.message.contains("недостаточно свободного места"), "{}", outcome.message);
Сохранение: `fail_before_publish` делает `cleanup_staging`, затем `fail_transfer` с теми же аргументами и в том же порядке; тексты и `leftover` не меняются.

#### SC-002-02
Сценарий: граница
Вход: та же папка с флагом `Faults { verify_mismatch: true }` (отказ после успешной сверки, когда временная папка уже заполнена).
Получатель: `Outcome` и временная папка `plan.staging`.
Способ: точное выражение EV-002-06
- EV-002-04: очистка и отказ с текстом «Сверка копии не прошла. Оригинал не изменён.» и `detail = "Тестовый сбой сверки"`.
- EV-002-06: тест того же входа фиксирует итог и отсутствие ссылки.
Результат: assert!(outcome.message.contains("Сверка копии не прошла"), "{}", outcome.message);
Сохранение: ветка отказа та же, очистка выполняется до записи журнала, поэтому удаление заполненной временной папки и порядок сообщений остаются прежними.

### AUD-003 — Исправить — ARCH-01, ARCH-02
Место: `src/engine.cpp:2177-2209` (`JournalNeedsAttention`), `src/main_win32.cpp:258-275` (`JournalStateText`).
Факт: обе функции одинаково находят первое `state=`, берут остаток строки до `\n` и срезают завершающие `\r` и пробелы; отличает их только дополнительное правило движка «`state=` не в начале строки → запись требует внимания».
Последствие: у строки журнала два независимых читателя; правка формата (например, `state:` вместо `state=`) должна попасть в оба места, иначе окно и движок разойдутся.
Допуск: готово
Риск: подстановка
Договор: сохранён — значение состояния по-прежнему читается из первого вхождения `state=`, заканчивается на `\n`, обрезаются `\r` и пробелы; правило «не с начала строки — требует внимания» остаётся в движке и по-прежнему не применяется в окне.
Исправление и проверка: объявить `std::wstring JournalStateValue(const std::wstring& journal_text)` в `src/engine.h`, реализовать в `src/engine.cpp`, вызвать из `JournalNeedsAttention` после собственной проверки начала строки и из окна вместо разбора на месте; обновить карту кода (`docs/architecture/CODE_MAP.md:58`). Проверка без запуска: два текста журнала из SC и существующий `TestJournalWritten` (находит `state=` в записи).

#### EV-003-01
Источник: `../../../src/engine.cpp:2187-2198`
Подтверждает: движок находит маркер, отрезает строку и обрезает `\r` и пробелы, а правило начала строки проверяет отдельно.

        const std::size_t marker = text.find(L"state=");
        if (marker == std::wstring::npos || (marker != 0 && text[marker - 1] != L'\n')) {
            return true;
        }
        std::size_t start = marker + std::wstring(L"state=").size();
        std::size_t end = text.find(L'\n', start);
        if (end == std::wstring::npos) {
            end = text.size();
        }
        std::wstring state = text.substr(start, end - start);
        while (!state.empty() && (state.back() == L'\r' || state.back() == L' ')) {
            state.pop_back();

#### EV-003-02
Источник: `../../../src/main_win32.cpp:260-271`
Подтверждает: окно повторяет ту же нарезку и тоже обрезает `\r` и пробелы, но без правила начала строки.

        const std::size_t marker = text.find(L"state=");
        if (marker == std::wstring::npos) {
            return std::wstring();
        }
        const std::size_t start = marker + std::wstring(L"state=").size();
        // Both builds share the journal folder, and they do not have to agree on the line ending.
        std::size_t end = text.find(L'\n', start);
        if (end == std::wstring::npos) {
            end = text.size();
        }
        std::wstring state = text.substr(start, end - start);
        while (!state.empty() && (state.back() == L'\r' || state.back() == L' ')) {

#### SC-003-01
Сценарий: обычный
Вход: текст журнала `state=cleanup-skipped\r\nsource=C:\\a\r\ndest=D:\\b\r\n` (запись C++-сборки с CRLF).
Получатель: список «Незавершённый перенос» в окне и отбор `FindUnfinishedJournals`.
Способ: разбор
- EV-003-01: маркер на позиции 0, значение `cleanup-skipped\r`, завершающий `\r` срезан, состояние найдено в списке — запись требует внимания.
- EV-003-02: значение читается так же и показывается в квадратных скобках.
Результат: журнал попадает в список, окно показывает `[cleanup-skipped]`.
Сохранение: `JournalStateValue` возвращает ровно `cleanup-skipped` в обоих местах; правило начала строки и список состояний остаются у движка.

#### SC-003-02
Сценарий: граница
Вход: текст `note=state=failed\n` — маркер `state=` не в начале строки.
Получатель: отбор `FindUnfinishedJournals` и список в окне.
Способ: разбор
- EV-003-01: маркер найден не в начале строки, поэтому движок отвечает «требует внимания», не разбирая значение.
- EV-003-02: окно всё равно показывает `failed`.
Результат: движок относит запись к требующим внимания, окно показывает `[failed]`.
Сохранение: общая функция отвечает только за значение (`failed`), проверка начала строки остаётся в движке, поэтому ответы обоих читателей не меняются.

### AUD-004 — Исправить — ARCH-02
Место: `src/win_util.cpp:321-341` (проба потоков файла), `src/win_util.cpp:412-436` (проба потоков каталога).
Факт: обе пробы пишут значение в поток `:probe:$DATA`, закрывают писателя, переоткрывают поток на чтение, читают ровно записанный объём и сравнивают `memcmp` с тем же значением; различаются только база («пробный файл» и «пробный каталог»), нагрузка (5 и 8 байт) и заполняемое поле возможностей.
Последствие: техника пробы записана дважды; изменение порядка (например, обязательный сброс писателя перед чтением) нужно вносить дважды, и одна из проб может отстать от другой.
Допуск: готово
Риск: подстановка
Договор: сохранён — проба возвращает истину только при удачной записи, успешном повторном чтении того же объёма и совпадении байтов; у каждого вызова остаются свои нагрузка и длина, `caps.supports_streams` и `caps.supports_dir_streams` заполняются в прежних местах и прежними значениями.
Исправление и проверка: вынести `bool ProbeNamedStream(const std::wstring& base, const char* payload, std::size_t size)`; оба блока вызывают её, создание и удаление `probe_dir` остаются у каталоговой пробы. Проверка без запуска: исходы выводятся из EV; ветка выполняется только на нелокальном NTFS (ReFS/SMB/exFAT/FAT), покрытие — `scripts/test-filesystems.ps1`, который в этом ревью не запускался.

#### EV-004-01
Источник: `../../../src/win_util.cpp:322-332`
Подтверждает: проба файла пишет «probe», закрывает писателя и открывает поток на чтение.

            const std::wstring stream_path = file + L":probe:$DATA";
            Handle writer(CreateFileW(ApiPath(stream_path).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                                      FILE_ATTRIBUTE_NORMAL, nullptr));
            if (writer.valid()) {
                const char payload[] = "probe";
                DWORD written = 0;
                const BOOL wrote = WriteFile(writer.get(), payload, 5, &written, nullptr);
                writer.Close();
                Handle reader(CreateFileW(ApiPath(stream_path).c_str(), GENERIC_READ,
                                          FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL,
                                          nullptr));

#### EV-004-02
Источник: `../../../src/win_util.cpp:333-339`
Подтверждает: та же проба сравнивает прочитанные 5 байт с записанными и заполняет `supports_streams`.

                if (reader.valid()) {
                    char buffer[8] = {0};
                    DWORD read = 0;
                    caps.supports_streams = wrote != FALSE &&
                                            ReadFile(reader.get(), buffer, 5, &read, nullptr) != FALSE && read == 5 &&
                                            memcmp(buffer, payload, 5) == 0;
                }

#### EV-004-03
Источник: `../../../src/win_util.cpp:414-425`
Подтверждает: проба каталога делает то же с другой нагрузкой и другой базой.

            if (CreateDirectoryW(ApiPath(probe_dir).c_str(), nullptr)) {
                const std::wstring dir_stream_path = probe_dir + L":probe:$DATA";
                const char dir_payload[] = "dirprobe";
                Handle dir_writer(CreateFileW(ApiPath(dir_stream_path).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                                          FILE_ATTRIBUTE_NORMAL, nullptr));
                if (dir_writer.valid()) {
                    DWORD written = 0;
                    const BOOL wrote = WriteFile(dir_writer.get(), dir_payload, 8, &written, nullptr);
                    dir_writer.Close();
                    Handle dir_reader(CreateFileW(ApiPath(dir_stream_path).c_str(), GENERIC_READ,
                                              FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
                                              FILE_ATTRIBUTE_NORMAL, nullptr));

#### EV-004-04
Источник: `../../../src/win_util.cpp:426-431`
Подтверждает: сравнение повторяет прозу файловой пробы с длиной 8 и заполняет `supports_dir_streams`.

                    if (dir_reader.valid()) {
                        char buffer[16] = {0};
                        DWORD read = 0;
                        caps.supports_dir_streams = wrote != FALSE &&
                                                    ReadFile(dir_reader.get(), buffer, 8, &read, nullptr) != FALSE &&
                                                    read == 8 && memcmp(buffer, dir_payload, 8) == 0;

#### SC-004-01
Сценарий: обычный
Вход: пробный файл на приёмнике без потоков (`supports_streams == false`), запись «probe» в `:probe:$DATA` проходит, повторное чтение возвращает те же 5 байт.
Получатель: поле `FsCapabilities::supports_streams`.
Способ: разбор
- EV-004-01: писатель открыт и закрыт, поток переоткрыт на чтение.
- EV-004-02: `wrote != FALSE`, прочитано 5 байт, `memcmp` равен 0, поэтому `supports_streams = true`.
Результат: `supports_streams == true`.
Сохранение: общая функция получает те же базу, нагрузку и длину 5 и возвращает ту же конъюнкцию; поле заполняется в том же месте.

#### SC-004-02
Сценарий: граница
Вход: пробный каталог, запись «dirprobe» (8 байт) в `:probe:$DATA` проходит, повторное чтение возвращает те же 8 байт.
Получатель: поле `FsCapabilities::supports_dir_streams`.
Способ: разбор
- EV-004-03: каталог создан, писатель закрыт, поток переоткрыт.
- EV-004-04: прочитано 8 байт, `memcmp` равен 0, поэтому `supports_dir_streams = true`.
Результат: `supports_dir_streams == true`.
Сохранение: общая функция получает нагрузку 8 байт и базу «пробный каталог»; создание и удаление `probe_dir` остаются на месте, поле заполняется тем же значением.

### AUD-005 — На усмотрение — ARCH-02
Место: `src/win_util.cpp:294-301` (`ProbeFilesystem`).
Факт: для exFAT и для всех прочих файловых систем записаны отдельные ветки с одинаковым значением `caps.time_tolerance_ms = 2000`.
Последствие: ветки создают впечатление, что exFAT требует особого допуска; читатель и будущая правка будут искать различие, которого нет, и одна из ветвей может незаметно измениться.
Допуск: готово
Риск: локальный
Договор: сохранён — допуск для NTFS (0 на локальном томе, 2000 на сетевом), exFAT и прочих файловых систем остаётся 2000 мс.
Исправление и проверка: оставить `if (is_ntfs) { … } else { caps.time_tolerance_ms = 2000; }`; после правки прогнать `scripts/test-filesystems.ps1` (не запускался).

#### EV-005-01
Источник: `../../../src/win_util.cpp:294-301`
Подтверждает: вторая и третья ветви присваивают одно и то же значение.

        if (is_ntfs) {
            caps.attribute_mask |= FILE_ATTRIBUTE_NOT_CONTENT_INDEXED | FILE_ATTRIBUTE_TEMPORARY;
            caps.time_tolerance_ms = caps.remote ? 2000 : 0;
        } else if (_wcsicmp(caps.file_system.c_str(), L"exFAT") == 0) {
            caps.time_tolerance_ms = 2000;
        } else {
            caps.time_tolerance_ms = 2000;
        }

#### SC-005-01
Сценарий: обычный
Вход: приёмник с `file_system = "exFAT"`, `remote = false`.
Получатель: `FsCapabilities::time_tolerance_ms`.
Способ: разбор
- EV-005-01: `is_ntfs` ложно, срабатывает ветвь exFAT и записывает 2000.
Результат: `time_tolerance_ms == 2000`.
Сохранение: после слияния вход попадает в `else` и получает то же значение 2000.

#### SC-005-02
Сценарий: граница
Вход: приёмник с `file_system = "FAT32"`, `remote = false`.
Получатель: `FsCapabilities::time_tolerance_ms`.
Способ: разбор
- EV-005-01: `is_ntfs` ложно, имя не exFAT, срабатывает последняя ветвь и записывает 2000.
Результат: `time_tolerance_ms == 2000`.
Сохранение: после слияния вход попадает в `else` и получает то же значение 2000; NTFS-ветвь не затрагивается.

### AUD-006 — На усмотрение — FMT-04
Место: `src/engine.cpp:1106` (`VerifyEntry`, ветка каталога).
Факт: один оператор `LogLine` собирает шесть конкатенаций и четыре `std::to_wstring(...)` в строке длиной около 380 символов.
Последствие: строку нельзя прочитать без горизонтальной прокрутки; при правке легко перепутать порядок подписей и значений.
Допуск: готово
Риск: локальный
Договор: сохранён — текст строки лога совпадает посимвольно.
Исправление и проверка: разложить конкатенацию по строкам, не меняя порядок частей; после правки проверить строку лога при несовпадении дат каталога (сценарий SC-006-01).

#### EV-006-01
Источник: `../../../src/engine.cpp:1103-1108`
Подтверждает: диагностика собрана одной строкой и содержит подписи и значения в порядке «created, modified, actual created, actual modified, tolerance».

            if (!TimesMatch(actual.modified, entry.modified, options.time_tolerance_ms) ||
                (options.checks_creation_time &&
                 !TimesMatch(actual.created, entry.created, options.time_tolerance_ms))) {
                LogLine(L"dir time mismatch " + plain + L" expected created=" + std::to_wstring(FileTimeToU64(entry.created)) + L" modified=" + std::to_wstring(FileTimeToU64(entry.modified)) + L" actual created=" + std::to_wstring(FileTimeToU64(actual.created)) + L" modified=" + std::to_wstring(FileTimeToU64(actual.modified)) + L" tolerance=" + std::to_wstring(options.time_tolerance_ms));
                return Fail(error, L"Даты каталога не совпадают: " + plain);
            }

#### SC-006-01
Сценарий: обычный
Вход: копия каталога, у которого записанная и фактическая дата создания расходятся больше допуска, поэтому срабатывает ветка диагностики.
Получатель: файл `Linkerino.log` (`LogLine`).
Способ: разбор
- EV-006-01: формируется одна строка `dir time mismatch <plain> expected created=<u64> modified=<u64> actual created=<u64> modified=<u64> tolerance=<ms>`, затем возвращается отказ «Даты каталога не совпадают».
Результат: та же строка лога с теми же числами и подписями.
Сохранение: меняются только переносы строк в исходнике; части конкатенации, их порядок и значения остаются прежними.
