# CODE-AUDIT/1

## Основание
Linkerino, корень `Z:\T\Linkerino`: Windows-программа для переноса папки с созданием ссылки на старом месте; основная реализация на Rust, архивная — на C++. Цель — качество кода без изменения поведения. Источники: правила проекта `AGENTS.md`, README, карта кода, манифесты и справочник clean-code-audit.

## Охват
По чтению: полностью просмотрены `rust/src/main.rs`, `rust/src/engine.rs`, `rust/src/win.rs`, `rust/src/lib.rs`, `rust/build.rs`, заголовки и реализации C++ в `src/`, манифесты и README. Rust-тесты просмотрены частично: `rust/tests/engine_tests.rs:1-260`, встроенные тесты в прочитанных модулях. Не проверены остальные строки интеграционных тестов Rust, `src/tests/test_main.cpp`, скрипты и конфигурации CI; продолжать с них и затем отдельно пройти все вызовы и ветви крупных функций. Чтение всех строк исходника не означает исчерпывающую проверку всех маршрутов. Исключены зависимости, бинарные ресурсы, сборочный вывод `build/`, `rust/target/` и прежние отчёты `docs/code-review/`. По карте проверены применимые аспекты читаемости, структуры, функций, переиспользования, связей и типов в прочитанных участках; функциональность и безопасность не аудировались. Проект, код, сборка и тесты не запускались.

## Качество кода
Читаемость: обнаружены два комментария, расходящихся с соседним кодом.
Структура: обновление окна сочетает несколько обязанностей; перед разбиением нужна сверка последовательности.
Переиспользование: в рассмотренных местах есть общие помощники; вывод не распространяется на непроверенные тесты и скрипты.

### AUD-001 — Исправить — TXT-06
Место: `rust/src/win.rs:561-566`, комментарий к `read_unicode`.
Факт: комментарий называет код `0x1B`, а константа рядом равна `0x0000000D`.
Последствие: при разборе отказа комментарий направляет читателя к другому числовому значению.
Допуск: готово
Риск: локальный
Договор: сохранён — меняется только комментарий, значение ошибки и ветвления не меняются.
Исправление и проверка: привести число в комментарии к значению константы, не трогая исполняемый код; будущей проверкой сопоставить текст с константой и просмотреть diff.

