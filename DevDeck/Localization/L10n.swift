import Foundation

/// Central catalog of every user-facing string, in English and Russian.
///
/// One namespace, one place to translate. Each entry resolves to the current
/// language via `t(_:_:)`. Call sites read these (e.g. `Text(L10n.commands)`),
/// so switching language in Settings updates the whole UI live.
enum L10n {

    // MARK: - Sections (popover & main window)

    static var commands: String { t("Commands", "Команды") }
    static var daemons: String { t("Daemons", "Демоны") }
    static var chains: String { t("Chains", "Цепочки") }

    // MARK: - Popover

    static var noCommandsYet: String { t("No commands yet", "Команд пока нет") }
    static var memory: String { t("Memory", "Память") }
    static var swap: String { t("Swap", "Своп") }
    static var openDevDeck: String { t("Open DevDeck…", "Открыть DevDeck…") }
    static var revealLogHelp: String { t("Reveal devdeck.log in Finder", "Показать devdeck.log в Finder") }
    static var quit: String { t("Quit", "Выход") }
    static var run: String { t("Run", "Запустить") }
    static var stop: String { t("Stop", "Остановить") }
    static var logs: String { t("Logs", "Логи") }

    static var quitConfirmTitle: String { t("Quit DevDeck?", "Выйти из DevDeck?") }
    static var quitConfirmMessage: String {
        t("The app will quit completely — its menu bar icon will disappear.",
          "Приложение закроется полностью — иконка из строки меню исчезнет.")
    }
    static var quitButton: String { t("Quit", "Выйти") }
    static var cancel: String { t("Cancel", "Отмена") }
    static var done: String { t("Done", "Готово") }

    // MARK: - Closed-lid keep-awake

    static var awakeTitle: String { t("Work with lid closed", "Работать с закрытой крышкой") }
    static var awakeEnable: String { t("Enable", "Включить") }
    static var awakeDisable: String { t("Disable", "Выключить") }
    static var awakeStarting: String { t("Waiting for authorization…", "Ожидание разрешения…") }
    static var awakeStopping: String { t("Restoring sleep…", "Восстановление сна…") }
    static var awakeActive: String { t("Sleep disabled · screen may turn off", "Сон отключён · экран может гаснуть") }
    static var awakeDetails: String {
        t("All processes keep running, on AC or battery. Automatically ends at 20% battery, high thermal pressure, or when DevDeck quits. Keep the Mac ventilated.",
          "Все процессы продолжают работать, в том числе от батареи. Режим выключится при заряде 20%, перегреве или выходе из DevDeck. Обеспечьте вентиляцию Mac.")
    }
    static var awakeLimits: String {
        t("Auto-off: 20% battery · heat · app quit", "Автоотключение: 20% заряда · перегрев · выход")
    }
    static var awakeDuration: String { t("Duration", "Длительность") }
    static var awake30Minutes: String { t("30 min", "30 мин") }
    static var awake1Hour: String { t("1 hour", "1 час") }
    static var awake2Hours: String { t("2 hours", "2 часа") }
    static var awakeIndefinite: String { t("Indefinitely", "Бессрочно") }
    static var awakeRecovery: String { t("Restore sleep", "Восстановить сон") }
    static var awakeRecoveryHelp: String {
        t("A previous session did not finish restoring sleep. Restore its original setting with administrator authorization.",
          "Предыдущая сессия не завершила восстановление сна. Верните исходную настройку с разрешением администратора.")
    }
    static var awakeThermalStop: String { t("Disabled due to high thermal pressure.", "Выключено из-за перегрева.") }
    static var awakeRestoreFailed: String { t("Sleep was not restored. Try Restore sleep.", "Не удалось восстановить сон. Нажмите «Восстановить сон».") }
    static var awakeError: String { t("Keep-awake failed", "Ошибка режима бодрствования") }

    // MARK: - Exit dialog (live daemons)

    static func exitDaemonsActive(_ count: Int) -> String {
        t("Active background daemons: \(count)", "Активны фоновые демоны: \(count)")
    }
    static var exitDaemonsQuestion: String {
        t("What should happen to the background processes (e.g. kubectl port-forward) before quitting?",
          "Что сделать с фоновыми процессами (например kubectl port-forward) перед выходом?")
    }
    static var exitKill: String { t("Kill", "Убить") }
    static var exitKeepInBackground: String { t("Keep in background", "Оставить в фоне") }

    // MARK: - Main window

    static var untitled: String { t("(untitled)", "(без имени)") }
    static var settings: String { t("Settings", "Настройки") }
    static var newCommand: String { t("New command", "Новая команда") }
    static var newDaemon: String { t("New daemon", "Новый демон") }
    static var newChain: String { t("New chain", "Новая цепочка") }
    static var selectPlaceholder: String {
        t("Select a command or chain on the left, or create a new one (+)",
          "Выберите команду или цепочку слева, или создайте новую (+)")
    }
    static var commandTab: String { t("Command", "Команда") }
    static var chainTab: String { t("Chain", "Цепочка") }

    // MARK: - Command editor

    static var commandSection: String { t("Command", "Команда") }
    static var name: String { t("Name", "Имя") }
    static var commandFieldLabel: String { t("Command (zsh -lc)", "Команда (zsh -lc)") }
    static var workingDirectory: String { t("Working directory", "Рабочая директория") }
    static var choose: String { t("Choose…", "Выбрать…") }
    static var daemonToggle: String { t("Daemon (long-running)", "Демон (долгоживущий)") }
    static var needsSudoToggle: String { t("Requires sudo", "Требует sudo") }
    static var openInTerminalToggle: String { t("Open in terminal (Ghostty)", "Открывать в терминале (Ghostty)") }
    static var terminalModePicker: String { t("Terminal mode (shared)", "Режим терминала (общий)") }
    static var terminalWindow: String { t("New window", "Новое окно") }
    static var terminalTab: String { t("Tab (AppleScript)", "Таб (AppleScript)") }
    static var terminalCustom: String { t("Custom command", "Своя команда") }
    static var terminalCustomCommandLabel: String {
        t("Launch command (shared)", "Команда запуска (общая)")
    }
    static var terminalCustomCommandHint: String {
        t("{script} is replaced with the path to the generated script — already quoted, so don’t add quotes around it. Give the terminal by full path unless you know it is on the PATH of a login shell. Examples: /opt/homebrew/bin/wezterm start -- {script} · open -a iTerm {script} · kitty {script}",
          "{script} заменяется на путь к сгенерированному скрипту — уже в кавычках, свои кавычки добавлять не нужно. Указывайте терминал полным путём, если не уверены, что он есть в PATH логин-шелла. Примеры: /opt/homebrew/bin/wezterm start -- {script} · open -a iTerm {script} · kitty {script}")
    }
    static var keepTerminalOpenToggle: String {
        t("Stay in the shell after the command finishes", "Оставаться в шелле после завершения команды")
    }
    static var keepTerminalOpenHint: String {
        t("The tab becomes an ordinary shell in the same directory instead of closing — for re-running the command by hand or looking around afterwards.",
          "Таб превращается в обычный шелл в той же папке вместо закрытия — чтобы перезапустить команду руками или осмотреться после неё.")
    }

    static var envSection: String { t("Environment variables", "Переменные окружения") }
    static var envKeyPlaceholder: String { t("KEY", "КЛЮЧ") }
    static var envValuePlaceholder: String { t("value", "значение") }
    static var addEnvVar: String { t("Add variable", "Добавить переменную") }

    static var freeMemorySection: String { t("Free memory before launch", "Освободить память перед запуском") }
    static var noRunningApps: String { t("No running apps", "Нет запущенных приложений") }
    static var notRunning: String { t("(not running)", "(не запущено)") }
    static var refreshAppList: String { t("Refresh app list", "Обновить список приложений") }