#### EV-001-01
Источник: `../../../rust/src/win.rs:561-566`
Подтверждает: комментарий и возвращаемая константа содержат разные числа; нечётная длина возвращает константу.

    fn read_unicode(raw: &[u8], base: usize, offset: usize, length: usize) -> Result<String, u32> {
        // 0x1B: ERROR_INVALID_DATA - a malformed reparse buffer must never be read past its end.
        const INVALID_DATA: u32 = 0x0000000D;
        if length % 2 != 0 {
            return Err(INVALID_DATA);
        }

#### EV-001-02
Источник: `../../../rust/src/win.rs:606-614`
Подтверждает: разбор символьной ссылки передаёт длину имени в `read_unicode` и распространяет ошибку.

        let (substitute, relative) = if tag == IO_REPARSE_TAG_SYMLINK {
            // Tag header: 4 offsets/lengths (8 bytes) + flags (4 bytes).
            if total < 20 {
                return Err(INVALID_DATA);
            }
            let offset = u16::from_le_bytes([buffer[8], buffer[9]]) as usize;
            let length = u16::from_le_bytes([buffer[10], buffer[11]]) as usize;
            let flags = u32::from_le_bytes([buffer[16], buffer[17], buffer[18], buffer[19]]);
            (read_unicode(&buffer[..total], 20, offset, length)?, (flags & 1) != 0)

#### SC-001-01
Сценарий: ошибка
Вход: `parse_reparse` получает блок с тегом символьной ссылки, прошедший предыдущие проверки размера, `total = 20`, байты длины имени `[1, 0]`.
Получатель: вызывающий код `parse_reparse`.
Способ: разбор
- EV-001-02: при `total = 20` ветка принимает размер заголовка, читает длину 1 и передаёт её в `read_unicode`; оператор `?` распространяет ошибку.
- EV-001-01: 1 нечётно, поэтому функция возвращает `Err(INVALID_DATA)`, где значение равно `0x0000000D`.
Результат: `Err(0x0000000D)`
Сохранение: исправление только комментария не изменяет чтение длины, вычисление и возвращаемый код.

### AUD-002 — Исправить — TXT-06
Место: `rust/src/engine.rs:2354-2365`, комментарий перед переименованием.
Факт: комментарий говорит о записи намерения создать ссылку до переименования оригинала, но запись `linking` стоит после переименования.
Последствие: читатель неверно представляет последовательность изменений и записей журнала.
Допуск: готово
Риск: локальный
Договор: сохранён — порядок действий и записи журнала остаётся прежним; меняется только комментарий.
Исправление и проверка: описать фактический порядок: переименование, запись `backup`, запись `linking`, создание ссылки; будущая проверка — сопоставить комментарий с соседним кодом и просмотреть diff без изменения операций.

#### EV-002-01
Источник: `../../../rust/src/engine.rs:2354-2365`
Подтверждает: комментарий утверждает запись намерения до переименования; фактическое переименование предшествует записи `backup`.

        // Relink. The intention to create a link is recorded before the original is renamed, so a
        // crash at any point leaves a state that matches what a person will actually find on disk.
        ctx.phase = Phase::Link;
        ctx.item = plan.source.clone();
        ctx.report(true);
        if !win::move_path_through(&plan.source, &plan.backup, false) {
            outcome.leftover = plan.dest_final.clone();
            fail(&mut outcome, &mut journal, "Копия готова, но переименовать оригинал не удалось. Исходная папка не изменена.".into(),
                 win::error_text(win::last_error()), "published");
            return outcome;
        }
        if let Err(error) = journal.save("backup", "") {

#### EV-002-02
Источник: `../../../rust/src/engine.rs:2378-2389`
Подтверждает: запись `linking` расположена после ветки записи `backup`.

        if let Err(error) = journal.save("linking", "") {
            let restored = win::move_path_through(&plan.backup, &plan.source, false);
            outcome.leftover = if restored { plan.dest_final.clone() } else { plan.backup.clone() };
            fail(&mut outcome, &mut journal,
                 if restored {
                     "Журнал восстановления недоступен, поэтому ссылка не создавалась. Исходная папка на месте.".into()
                 } else {
                     "Журнал восстановления недоступен. Данные целы в двух местах, ссылка не создавалась.".into()
                 },
                 error, if restored { "published" } else { "relink-failed-leftover" });
            return outcome;
        }

#### EV-002-03
Источник: `../../../rust/src/engine.rs:2390-2394`
Подтверждает: после записи `linking` при отсутствии тестового отказа вызывается создание ссылки.

        let link_result = if faults.link_failure {
            Err(1u32)
        } else {
            win::symlink(&plan.source, &plan.dest_final, true)
        };

#### SC-002-01
Сценарий: обычный
Вход: переименование и обе записи журнала успешны, `faults.link_failure = false`.
Получатель: вызов `win::symlink` в `execute`.
Способ: разбор
- EV-002-01: сначала выполняется переименование источника в резерв, затем выполняется запись состояния `backup`.
- EV-002-02: при успешной записи `backup` следующей выполняется запись `linking`; при её успехе ветка ошибки пропускается.
- EV-002-03: при `faults.link_failure = false` вызывается `win::symlink` с источником, итоговым назначением и `true`.
Результат: вызов `win::symlink(&plan.source, &plan.dest_final, true)` после переименования и обеих записей.
Сохранение: исправляется только текст комментария, код и порядок вызовов остаются на месте.

### AUD-003 — Нужно уточнить — FLOW-01
Место: `rust/src/main.rs:738-1045`, `App::update`.
Факт: один обработчик обновления окна включает отмену при закрытии, управление снимком и построение окна подтверждения.
Последствие: чтобы изменить одну из этих частей, приходится учитывать порядок действий и общее состояние в том же обработчике.
Допуск: сверка
Ограничение: прежде чем выбирать границу выделения, нужно отдельно проследить порядок обновления состояния, перерисовки, закрытия, снимка и подтверждения, включая эффекты в egui; безопасный перенос пока не доказан.

#### EV-003-01
Источник: `../../../rust/src/main.rs:756-766`
Подтверждает: обработчик запрашивает отмену переноса и управляет закрытием окна.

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

#### EV-003-02
Источник: `../../../rust/src/main.rs:767-771`
Подтверждает: в том же обработчике отдельно управляется запрос снимка.

            if self.screenshot.is_some() {
                self.frames += 1;
                if self.frames == 3 && !self.screenshot_requested {
                    ctx.send_viewport_cmd(egui::ViewportCommand::Screenshot);
                    self.screenshot_requested = true;

#### EV-003-03
Источник: `../../../rust/src/main.rs:936-943`
Подтверждает: далее обработчик создаёт окно подтверждения плана.

            if let Some(plan) = self.confirm.clone() {
                let mut close = false;
                let mut accept = false;
                egui::Window::new("Подтверждение")
                    .collapsible(false)
                    .resizable(false)
                    .anchor(egui::Align2::CENTER_CENTER, egui::vec2(0.0, 0.0))
                    .show(ctx, |ui| {