    static var delete: String { t("Delete", "Удалить") }
    static var save: String { t("Save", "Сохранить") }
    static var saveHelp: String { t("Save changes (⌘S)", "Сохранить изменения (⌘S)") }
    static var deleteCommandHelp: String { t("Delete command — asks for confirmation", "Удалить команду — спросит подтверждение") }
    static func deleteCommandTitle(_ name: String) -> String {
        t("Delete command “\(name)”?", "Удалить команду «\(name)»?")
    }
    static var deleteCommandMessage: String {
        t("The command disappears from the config and from all chains. This cannot be undone.",
          "Команда исчезнет из конфига и из всех цепочек. Действие необратимо.")
    }

    // MARK: - Chain editor

    static var chainSection: String { t("Chain", "Цепочка") }
    static var stopOnErrorToggle: String { t("Stop on error", "Останавливать при ошибке") }
    static var chainInOneTabToggle: String {
        t("Whole chain in one terminal tab (Ghostty)", "Вся цепочка в одном табе терминала (Ghostty)")
    }
    static var stepsSection: String {
        t("Steps (in order, drag to reorder)", "Шаги (по порядку, перетаскивайте для смены порядка)")
    }
    static var noSteps: String { t("No steps — add commands below", "Шагов нет — добавьте команды ниже") }
    static var deletedCommand: String { t("(deleted command)", "(удалённая команда)") }
    static var removeStep: String { t("Remove step", "Убрать шаг") }
    static var addStep: String { t("Add step", "Добавить шаг") }
    static var deleteChainHelp: String { t("Delete chain — asks for confirmation", "Удалить цепочку — спросит подтверждение") }
    static func deleteChainTitle(_ name: String) -> String {
        t("Delete chain “\(name)”?", "Удалить цепочку «\(name)»?")
    }
    static var deleteChainMessage: String {
        t("The step commands stay; only the chain is removed. This cannot be undone.",
          "Команды-шаги останутся, исчезнет только цепочка. Действие необратимо.")
    }

    // MARK: - Log view

    static var runningInGhostty: String { t("Running in Ghostty", "Выполняется в Ghostty") }
    static var ghosttyLogsNote: String {
        t("This command’s output goes to a separate Ghostty tab. No logs here.",
          "Вывод этой команды — в отдельном табе Ghostty. Здесь логов нет.")
    }
    static var logEmpty: String { t("Log is empty", "Лог пуст") }
    static var clear: String { t("Clear", "Очистить") }

    // MARK: - Header metrics: what each figure means (popover tooltips + Settings reference)

    static var metricsHelpTitle: String { t("What the metrics mean", "Что значат метрики") }
    static func metricHelp(_ metric: HeaderMetric) -> String {
        switch metric {
        case .memory:
            return t("RAM of this Mac: used / total. macOS compresses and swaps on its own, so 80–90% is normal — look at Pressure for whether it is actually short.",
                     "RAM этого Mac: занято / всего. macOS сама сжимает и свопит, поэтому 80–90 % — норма; действительно ли тесно, показывает «Давление».")
        case .swap:
            return t("How much macOS has moved out to disk. It sits there for days and is harmless by itself; growing before your eyes — see Swap rate.",
                     "Сколько macOS вынесла на диск. Лежит там днями и само по себе не страшно; растёт на глазах — смотрите Swap-rate.")
        case .cluster:
            return t("colima list + minikube status. Healthy — the VM runs and the node is Running; Degraded — the VM is up but minikube is not fully Running; Down — colima is stopped.",
                     "colima list + minikube status. В норме — VM запущена и нода Running; Деградация — VM есть, minikube не полностью Running; Не работает — colima остановлена.")
        case .vmEngine:
            return t("Memory really used inside the colima VM (MemTotal − MemAvailable) against its limit; Linux page cache is not counted. Above 90% during a run — a notification.",
                     "Память, реально занятая внутри VM colima (MemTotal − MemAvailable), против её лимита; page cache Linux не считается. Выше 90 % во время прогона — уведомление.")
        case .vmMinikube:
            return t("Non-reclaimable (anon) memory of the minikube node against its cgroup limit (minikube --memory) — this is where the OOM killer takes rustc. Sampled every second during a build, every 15 s while the popover is open; “rustc N” — compilers running.",
                     "Невыгружаемая память (anon) ноды minikube против её cgroup-лимита (minikube --memory) — именно здесь OOM-киллер убивает rustc. Во время сборки — раз в секунду, при открытом попапе — раз в 15 с; «rustc N» — сколько компиляторов работает.")
        case .pressure:
            return t("The macOS kernel's verdict on this Mac's memory. Normal; Warning — actively compressing and swapping, things stutter; Critical — about to kill processes. The usual culprit is the colima hypervisor holding stale VM page cache — Cleanup → Restart colima returns it.",
                     "Вердикт ядра macOS о памяти этого Mac. Норма; Тревога — активно сжимает и свопит, всё подтормаживает; Критично — вот-вот начнёт убивать процессы. Обычный виновник — гипервизор colima с залежавшимся page cache VM; Очистка → «Перезапустить colima» возвращает память.")
        case .diskVM:
            return t("How full /var/lib/docker inside the colima VM is: images, volumes, build cache and everything inside minikube. minikube's kubelet never cleans it; from 85% a hint appears. Cleanup is the trash icon below.",
                     "Заполненность /var/lib/docker внутри VM colima: образы, volumes, build cache и всё, что внутри minikube. kubelet minikube его не чистит; от 85 % появляется подсказка. Очистка — корзина внизу.")
        case .swapRate:
            return t("Swap traffic right now (↑ out to disk, ↓ back in). Shown only while it is actually thrashing (≥ 0.1 MB/s) — tells “full but stable” from “slow right now”.",
                     "Обмен со свопом прямо сейчас (↑ на диск, ↓ обратно). Показывается только при реальном трэшинге (≥ 0.1 МБ/с) — отличает «полно, но стабильно» от «тормозит сейчас».")
        case .cpuLoad:
            return t("1-minute load average; coloured relative to this Mac's core count (1.0 per core = every core busy).",
                     "Load average за минуту; цвет — относительно числа ядер Mac (1.0 на ядро = все ядра заняты).")
        case .battery:
            return t("Charge and macOS' time-left estimate. On battery, the list below shows which processes used the most energy since the unplug (Apple Silicon per-process energy counters). Root processes such as WindowServer are not visible; builds inside colima count towards “VM colima”; very short processes between the once-a-minute samples may be missed.",
                     "Заряд и оценка оставшегося времени от macOS. От батареи список ниже показывает, какие процессы потратили больше всего энергии с момента отключения от сети (счётчики энергии процессов Apple Silicon). Процессы root вроде WindowServer не видны; сборки внутри colima учитываются в «VM colima»; очень короткие процессы между ежеминутными замерами могут не попасть.")
        }
    }

    // MARK: - Battery

    static var battery: String { t("Battery", "Батарея") }
    static var moreMetrics: String { t("More", "Ещё") }
    static var batteryCharging: String { t("charging", "заряжается") }
    static var batteryOnAC: String { t("on AC", "от сети") }
    static func batteryTimeLeft(hours: Int, minutes: Int) -> String {
        hours > 0 ? t("\(hours) h \(minutes) min", "\(hours) ч \(minutes) мин") : t("\(minutes) min", "\(minutes) мин")
    }
    static func energySince(_ time: String) -> String {
        t("On battery since \(time)", "Расход от батареи с \(time)")
    }
    static func energySinceObserved(_ time: String) -> String {
        t("Since \(time) (watching started already on battery)", "С \(time) (наблюдение началось уже от батареи)")
    }
    static func energyLastDischarge(_ from: String, _ to: String) -> String {
        t("Last discharge \(from)–\(to)", "Последняя разрядка \(from)–\(to)")
    }
    static var energyNoData: String { t("No data yet", "Пока нет данных") }
    static func watts(_ value: Double) -> String {
        t(String(format: "%.1f W", value), String(format: "%.1f Вт", value))
    }
    static var batteryMonitoringToggle: String {
        t("Battery: charge and top energy consumers on battery",
          "Батарея: заряд и кто больше всего тратит энергию от батареи")
    }

    // MARK: - Cleanup (VM disk & memory)

    static var cleanup: String { t("Cleanup", "Очистка") }
    static var cleanupIntro: String {
        t("Where the Mac disk goes and what can be freed, then each container engine installed here. Named volumes (databases, module caches), running containers and unknown folders are never touched.",
          "Куда уходит диск Mac и что можно освободить, ниже — каждый установленный движок контейнеров. Именованные volumes (базы, кэши модулей), работающие контейнеры и неизвестные папки не трогаются.")
    }
    /// How a docker host is named in the UI.
    static func dockerHostLabel(_ host: DockerHost) -> String {
        switch host {
        case .colima: return "colima"
        case .dockerDesktop: return "Docker Desktop"
        case .minikube: return "minikube"
        }
    }
    /// `driver`: minikube's own driver name; `engine`: the engine whose disk holds its node.
    static func dockerHostTitle(_ host: DockerHost, minikubeDriver driver: String? = nil, minikubeEngine engine: DockerHost? = nil) -> String {
        switch host {
        case .colima: return t("Colima — docker in the VM", "Colima — docker в VM")
        case .dockerDesktop: return t("Docker Desktop — docker in the VM", "Docker Desktop — docker в VM")
        case .minikube:
            let base = t("Minikube — inside the cluster node", "Minikube — внутри ноды кластера")
            switch (driver, engine) {
            case let (driver?, engine?):
                return base + t(" · \(driver) driver, on \(dockerHostLabel(engine))", " · драйвер \(driver), в \(dockerHostLabel(engine))")
            case let (driver?, nil): return base + t(" · \(driver) driver", " · драйвер \(driver)")
            case let (nil, engine?): return base + t(" · on \(dockerHostLabel(engine))", " · в \(dockerHostLabel(engine))")
            case (nil, nil): return base
            }
        }
    }
    static var engineNotRunning: String { t("Not running", "Не запущен") }
    static var vmDiskFileLabel: String { t("VM disk file on the Mac", "Файл диска VM на Mac") }
    static var vmDiskFileNote: String {
        t("What the VM's disk takes on the Mac. Freeing space inside the VM does not shrink this file.",
          "Сколько диск VM занимает на Mac. Освобождение места внутри VM этот файл не уменьшает.")
    }
    static var dockerRawUnavailable: String {
        t("size unavailable — Docker.raw sits in other apps' data, which DevDeck does not open without permission",
          "размер недоступен — Docker.raw лежит в данных других приложений, куда DevDeck не заходит без разрешения")
    }
    static var dockerHostUnavailable: String { t("Not running or unreachable", "Не запущен или недоступен") }
    static var usageImages: String { t("Images", "Образы") }
    static var usageContainers: String { t("Containers", "Контейнеры") }
    static var usageVolumes: String { t("Volumes", "Volumes") }
    static var usageBuildCache: String { t("Build cache", "Build cache") }
    /// Occupancy only. What a button will free is docker's answer to a different question, so it
    /// is shown on the button itself — side by side the two numbers only ever looked contradictory.
    static func usageRow(_ size: String, active: Int, total: Int) -> String {
        t("\(size) · \(active) of \(total) in use",
          "\(size) · в работе \(active) из \(total)")
    }
    static func usageAbandonedVolumes(_ size: String) -> String {
        t("and \(size) is anonymous volumes stopped containers still hold",
          "и \(size) — анонимные volumes, которые держат остановленные контейнеры")
    }
    static func usageNestedVolume(_ size: String) -> String {
        t("of which \(size) is the minikube node's own disk — broken down below",
          "из них \(size) — диск ноды minikube, он разобран ниже")
    }
    /// Only minikube has one: its whole docker lives inside a single volume its engine already counted.
    static func dockerHostNote(_ host: DockerHost, minikubeEngine engine: DockerHost?) -> String? {
        switch host {
        case .colima, .dockerDesktop: return nil
        case .minikube:
            guard let engine else { return nil }
            let name = dockerHostLabel(engine)
            return t("All of it sits inside that one minikube volume on the \(name) disk — freeing anything here frees the \(name) disk too.",
                     "Всё это лежит внутри того самого тома minikube на диске \(name) — освобождая здесь, вы освобождаете и диск \(name).")
        }
    }
    static func cleanupFrees(_ size: String) -> String {
        t("Frees ≈ \(size)", "Освободит ≈ \(size)")
    }
    /// Shown under the disk bar once it crosses the same line that turns the popover cell red.
    static var cleanupDiskPressureNote: String {
        t("At this level BuildKit starts pruning its cache in the middle of a build, which is what makes builds crawl; minikube's kubelet reacts to nothing at all — image GC and eviction are disabled in it. Free something up before the next build.",
          "На этом уровне BuildKit начинает чистить кэш прямо посреди сборки — именно от этого сборки становятся очень долгими; kubelet minikube не реагирует вообще, GC образов и eviction у него отключены. Освободите место до следующей сборки.")
    }
    static func cleanupActionTitle(_ action: CleanupAction) -> String {
        switch action {
        case .deadContainers: return t("Dead containers + their volumes", "Мёртвые контейнеры и их volumes")
        case .buildCache: return t("Build cache", "Build cache")
        case .unusedImages: return t("Unused images", "Неиспользуемые образы")
        }
    }
    static func cleanupConfirmTitle(_ action: CleanupAction, _ host: DockerHost) -> String {
        let name = dockerHostLabel(host)
        return t("Free “\(cleanupActionTitle(action))” in \(name)?",
                 "Освободить «\(cleanupActionTitle(action))» в \(name)?")
    }
    static func cleanupConfirmMessage(_ action: CleanupAction) -> String {
        switch action {
        case .deadContainers:
            return t("Removes stopped containers and the anonymous volumes nobody references any more (testcontainers leftovers). Named volumes stay.",
                     "Удалит остановленные контейнеры и анонимные volumes, на которые больше никто не ссылается (остатки testcontainers). Именованные volumes останутся.")
        case .buildCache:
            return t("Removes the whole BuildKit cache. Nothing breaks; the next build is a cold one. The disk frees up less than the cache's size — the layers it shares with images stay behind them.",
                     "Удалит весь кэш BuildKit. Ничего не сломается, но следующая сборка будет холодной. Диска освободится меньше, чем размер кэша: слои, общие с образами, останутся за ними.")
        case .unusedImages:
            return t("Removes every image no container uses right now — including locally built ones that a pod with imagePullPolicy: Never will need on its next restart. Pull or rebuild them afterwards.",
                     "Удалит все образы, которые сейчас не использует ни один контейнер — включая собранные локально, которые под с imagePullPolicy: Never потребует при следующем рестарте. Потом их придётся скачать или собрать заново.")
        }
    }
    static var cleanupConfirmButton: String { t("Free up", "Освободить") }
    static var cleanupRefresh: String { t("Refresh", "Обновить") }
    static var cleanupMemorySection: String { t("VM memory", "Память VM") }
    static var cleanupMemoryNote: String {
        t("The hypervisor keeps every page the guest ever touched — mostly Linux page cache — so its footprint on the Mac only grows until colima restarts. Inside the VM the figure above is what matters; restart only when the Mac itself is under pressure.",
          "Гипервизор держит все страницы, которых гость хоть раз коснулся, — в основном это page cache Linux, — поэтому его след на Mac только растёт до перезапуска colima. Внутри VM важна цифра выше; перезапускайте, только если давит сам Mac.")
    }
    static func restartEngine(_ name: String) -> String { t("Restart \(name)", "Перезапустить \(name)") }
    static func restartEngineConfirmTitle(_ name: String) -> String { t("Restart \(name)?", "Перезапустить \(name)?") }
    static var restartEngineConfirmMessage: String {
        t("Every container stops — the minikube node, port-forwards and running builds included. minikube is started again afterwards; the whole thing takes a minute or two.",
          "Остановятся все контейнеры — включая ноду minikube, port-forward’ы и идущие сборки. Потом minikube запустится заново; всё вместе занимает минуту-две.")
    }
    static var restartEngineConfirmButton: String { t("Restart", "Перезапустить") }
    static var cleanupLastRun: String { t("Last action", "Последнее действие") }
    static var cleanupHelp: String { t("Cleanup: VM disk & memory", "Очистка: диск и память VM") }
    static var cleanupDiskHint: String { t("VM disk is almost full — free up space…", "Диск VM почти заполнен — освободить…") }
    static func cleanupCommandName(_ action: CleanupAction, _ host: DockerHost) -> String {
        let name = dockerHostLabel(host)
        return t("Cleanup: \(cleanupActionTitle(action).lowercased()) (\(name))",
                 "Очистка: \(cleanupActionTitle(action).lowercased()) (\(name))")
    }

    /// What each button costs afterwards, shown under it — the same action means different things
    /// on the two daemons, so the text is per host.
    static func cleanupEffect(_ action: CleanupAction, _ host: DockerHost) -> String {
        let name = dockerHostLabel(host)
        switch (action, host) {
        case (.deadContainers, .colima), (.deadContainers, .dockerDesktop):
            return t("A removed container can't be started again with docker start, and its logs are gone. Running containers and named volumes stay.",
                     "Удалённый контейнер уже не запустить через docker start, его логи пропадут. Работающие контейнеры и именованные volumes останутся.")
        case (.deadContainers, .minikube):
            return t("The logs of pods' previous runs (kubectl logs --previous) and of finished Jobs are gone. Running pods are not affected.",
                     "Пропадут логи прошлых запусков подов (kubectl logs --previous) и завершившихся Job. Работающие поды не затрагиваются.")
        case (.buildCache, .colima), (.buildCache, .dockerDesktop):
            return t("The next docker build in \(name) starts cold. Builds inside minikube are not affected.",
                     "Следующий docker build в \(name) пойдёт без кэша. На сборки внутри minikube не влияет.")
        case (.buildCache, .minikube):
            return t("The next image build in minikube (docker-env) starts from scratch and takes much longer. Pods are not affected.",
                     "Следующая сборка образов в minikube (через docker-env) пойдёт с нуля и займёт заметно дольше. Поды не затрагиваются.")
        case (.unusedImages, .colima), (.unusedImages, .dockerDesktop):
            return t("Images are pulled again on next use — e.g. postgres on the next testcontainers run. Locally built ones have to be rebuilt.",
                     "Образы скачаются заново при следующем запуске — например, postgres при следующем прогоне testcontainers. Собранные локально придётся пересобрать.")
        case (.unusedImages, .minikube):
            return t("A pod with imagePullPolicy: Never won't come back after a restart until its image is rebuilt; others are pulled again.",
                     "Под с imagePullPolicy: Never не поднимется после рестарта, пока его образ не соберут заново; остальные образы скачаются сами.")
        }
    }

    // Test containers left running

    static var usageTestContainers: String { t("Test runs", "Тесты") }
    static func usageTestContainersRow(running: Int, abandoned: Int, size: String) -> String {
        t("\(running) containers running · \(abandoned) for over an hour · \(size) in their volumes",
          "контейнеров запущено: \(running) · дольше часа: \(abandoned) · \(size) в их volumes")
    }
    static func testContainersGroup(image: String, count: Int, youngest: String, oldest: String) -> String {
        let times = count > 1 ? "×\(count)" : ""
        let ages = youngest == oldest ? oldest : t("\(youngest) to \(oldest)", "от \(youngest) до \(oldest)")
        return "\(image) \(times) — \(ages)".replacingOccurrences(of: "  ", with: " ")
    }
    /// "12 min" / "5 h" / "3 d" — how long a container has been running.
    static func age(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        if minutes < 60 { return t("\(minutes) min", "\(minutes) мин") }
        let hours = minutes / 60
        if hours < 48 { return t("\(hours) h", "\(hours) ч") }
        return t("\(hours / 24) d", "\(hours / 24) дн")
    }
    static var testContainersAction: String { t("Abandoned test containers", "Брошенные тестовые контейнеры") }
    static var testContainersEffect: String {
        t("Only containers testcontainers labelled and running for over an hour — a younger one may be a run in progress. Your own long-lived containers are never touched.",
          "Только контейнеры с меткой testcontainers, которые работают дольше часа: более молодой может быть идущим прогоном. Ваши долгоживущие контейнеры не трогаются.")
    }
    static func testContainersConfirmTitle(_ host: DockerHost, count: Int) -> String {
        let name = dockerHostLabel(host)
        return t("Remove \(count) abandoned test containers in \(name)?",
                 "Удалить брошенные тестовые контейнеры (\(count)) в \(name)?")
    }
    static var testContainersConfirmMessage: String {
        t("Stops and removes the test containers running for over an hour, with their anonymous volumes — the databases of test runs that ended without cleaning up. Named volumes stay.",
          "Остановит и удалит тестовые контейнеры, которые работают дольше часа, вместе с их анонимными volumes — базами прогонов, которые завершились, не убрав за собой. Именованные volumes останутся.")
    }
    static func testContainersCommandName(_ host: DockerHost) -> String {
        let name = dockerHostLabel(host)
        return t("Cleanup: abandoned test containers (\(name))",
                 "Очистка: брошенные тестовые контейнеры (\(name))")
    }

    // What docker does not account for

    static func usageOvercounted(_ size: String) -> String {
        t("The rows add up to \(size) more than the disk: docker lists the layers images share with the build cache in both rows.",
          "Строки в сумме на \(size) больше диска: слои, общие у образов и build cache, docker показывает в обеих строках.")
    }

    static var usageUnaccounted: String { t("Other", "Прочее") }
    static func usageUnaccountedRow(_ size: String, _ host: DockerHost) -> String {
        switch host {
        case .colima, .dockerDesktop:
            return t("\(size) · not in docker's figures: container logs, service data",
                     "\(size) · не учтено docker: логи контейнеров, служебные данные")
        case .minikube:
            return t("\(size) · outside docker, in the same volume: PVC data, etcd, container logs",
                     "\(size) · вне docker, в том же томе: данные PVC, etcd, логи контейнеров")
        }
    }

    // MARK: - Settings

    static var memoryMonitoringSection: String { t("Memory monitoring", "Мониторинг памяти") }
    static func vmMonitoringToggle(engineName: String?) -> String {
        let name = engineName ?? "VM"
        return t("Show VM memory (\(name)) and per-run peak", "Показывать память VM (\(name)) и пик за прогон")
    }
    static var containerEnginePicker: String { t("Container engine", "Движок контейнеров") }
    static func containerEngineOption(_ preference: EnginePreference) -> String {
        switch preference {
        case .auto: return t("Detect automatically", "Определять автоматически")
        case .colima: return "colima"
        case .dockerDesktop: return "Docker Desktop"
        }
    }
    static var minikubeMonitoringToggle: String {
        t("minikube memory from inside the VM (ssh probe) and OOM detection",
          "Память minikube изнутри VM (ssh-зонд) и OOM-детект")
    }
    static var languageSection: String { t("Language", "Язык") }
    static var appearanceSection: String { t("Appearance", "Внешний вид") }
    static var appearancePicker: String { t("Theme", "Тема") }
    static var appearanceSystem: String { t("System", "Системный") }
    static var appearanceLight: String { t("Light", "Светлый") }
    static var appearanceDark: String { t("Dark", "Тёмный") }
    static var updatesSection: String { t("Updates", "Обновления") }
    static var autoUpdateToggle: String {
        t("Automatically download and install updates", "Автоматически загружать и устанавливать обновления")
    }
    static var upToDate: String { t("DevDeck is up to date", "DevDeck обновлён") }
    static var checkForUpdates: String { t("Check now", "Проверить") }
    static func updateAvailableRow(_ current: String, _ latest: String, behind: Int) -> String {
        t("Update available: \(current) → \(latest) (\(behind) behind)",
          "Доступно обновление: \(current) → \(latest) (отстаёте на \(behind))")
    }
    static func updateAvailableHelp(_ latest: String) -> String {
        t("Update available: \(latest). Click to install.", "Доступно обновление: \(latest). Нажмите, чтобы установить.")
    }
    static var startupSection: String { t("Startup", "Запуск") }
    static var launchAtLoginToggle: String { t("Launch at login", "Запускать при входе") }
    static var globalHotkeyToggle: String { t("Open the panel with ⌃⌥D", "Открывать панель сочетанием ⌃⌥D") }
    static var languagePicker: String { t("Interface language", "Язык интерфейса") }

    // MARK: - Notifications

    static var notifDaemonStarted: String { t("Daemon started", "Демон запущен") }
    static var notifDaemonAdopted: String { t("Adopted daemon from previous session", "Перехвачен демон из прошлой сессии") }
    static var notifDaemonStopped: String { t("Daemon stopped", "Демон остановился") }
    static var notifDaemonFailedToStart: String { t("Daemon failed to start", "Демон не запустился") }
    static var notifCommandFailed: String { t("Command error", "Ошибка команды") }
    static var notifWatchdogGaveUp: String {
        t("Daemon keeps dying — auto-restart stopped", "Демон продолжает падать — авторестарт остановлен")
    }
    static func portStillOccupied(_ port: Int, _ name: String, _ pid: Int32) -> String {
        t("Port \(port) could not be freed: \(name) (PID \(pid)) is still listening",
          "Порт \(port) освободить не удалось: \(name) (PID \(pid)) всё ещё слушает")
    }

    // MARK: - Watchdog & port conflicts

    static var localPort: String { t("Local port", "Локальный порт") }
    static var portAutoDetectedHint: String {
        t("Enables the occupied-port check: if another process holds this port, DevDeck offers to kill it and start the daemon. For a port-forward enter the LOCAL port — the left one in the pair (30090:8080 → 30090), i.e. the port you open in the browser. Auto-filled when the command is edited.",
          "Нужен для проверки «порт занят»: если порт держит другой процесс, DevDeck предложит убить его и запустить демона. Для port-forward вводите ЛОКАЛЬНЫЙ порт — левый в паре (30090:8080 → 30090), то есть тот, что открываете в браузере. Подставляется автоматически при правке команды.")
    }
    static var watchdogToggle: String {
        t("Auto-restart if it dies (watchdog)", "Автоперезапуск при падении (watchdog)")
    }
    static var watchdogEnableHelp: String { t("Enable auto-restart (watchdog)", "Включить автоперезапуск (watchdog)") }
    static var watchdogDisableHelp: String { t("Disable auto-restart", "Выключить автоперезапуск") }
    static func watchdogRestartingHelp(_ attempt: Int) -> String {
        t("Restarting (attempt \(attempt))…", "Перезапуск (попытка \(attempt))…")
    }
    static var watchdogPausedHelp: String {
        t("Port is occupied — waiting for your decision", "Порт занят — ждёт вашего решения")
    }
    static var watchdogGaveUpHelp: String {
        t("Auto-restart gave up — the daemon keeps dying", "Автоперезапуск сдался — демон продолжает падать")
    }
    static var killAndStart: String { t("Kill & start", "Убить и запустить") }
    static func portOccupied(_ port: Int, _ name: String, _ pid: Int32) -> String {
        t("Port \(port) is occupied by \(name) (PID \(pid))", "Порт \(port) занят: \(name) (PID \(pid))")
    }
    static func notifNameCode(_ name: String, _ code: Int32) -> String {
        t("\(name) — code \(code)", "\(name) — код \(code)")
    }
    static func notifMemoryHigh(_ target: String) -> String {
        t("\(target) memory is running low", "\(target): память на исходе")
    }
    static var notifDiskFull: String {
        t("colima VM disk almost full", "Диск colima VM почти заполнен")
    }
    static var diskPruneAdvice: String {
        t("builds will slow down — run docker prune", "сборки замедлятся — рекомендуется docker prune")
    }

    // MARK: - Process manager (user-visible log lines)

    static var sudoDaemonUnsupported: String {
        t("sudo daemon is not supported: no managed stream/process",
          "sudo-демон не поддерживается: нет управляемого потока/процесса")
    }
    static func freeingMemoryClosing(_ apps: String) -> String {
        t("Freeing memory: quitting \(apps)…", "Освобождаю память: закрываю \(apps)…")
    }
    static func didNotClose(_ apps: String) -> String {
        t("Did not close (possibly unsaved): \(apps)", "Не закрылись (возможно несохранённое): \(apps)")
    }
    static func relaunchingApps(_ apps: String) -> String {
        t("Relaunching: \(apps)", "Возвращаю: \(apps)")
    }

    // MARK: - Config decode errors (shown in the popover banner)

    static var configChangesNotSaved: String {
        t("Changes are not saved until config.json is fixed.", "Изменения не сохраняются, пока config.json не исправлен.")
    }
    static func brokenJSON(_ detail: String) -> String {
        t("Broken JSON: \(detail)", "Битый JSON: \(detail)")
    }
    static func missingField(_ field: String, _ at: String) -> String {
        t("Missing required field “\(field)”\(at)", "Отсутствует обязательное поле «\(field)»\(at)")
    }
    static var atFileRoot: String { t("at the file root", "в корне файла") }
    static func atPath(_ path: String) -> String { t("at “\(path)”", "в «\(path)»") }
    static func wrongType(_ location: String, _ detail: String) -> String {
        t("Wrong type \(location): \(detail)", "Неверный тип \(location): \(detail)")
    }

    // MARK: - Terminal runner (user-visible)

    static var ghosttyNotFound: String {
        t("Ghostty not found (/Applications/Ghostty.app)", "Ghostty не найден (/Applications/Ghostty.app)")
    }
    static func terminalTabFailed(_ detail: String) -> String {
        t("Could not open a tab (does Ghostty need “Automation” access?): \(detail)",
          "Не удалось открыть таб (нужна «Автоматизация» для Ghostty?): \(detail)")
    }
    static func terminalLaunchFailed(_ detail: String) -> String {
        t("Could not launch in terminal: \(detail)", "Не удалось запустить в терминале: \(detail)")
    }
    static var terminalCustomCommandInvalid: String {
        t("The custom terminal command is empty or has no {script} placeholder — DevDeck wouldn’t know where to put the script.",
          "Своя команда терминала пуста или не содержит {script} — DevDeck негде подставить скрипт.")
    }
    static var terminalDidNotStart: String {
        t("Command did not start in the terminal — Ghostty did not open or Accessibility access for tabs is missing.",
          "Команда не стартовала в терминале — Ghostty не открылся или нет доступа «Универсальный доступ» для табов.")
    }
    /// The `.custom` twin of the above: that launch is not waited on, so this timeout is its only
    /// failure channel — the message must point at the command the user typed, not at Ghostty.
    static var terminalCustomDidNotStart: String {
        t("Command did not start in the terminal — the launch command probably failed: check the terminal’s path and that it keeps {script} running.",
          "Команда не стартовала в терминале — скорее всего не сработала команда запуска: проверьте путь к терминалу и что он действительно запускает {script}.")
    }
    /// Footer line printed inside the Ghostty tab when a command finishes.
    static func terminalDoneFooter(_ codeVar: String) -> String {
        t("[DevDeck] finished (code \(codeVar)). Press Enter to close.",
          "[DevDeck] завершено (код \(codeVar)). Enter — закрыть.")
    }
    /// Footer for a tab that stays open — the command is done, the shell is yours.
    static func terminalStaysOpenFooter(_ codeVar: String) -> String {
        t("[DevDeck] finished (code \(codeVar)). The shell is yours.",
          "[DevDeck] завершено (код \(codeVar)). Шелл в вашем распоряжении.")
    }

    // MARK: - Chain script (user-visible)

    static var noCommandMarker: String { t("✗ no command", "✗ нет команды") }

    // MARK: - Host memory monitoring (Tier 1)

    static var hostMonitoringToggle: String {
        t("Host memory: pressure, swap rate, build peak, OOM detection",
          "Память хоста: давление, swap-rate, пик сборки, OOM-детект")
    }
    static var pressure: String { t("Pressure", "Давление") }
    /// The pressure level as a standalone value word (shown right-aligned, colored by level).
    static func pressureValue(_ level: MemoryPressureLevel) -> String {
        switch level {
        case .normal: return t("Normal", "Норма")
        case .warning: return t("Warning", "Тревога")
        case .critical: return t("Critical", "Критично")
        }
    }
    static var swapRate: String { t("Swap rate", "Swap-rate") }
    static var cpuLoad: String { t("CPU load (1 min)", "Нагрузка CPU (1 мин)") }
    static var diskVM: String { t("VM disk", "Диск VM") }
    static func clusterHealthToggle(engineName: String?) -> String {
        let name = engineName ?? "VM"
        return t("Cluster health (\(name) + minikube status in the deck)",
                 "Здоровье кластера (статус \(name) + minikube в деке)")
    }
    static var cluster: String { t("Cluster", "Кластер") }
    static func clusterHealthValue(_ level: ClusterHealthLevel) -> String {
        switch level {
        case .healthy: return t("Healthy", "В норме")
        case .degraded: return t("Degraded", "Деградация")
        case .down: return t("Down", "Не работает")
        case .unknown: return t("Unknown", "Неизвестно")
        }
    }
    static func jobsAdvice(_ effective: Int, _ advised: Int) -> String {
        t("Build uses \(effective) jobs; safe for this RAM limit: \(advised)",
          "Сборка: \(effective) задач; безопасно для лимита RAM: \(advised)")
    }

    // MARK: - Proxy manager

    static var proxy: String { t("Proxy", "Прокси") }
    /// Name of the synthetic gost daemon — logs use this instead of the command line,
    /// which keeps the password out of the log.
    static var proxyShareDaemonName: String { t("Proxy (gost)", "Прокси (gost)") }
    static var proxyShareDaemonNameBuiltIn: String { t("Proxy (built-in)", "Прокси (встроенный)") }
    /// Name given to the auto-created ssh tunnel command of a remote proxy.
    static func proxyTunnelCommandName(_ name: String) -> String {
        t("SSH tunnel: \(name)", "SSH-туннель: \(name)")
    }
    static var proxyBridgeDaemonName: String { t("Proxy bridge", "Прокси-мост") }
    static var proxyEngine: String { t("Engine", "Движок") }
    static var proxyEngineBuiltIn: String { t("Built-in", "Встроенный") }
    static var proxyEngineGost: String { t("gost (system)", "gost (системный)") }
    static var proxyEngineHint: String {
        t("Built-in serves HTTP (CONNECT) — enough for every DevDeck client and dp. Pick gost if a peer needs SOCKS.",
          "Встроенный отдаёт HTTP (CONNECT) — этого достаточно всем клиентам DevDeck и dp. gost нужен, только если пиру требуется SOCKS.")
    }
    static var proxyShareSection: String { t("Share this Mac’s proxy", "Раздавать прокси с этого мака") }
    static var proxyShareToggle: String {
        t("Share the proxy on the local network", "Раздавать прокси в локальной сети")
    }
    static var proxyDiscoverySection: String { t("Use a proxy from the network", "Использовать прокси из сети") }
    static var proxyDiscoveryToggle: String {
        t("Look for proxies on the local network", "Искать прокси в локальной сети")
    }
    /// Deliberately says nothing about WHERE the proxy is: the flag serves a LAN peer and a
    /// remote (SSH/VDS) proxy alike, and the old "LAN" wording made the remote kind look
    /// unsupported.
    static var routeThroughProxyToggle: String {
        t("Route through the active proxy", "Пускать через активный прокси")
    }
    static var proxyActive: String { t("Active", "Активный") }
    static var proxyNone: String { t("none", "нет") }
    static var proxyAuthRequired: String { t("Password required", "Требуется пароль") }
    static var proxyExitIP: String { t("Exit IP", "Внешний IP") }
    static var proxyAdvertising: String { t("Announced on the network", "Анонсируется в сети") }
    static var proxyNotAdvertising: String { t("Not announced", "Не анонсируется") }
    static var proxyServiceName: String { t("Name on the network", "Имя в сети") }
    static var proxyUsername: String { t("Username", "Пользователь") }
    static var proxyPassword: String { t("Password", "Пароль") }
    static var proxyAuthToggle: String { t("Require a password", "Требовать пароль") }
    static var proxyPort: String { t("Port", "Порт") }
    static var proxyCheck: String { t("Check", "Проверить") }
    static var proxyChecking: String { t("Checking…", "Проверяем…") }
    static var proxyCheckFailed: String { t("No response through the proxy", "Прокси не отвечает") }
    /// "Check" pressed with nothing usable to probe — the row shows one of these instead of doing
    /// nothing, which used to look like a hang and was actually a dead tunnel or bridge.
    static var proxyCheckUnavailableNoProxy: String { t("No active proxy", "Нет активного прокси") }
    static var proxyCheckUnavailableTunnelDown: String {
        t("SSH tunnel is not running", "SSH-туннель не запущен")
    }
    static var proxyCheckUnavailableBridgeDown: String {
        t("Local bridge is not running", "Локальный мост не запущен")
    }
    static var proxyCheckUnavailableBothDown: String {
        t("Neither the SSH tunnel nor the bridge is running", "Не запущены ни SSH-туннель, ни мост")
    }
    static var proxySearching: String { t("Searching…", "Идёт поиск…") }
    static var proxyNoneFound: String { t("No proxies found yet", "Прокси пока не найдены") }
    static var proxyLastKnownAddress: String {
        t("Last known address — not announced right now",
          "Последний известный адрес — сейчас не анонсируется")
    }
    static var gostNotFound: String {
        t("gost not found (install it: brew install gost)", "gost не найден (установите: brew install gost)")
    }
    static var proxyUnavailable: String {
        t("No active proxy — the command was not started. Pick one under Proxy, or turn the flag off.",
          "Нет активного прокси — команда не запущена. Выберите его в разделе «Прокси» или снимите флаг.")
    }
    static var notifProxyUnavailable: String { t("Proxy unavailable", "Прокси недоступен") }
    static var proxyPortHint: String {
        t("The port gost listens on — announced to the network and checked for conflicts, exactly like a daemon’s port.",
          "Порт, который слушает gost — анонсируется в сеть и проверяется на конфликт, как и у обычного демона.")
    }
    static var proxyIsolatedNetworkHint: String {
        t("Discovery uses Bonjour: it needs both Macs on the same Wi-Fi without client isolation (guest networks usually block it).",
          "Обнаружение работает по Bonjour: нужны оба мака в одной Wi-Fi без изоляции клиентов (в гостевых сетях обычно заблокировано).")
    }
    static var proxyNoActiveHint: String {
        t("No active proxy selected — a command with this flag will fail instead of running unprotected.",
          "Активный прокси не выбран — команда с этим флагом упадёт, а не запустится в обход.")
    }
    static func proxyRoutedVia(_ name: String) -> String {
        t("Traffic goes through “\(name)”", "Трафик пойдёт через «\(name)»")
    }
    static func proxyEndpoint(_ host: String, _ port: Int) -> String { "\(host):\(port)" }

    // MARK: - Proxy: remote (SSH) proxies

    static var proxyRemoteSection: String { t("Remote proxies (SSH)", "Удалённые прокси (SSH)") }
    static var proxyRemoteAdd: String { t("Add remote proxy…", "Добавить удалённый прокси…") }
    static var proxyRemoteVia: String { t("via SSH tunnel", "через SSH-туннель") }
    static var proxyRemoteName: String { t("Name", "Название") }
    static var proxyRemoteDestination: String { t("SSH destination", "SSH-назначение") }
    static var proxyRemoteDestinationHint: String {
        t("A host from ~/.ssh/config, or user@host — nothing but sshd is needed on the VDS. This "
          + "field carries the tunnel command's tail after the generated options (… "
          + "“-o ConnectTimeout=10”), flags included — retyping it drops anything appended past "
          + "the destination.",
          "Хост из ~/.ssh/config или user@host — на VDS не нужно ничего, кроме sshd. Это поле "
          + "содержит «хвост» команды туннеля после сгенерированных опций (… "
          + "«-o ConnectTimeout=10»), включая флаги — при перепечатывании то, что дописано после "
          + "назначения, потеряется.")
    }
    static var proxyRemoteLocalPort: String { t("Local HTTP port", "Локальный HTTP-порт") }
    static var proxyRemoteSocksPort: String { t("Local SOCKS port", "Локальный SOCKS-порт") }
    static var proxyRemoteTunnelCommand: String { t("Tunnel command", "Команда туннеля") }
    static var proxyRemoteTunnelMissing: String {
        t("The linked tunnel command is missing — re-create the proxy.",
          "Привязанная команда туннеля отсутствует — пересоздайте прокси.")
    }
    static var proxyRemoteEdit: String { t("Edit remote proxy…", "Изменить удалённый прокси…") }
    static var proxyRemoteEditHelp: String { t("Edit this remote proxy", "Изменить этот удалённый прокси") }
    static var proxyRemoteDelete: String { t("Delete remote proxy", "Удалить удалённый прокси") }
    static var proxyRemoteDeleteHelp: String { t("Delete this remote proxy", "Удалить этот удалённый прокси") }
    static var proxyRemoteDeleteTunnelToo: String {
        t("Also delete its SSH tunnel command", "Удалить и её команду SSH-туннеля")
    }
    static func proxyRemoteDeleteConfirmTitle(_ name: String) -> String {
        t("Delete “\(name)”?", "Удалить «\(name)»?")
    }
    static var proxyRemoteDeleteConfirmMessage: String {
        t("The tunnel command stays in the deck unless you choose to remove it too.",
          "Команда туннеля останется в деке, если вы не выберете удалить и её.")
    }
    static var proxyRemoteDeleteProxyOnly: String {
        t("Delete Proxy Only", "Удалить только прокси")
    }
    /// Prefill failed: the tunnel command doesn't start with the generated prefix at the proxy's
    /// current SOCKS port, so the destination inside it can't be parsed out reliably.
    static var proxyRemoteTunnelHandEdited: String {
        t("The tunnel command was edited by hand — its destination isn’t shown here to avoid "
          + "overwriting your changes. Edit the command directly instead.",
          "Команда туннеля отредактирована вручную — её назначение здесь не показано, чтобы не "
          + "затереть правки. Отредактируйте команду напрямую.")
    }
    static var proxyRemoteOpenTunnelCommand: String {
        t("Open tunnel command…", "Открыть команду туннеля…")
    }
    static var proxyRemoteSocksPortHandEditedHint: String {
        t("The tunnel command is hand-edited, so this port won’t be written into it — change it "
          + "there too if you change it here.",
          "Команда туннеля отредактирована вручную, поэтому этот порт не будет записан в неё — "
          + "поменяйте его и там, если меняете здесь.")
    }
    static var proxyBrowserButton: String { t("Browser via proxy", "Браузер через прокси") }
    static var proxyBrowserHint: String {
        t("Opens a separate Chrome window that egresses through the active proxy — for logins like Claude Code’s /login.",
          "Открывает отдельное окно Chrome, выходящее через активный прокси — для логинов вроде /login в Claude Code.")
    }
    static var proxyBrowserChromeMissing: String {
        t("Google Chrome not found in /Applications.", "Google Chrome не найден в /Applications.")
    }

    // MARK: - Proxy: connected machines (host side)

    static var proxyConnectedSection: String { t("Connected machines", "Подключённые машины") }
    static var proxyNoConnections: String {
        t("Nobody has connected yet", "Пока никто не подключался")
    }
    static var proxyClientActive: String { t("active", "активна") }
    /// Written as "sessions: N" in both languages — it sidesteps English and Russian number
    /// agreement, so no plural helper is needed anywhere in the catalog.
    static func proxySessions(_ count: Int) -> String {
        t("sessions: \(count)", "сессий: \(count)")
    }
    static func proxyLastSeen(_ minutes: Int) -> String {
        minutes < 1 ? t("just now", "только что") : t("\(minutes) min ago", "\(minutes) мин назад")
    }
    /// Same trick: "connected N", not "N machines".
    static func proxyConnectedCount(_ count: Int) -> String {
        t("connected \(count)", "подключено \(count)")
    }

    static var promptForDirectoryToggle: String {
        t("Ask for a directory on every run", "Спрашивать директорию при каждом запуске")
    }
    static var promptForDirectoryHint: String {
        t("One command for every project: the directory is chosen at launch and never saved. The field above is where the picker opens — and what a chain step or the watchdog shield falls back to, since neither can ask.",
          "Одна команда на все проекты: директория выбирается при запуске и не сохраняется. Поле выше — стартовая папка диалога, и его же используют шаг цепочки и щит watchdog: спросить они не могут.")
    }
    static var chooseRunDirectory: String { t("Run here", "Запустить здесь") }
    static func chooseRunDirectoryMessage(_ name: String) -> String {
        t("Choose the directory to run “\(name)” in", "Выберите директорию для запуска «\(name)»")
    }
    static var proxyTerminalHelperSection: String { t("Terminal helper", "Помощник для терминала") }
    static var proxyTerminalHelperHint: String {
        t("Paste this into ~/.zshrc, then run anything through the active proxy from any directory: dp claude. It reads the file below and refuses if that proxy is not on the current network.",
          "Вставьте это в ~/.zshrc, и запускайте что угодно через активный прокси из любой директории: dp claude. Функция читает файл ниже и откажется работать, если этот прокси не в текущей сети.")
    }
    /// Shown only when the active proxy needs a password: a shell cannot read the Keychain, so the
    /// helper's file has to carry that password in plaintext. The person pasting the snippet has not
    /// read the design document that accepted this trade-off — say it where they will see it.
    static var proxyTerminalHelperPasswordWarning: String {
        t("This proxy needs a password, and a shell cannot read the Keychain — so DevDeck writes that password into the file below in plain text, readable only by you (mode 0600). Deselecting the proxy deletes the file.",
          "Этот прокси требует пароль, а из терминала Keychain не прочитать — поэтому DevDeck записывает пароль в файл ниже в открытом виде, доступный только вам (права 0600). Когда прокси снят с выбора, файл удаляется.")
    }
    static var copy: String { t("Copy", "Копировать") }
    static var copied: String { t("Copied", "Скопировано") }

    static var claudeTabsRestoreFailed: String {
        t("Ghostty refused the request — check Automation permission in System Settings › Privacy & Security.",
          "Ghostty отклонил запрос — проверь разрешение Automation в «Системных настройках › Конфиденциальность».")
    }

    // MARK: - Claude tabs

    /// The `claudeTabs…` prefix on these members is historical: the feature began as Claude-only
    /// and now restores any agent behind `AgentSessionProvider`. The visible name is neutral;
    /// renaming the whole family would be churn for no reader's benefit.
    static var claudeTabsSection: String { t("Agent tabs", "Вкладки агентов") }
    static var claudeTabsRestoreToggle: String {
        t("Restore tabs after a restart", "Восстанавливать вкладки после перезагрузки")
    }
    static var claudeTabsCaptureNow: String { t("Capture now", "Снять снимок") }
    static var claudeTabsRestoreNow: String { t("Restore now", "Восстановить сейчас") }
    static var claudeTabsNoSnapshot: String { t("No snapshot yet", "Снимка пока нет") }
    static func claudeTabsSnapshotState(_ count: Int, _ time: String) -> String {
        t("\(count) tab(s) · \(time)", "вкладок: \(count) · \(time)")
    }
    static var claudeTabsIntro: String {
        t("What DevDeck would reopen in Ghostty after a restart. A tab whose agent session could not be identified still comes back — as a shell in its directory.",
          "Что DevDeck вернёт в Ghostty после перезагрузки. Вкладка, чью сессию агента опознать не удалось, всё равно вернётся — шеллом в своём каталоге.")
    }
    static var claudeTabsRestoreSection: String { t("Restore", "Восстановление") }
    static var claudeTabsOpenSection: String { t("Open tabs", "Открытые вкладки") }
    static var claudeTabsSnapshotTaken: String { t("Snapshot taken", "Снимок снят") }
    /// Display name for a `ClaudeTabEntry.provider` id. Falls back to the raw id for one this
    /// build does not know — a future provider id in an old snapshot must still show something,
    /// not crash the page.
    static func claudeTabsAgentName(_ providerID: String) -> String {
        switch providerID {
        case AgentProviderID.claude: return t("Claude", "Claude")
        case AgentProviderID.opencode: return t("opencode", "opencode")
        default: return providerID
        }
    }
    static var claudeTabsSessionFound: String { t("resumable", "восстановится") }
    static var claudeTabsDirectoryOnly: String { t("directory only", "только каталог") }

    /// Shown only for the explicit "Capture now": on the automatic path a Mac with no terminal
    /// open is the normal state of the world, not something to complain about once a minute.
    static var claudeTabsGhosttyNotRunning: String {
        t("Ghostty is not running — there are no tabs to capture.",
          "Ghostty не запущен — снимать нечего.")
    }
    /// Automation permission not granted is by far the likeliest cause, so the string names where
    /// to fix it; osascript's own words follow, because "-1743" on its own helps nobody.
    static func claudeTabsCaptureFailed(_ detail: String) -> String {
        t("Could not read Ghostty's tabs — check Automation permission in System Settings › Privacy & Security. \(detail)",
          "Не удалось прочитать вкладки Ghostty — проверь разрешение Automation в «Системных настройках › Конфиденциальность». \(detail)")
    }
    static var claudeTabsNothingResolved: String {
        t("None of the open tabs could be tied to an agent session — the previous snapshot was kept.",
          "Ни одну открытую вкладку не удалось связать с сессией агента — прежний снимок сохранён.")
    }
    static var claudeTabsRestoreInProgress: String {
        t("A restore is running — try again once the tabs are back.",
          "Идёт восстановление — попробуй ещё раз, когда вкладки вернутся.")
    }
    static var claudeTabsNothingToRestore: String {
        t("Nothing to restore — no snapshot has been captured yet.",
          "Восстанавливать нечего — снимок ещё не снят.")
    }
    /// Shown before "Capture now" overwrites a snapshot from a boot that has not been restored
    /// yet — that snapshot is the user's only copy of the pre-reboot tabs.
    static var claudeTabsOverwriteConfirmTitle: String {
        t("Replace the saved tabs?", "Заменить сохранённые вкладки?")
    }
    static var claudeTabsOverwriteConfirmMessage: String {
        t("This snapshot is from before the last restart and has not been restored yet. Capturing now replaces it — the previous tabs will be gone for good.",
          "Этот снимок сделан до последней перезагрузки и ещё не был восстановлен. Снимок сейчас заменит его — прежние вкладки будут потеряны безвозвратно.")
    }
    static var claudeTabsOverwriteConfirmButton: String {
        t("Replace", "Заменить")
    }

    /// The action on every row of both the open-tabs list and the history list below it — opening
    /// one entry as a brand-new Ghostty tab. One label for both, since it is the same action.
    static var claudeTabsOpen: String { t("Open", "Открыть") }

    static var claudeTabsHistorySection: String { t("History", "История") }
    static var claudeTabsHistoryIntro: String {
        t("Sessions from the last 7 days, across every project — including ones whose tab you already closed. Open the one you want back.",
          "Сессии за последние 7 дней, во всех проектах — включая те, чью вкладку ты уже закрыл. Открой нужную.")
    }
    static var claudeTabsHistoryRefresh: String { t("Rebuild", "Перестроить") }
    static var claudeTabsHistorySearchPlaceholder: String {
        t("Search by title or directory", "Поиск по названию или каталогу")
    }
    /// Shown once a rebuild has run and found nothing — as opposed to `claudeTabsHistoryBuilding`,
    /// which covers the first build still in flight.
    static var claudeTabsHistoryEmpty: String {
        t("No session history yet — try Rebuild.", "Истории сессий пока нет — нажми «Перестроить».")
    }
    /// A first build can take a few seconds (a cold walk of every Claude transcript) — this is what
    /// keeps the empty list from reading as a bug in that window rather than work in progress.
    static var claudeTabsHistoryBuilding: String {
        t("Building the session history…", "Строим историю сессий…")
    }
    /// Shown under the search field when a query matches nothing — distinct from
    /// `claudeTabsHistoryEmpty`, which means the catalogue itself has nothing in it yet.
    static var claudeTabsHistoryNoMatches: String {
        t("No sessions match your search.", "По запросу ничего не найдено.")
    }

    // MARK: - Tray

    static func trayAccessibility(engineName: String?, running: Bool) -> String {
        guard let engineName else { return "DevDeck" }
        return running
            ? t("DevDeck — \(engineName) is running", "DevDeck — \(engineName) запущена")
            : t("DevDeck — \(engineName) is stopped", "DevDeck — \(engineName) остановлена")
    }

    // MARK: - Duplicate

    static var duplicate: String { t("Duplicate", "Дублировать") }
    /// The word written into a duplicate's name: `deploy` → `deploy (copy)`.
    /// Distinct from `copy` above, which is the clipboard verb.
    static var copyMarker: String { t("copy", "копия") }
    /// Every marker DevDeck can recognize inside an existing name — not just the active language's.
    /// Names live in config.json and outlive a language switch, so a copy made in Russian must
    /// still be recognized as a copy after switching to English.
    static let copyMarkers = ["copy", "копия"]
}
