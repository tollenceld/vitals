import Foundation
import Testing
@testable import Vitals

struct VitalsTests {
    @Test func panelProgressUsesUsagePercentagesWithoutRepeatingBatteryCharge() {
        for kind in [MonitorKind.cpu, .gpu, .memory] {
            let module = MonitorModule(kind: kind, value: 75, summary: "75%", metrics: [], samples: [])
            #expect(module.panelProgressFraction == 0.75)
        }
        let storage = MonitorModule(kind: .storage, value: 75, summary: "75%", metrics: [], samples: [])
        #expect(storage.panelProgressFraction == nil)
        #if DIRECT_DISTRIBUTION
        let fan = MonitorModule(kind: .fan, value: 75, summary: "2000 RPM", metrics: [], samples: [])
        #expect(fan.panelProgressFraction == nil)
        #endif
        let battery = MonitorModule(kind: .battery, value: 88, summary: "88%",
                                    metrics: [MonitorMetric(name: "类型", value: "电池")], samples: [])
        #expect(battery.panelProgressFraction == nil)
        let network = MonitorModule(kind: .network, value: 88, summary: "1 MB/s", metrics: [], samples: [])
        #expect(network.panelProgressFraction == nil)
        let externalPower = MonitorModule(kind: .battery, value: 100, summary: "外接电源",
                                          metrics: [MonitorMetric(name: "类型", value: "外接电源")], samples: [])
        #expect(externalPower.panelProgressFraction == nil)
    }

    @Test func panelProgressRejectsUnavailableAndNonfiniteReadingsAndBoundsValidValues() {
        var module = MonitorModule(kind: .cpu, value: 0, summary: "0%", metrics: [], samples: [])
        for (value, fraction) in [(0.0, 0.0), (-10, 0), (50, 0.5), (100, 1), (140, 1)] {
            module.value = value
            #expect(module.panelProgressFraction == fraction)
        }
        for value in [Double.nan, .infinity, -.infinity] {
            module.value = value
            #expect(module.panelProgressFraction == nil)
        }
        module.value = 50
        module.isAvailable = false
        #expect(module.panelProgressFraction == nil)
    }

    @Test func panelViewportFitsSmallScreensAndVisibleModuleConfigurations() {
        let compact = MonitorConstants.panelHeight(moduleCount: 6, includesDisplayControls: false, availableHeight: 900)
        #expect(compact == 310)
        #expect(MonitorConstants.panelHeight(moduleCount: 7, includesDisplayControls: true, availableHeight: 900) == 394)
        #expect(MonitorConstants.panelHeight(moduleCount: 7, includesDisplayControls: true, availableHeight: 300) == 300)
        #expect(MonitorConstants.panelHeight(moduleCount: 0, includesDisplayControls: false, availableHeight: 900) == 100)
        #expect(MonitorConstants.panelHeight(moduleCount: 0, includesDisplayControls: true, availableHeight: 900) == 100)
        #expect(MonitorConstants.panelHeight(moduleCount: 5, includesDisplayControls: false, availableHeight: 900,
                                             includesBattery: false) == 310)
        #expect(MonitorConstants.panelHeight(moduleCount: 5, includesDisplayControls: false, availableHeight: 900,
                                             includesBattery: true) == 268)
    }

    @Test func expandedPanelUsesContentHeightUntilItReachesTheScreenEdge() {
        #expect(MonitorConstants.boundedPanelHeight(contentHeight: 482.2, availableHeight: 800) == 483)
        #expect(MonitorConstants.boundedPanelHeight(contentHeight: 276, availableHeight: 800) == 276)
        #expect(MonitorConstants.boundedPanelHeight(contentHeight: 1200, availableHeight: 800) == 800)
        #expect(MonitorConstants.boundedPanelHeight(contentHeight: .nan, availableHeight: 800) == 1)
    }

    @Test func historyStartsWithActualMeasurementsInsteadOfPlaceholderZeros() throws {
        let sampler = SystemMonitorSampler()
        let initial = MonitorModule.placeholder(kind: .memory)
        #expect(!initial.isAvailable)
        #expect(initial.samples.isEmpty)
        let first = try sampler.sample(kinds: [.memory], previousModules: [initial]).get().modules
        let measured = try #require(first.first { $0.kind == .memory })
        #expect(measured.samples == [measured.value])
        let second = try sampler.sample(kinds: [.memory], previousModules: first).get().modules
        let next = try #require(second.first { $0.kind == .memory })
        #expect(next.samples == [measured.value, next.value])
    }

    @Test func unavailableSamplerResultDoesNotInventAZeroHistory() {
        let unavailable = placeholderModule(.cpu, summary: "无法读取")
        #expect(!unavailable.isAvailable)
        #expect(unavailable.samples.isEmpty)
    }


    @Test func monitorSeverityCalculation() {
        #expect(MonitorSeverity.calm.title == "正常")
        #expect(MonitorSeverity.warning.title == "接近阈值")
        #expect(MonitorSeverity.critical.title == "需要注意")
    }

    @Test func monitorKindIdentification() {
        #expect(MonitorKind.cpu.title == "CPU")
        #expect(MonitorKind.gpu.title == "GPU")
#if DIRECT_DISTRIBUTION
        #expect(MonitorKind.fan.title == "风扇")
#endif
        #expect(MonitorKind.memory.title == "内存")
    }

    @Test func monitorModuleSeverityForCPU() {
        let module = MonitorModule(
            kind: .cpu,
            value: 90,
            summary: "90%",
            metrics: [],
            samples: []
        )
        #expect(module.severity == .critical)
    }

    @Test func computeLoadCombinesCPUAndGPU() {
        #expect(ComputeLoadModel.combined(cpuValue: 50, gpuValue: 25) == 30)
        #expect(ComputeLoadModel.combined(cpuValue: 140, gpuValue: -20) == 40)
    }

    @Test func computeLoadIncludesMemoryPressure() {
        #expect(ComputeLoadModel.memoryPressureScore(.normal) == 0)
        #expect(ComputeLoadModel.memoryPressureScore(.warning) == 70)
        #expect(ComputeLoadModel.memoryPressureScore(.critical) == 100)
        #expect(ComputeLoadModel.memoryPressureScore(.unknown) == 0)
        #expect(ComputeLoadModel.combined(cpuValue: 50, gpuValue: 25, memoryPressure: .warning) == 44)
        #expect(ComputeLoadModel.combined(cpuValue: 50, gpuValue: 25, memoryPressure: .critical) == 50)
        #expect(ComputeLoadModel.combinedAvailable(cpuValue: 60, gpuValue: nil, memoryPressure: .unknown) == 60)
    }

    @Test func monitorRefreshScheduleTickInterval() {
        let schedule = MonitorRefreshSchedule()
        #expect(schedule.tickInterval == 1.0)
        #expect(schedule.interval(for: .cpu) == 1.0)
        #expect(schedule.interval(for: .network) == 1.0)
        #expect(schedule.interval(for: .battery) == 10.0)
        #expect(schedule.interval(for: .storage) == 30.0)
    }

    @Test func unavailableModuleDoesNotReportWarningSeverity() {
        let module = MonitorModule(
            kind: .battery,
            value: 0,
            summary: "不可用",
            metrics: [],
            samples: [],
            isAvailable: false
        )

        #expect(module.severity == .calm)
    }

    @Test func thermalStateModelMapsOfficialStates() {
        #expect(ThermalStateModel.title(for: .nominal) == "正常")
        #expect(ThermalStateModel.title(for: .critical) == "严重")
        #expect(ThermalStateModel.value(for: .nominal) == 0)
        #expect(ThermalStateModel.value(for: .fair) == 35)
        #expect(ThermalStateModel.value(for: .serious) == 75)
        #expect(ThermalStateModel.value(for: .critical) == 100)
    }

#if DIRECT_DISTRIBUTION
    @Test func fanSamplerKeepsThermalValuesOutOfFanData() {
        let module = FanSampler().sample(previous: nil)

        #expect(!module.metrics.contains { $0.name == "CPU温度" })
        #expect(!module.metrics.contains { $0.name == "GPU温度" })
        #expect(module.metrics.contains { $0.name == "数据来源" })
        #expect(module.summary == "不可用" || module.summary.contains("RPM"))
    }
#endif

    @Test func networkAddressSummaryFormatsAddresses() {
        #expect(networkAddressSummary(["192.168.1.8"]) == "192.168.1.8")
        #expect(networkAddressSummary(["192.168.1.8", "2001:db8::8"]) == "192.168.1.8, 2001:db8::8")
        #expect(networkAddressSummary([]) == "--")
    }

    @Test func codexWeeklyOnlyQuotaSeparatesReserveBucket() throws {
        let json = #"{"rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":16,"windowDurationMins":10080,"resetsAt":1791051859}},"base_model_inference":{"limitId":"base_model_inference","limitName":"gpt-reserve","primary":{"usedPercent":0,"windowDurationMins":10080,"resetsAt":1791347549}}},"rateLimitResetCredits":{"availableCount":4}}"#
        let response = try JSONDecoder().decode(CodexRateLimitsResponse.self, from: Data(json.utf8))
        let snapshot = CodexQuotaSnapshot(response: response)
        #expect(snapshot.menuBarGauges.map(\.remainingPercent) == [nil, 84])
        #expect(snapshot.toolTipText.contains("备用模型额度：一周 剩余 100%"))
        #expect(!snapshot.toolTipText.contains("短期额度 暂无数据"))
        #expect(snapshot.toolTipText.contains("可用重置次数 4"))
        #expect(snapshot.toolTipText.contains("更新于"))
    }

    @Test func serviceUsageRestrictionIsNotInferredFromPercentages() throws {
        let json = #"{"ordinaryUsageAllowed":false,"rateLimits":{"primary":{"usedPercent":16,"windowDurationMins":10080}}}"#
        let response = try JSONDecoder().decode(CodexRateLimitsResponse.self, from: Data(json.utf8))
        let snapshot = CodexQuotaSnapshot(response: response)
        #expect(snapshot.menuBarGauges[1].remainingPercent == 84)
        #expect(snapshot.toolTipText.contains("当前常规模型使用受限"))
    }

    @Test func reserveBucketDoesNotBecomeMainQuota() throws {
        let json = #"{"rateLimitsByLimitId":{"base_model_inference":{"primary":{"usedPercent":0,"windowDurationMins":10080}}}}"#
        let response = try JSONDecoder().decode(CodexRateLimitsResponse.self, from: Data(json.utf8))
        let snapshot = CodexQuotaSnapshot(response: response)
        #expect(snapshot.windows.isEmpty)
        #expect(snapshot.menuBarGauges.allSatisfy { $0.remainingPercent == nil })
    }

    @MainActor
    @Test func quotaMonitorDoesNotReplaceNewerSnapshot() throws {
        let json = #"{"rateLimits":{"limitId":"codex","primary":{"usedPercent":16,"windowDurationMins":10080}}}"#
        let response = try JSONDecoder().decode(CodexRateLimitsResponse.self, from: Data(json.utf8))
        let monitor = CodexQuotaMonitor()
        let newer = CodexQuotaSnapshot(response: response, updatedAt: Date(timeIntervalSince1970: 200))
        monitor.applySnapshot(newer)
        let old = CodexQuotaSnapshot(response: CodexRateLimitsResponse(rateLimits: nil, rateLimitsByLimitId: nil, rateLimitResetCredits: nil), updatedAt: Date(timeIntervalSince1970: 100))
        monitor.applySnapshot(old)
        #expect(monitor.menuBarGauges == newer.menuBarGauges)
    }

    @Test func quotaTimeoutBoundsCleanupOfUnresponsiveHelper() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vitals-rpc-hang-\(UUID().uuidString).sh")
        defer { try? FileManager.default.removeItem(at: url) }
        try "#!/bin/sh\ntrap '' TERM\nwhile :; do read -r line || :; done\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        let started = Date()
        do {
            _ = try await CodexAppServerQuotaClient(executableURL: url, timeout: 0.5).fetchSnapshot()
            Issue.record("Expected timeout")
        } catch CodexQuotaError.timeout {
            #expect(Date().timeIntervalSince(started) < 3)
        }
    }

    @Test func codexInitializationErrorIsReportedWithoutWaitingForTimeout() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vitals-rpc-error-\(UUID().uuidString).sh")
        defer { try? FileManager.default.removeItem(at: url) }
        try "#!/bin/sh\nread line\nprintf '%s\\n' '{\"id\":1,\"error\":{\"message\":\"initialization rejected\"}}'\nread line\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        do {
            _ = try await CodexAppServerQuotaClient(executableURL: url, timeout: 2).fetchSnapshot()
            Issue.record("Expected initialization error")
        } catch CodexQuotaError.rpc(let message) {
            #expect(message == "initialization rejected")
        }
    }

    @Test func codexQuotaSnapshotDisplaysRemainingPercentages() {
        let response = CodexRateLimitsResponse(
            rateLimits: CodexQuotaLimitResponse(
                limitId: "codex",
                limitName: nil,
                primary: CodexQuotaWindowMetrics(
                    usedPercent: 100,
                    windowDurationMins: 300,
                    resetsAt: 1_781_976_838
                ),
                secondary: CodexQuotaWindowMetrics(
                    usedPercent: 34,
                    windowDurationMins: 10_080,
                    resetsAt: 1_782_392_727
                ),
                planType: "plus"
            ),
            rateLimitsByLimitId: nil,
            rateLimitResetCredits: CodexRateLimitResetCredits(availableCount: 2)
        )

        let snapshot = CodexQuotaSnapshot(
            response: response,
            updatedAt: Date(timeIntervalSince1970: 0)
        )

        #expect(snapshot.menuBarText == "5h 0%  一周 66%")
        #expect(snapshot.menuBarGauges.map(\.role) == [.shortTerm, .weekly])
        #expect(snapshot.menuBarGauges.map(\.remainingPercent) == [0, 66])
        #expect(snapshot.toolTipText.contains("可用重置次数 2"))
    }

    @Test func codexQuotaSnapshotPrefersCurrentCodexBucket() {
        let legacyLimit = CodexQuotaLimitResponse(
            limitId: nil,
            limitName: nil,
            primary: CodexQuotaWindowMetrics(usedPercent: 1, windowDurationMins: 300, resetsAt: nil),
            secondary: CodexQuotaWindowMetrics(usedPercent: 0, windowDurationMins: 10_080, resetsAt: nil),
            planType: "plus"
        )
        let currentLimit = CodexQuotaLimitResponse(
            limitId: "codex",
            limitName: nil,
            primary: CodexQuotaWindowMetrics(usedPercent: 55, windowDurationMins: 300, resetsAt: nil),
            secondary: CodexQuotaWindowMetrics(usedPercent: 9, windowDurationMins: 10_080, resetsAt: nil),
            planType: "plus"
        )
        let response = CodexRateLimitsResponse(
            rateLimits: legacyLimit,
            rateLimitsByLimitId: ["codex": currentLimit],
            rateLimitResetCredits: nil
        )

        let snapshot = CodexQuotaSnapshot(response: response)

        #expect(snapshot.menuBarGauges.map(\.remainingPercent) == [45, 91])
    }

    @Test func codexQuotaSnapshotKeepsMultiBucketWindowsSeparate() {
        let backwardCompatibleLimit = CodexQuotaLimitResponse(
            limitId: "legacy_general",
            limitName: nil,
            primary: CodexQuotaWindowMetrics(usedPercent: 10, windowDurationMins: 300, resetsAt: nil),
            secondary: CodexQuotaWindowMetrics(usedPercent: 20, windowDurationMins: 10_080, resetsAt: nil),
            planType: "plus"
        )
        let otherLimit = CodexQuotaLimitResponse(
            limitId: "codex_other",
            limitName: "Other model",
            primary: CodexQuotaWindowMetrics(usedPercent: 90, windowDurationMins: 60, resetsAt: nil),
            secondary: nil,
            planType: "plus"
        )
        let response = CodexRateLimitsResponse(
            rateLimits: backwardCompatibleLimit,
            rateLimitsByLimitId: ["codex_other": otherLimit],
            rateLimitResetCredits: nil
        )

        let snapshot = CodexQuotaSnapshot(response: response)

        #expect(snapshot.menuBarGauges.map(\.remainingPercent) == [90, 80])
        #expect(!snapshot.windows.contains { $0.windowDurationMins == 60 })
    }

    @Test func codexQuotaSnapshotUsesReportedWindowDurations() {
        let response = CodexRateLimitsResponse(
            rateLimits: CodexQuotaLimitResponse(
                limitId: "codex",
                limitName: nil,
                primary: CodexQuotaWindowMetrics(usedPercent: 25, windowDurationMins: 15, resetsAt: nil),
                secondary: CodexQuotaWindowMetrics(usedPercent: 40, windowDurationMins: 60, resetsAt: nil),
                planType: "plus"
            ),
            rateLimitsByLimitId: nil,
            rateLimitResetCredits: nil
        )

        let snapshot = CodexQuotaSnapshot(response: response)

        #expect(snapshot.menuBarGauges.map(\.remainingPercent) == [75, 60])
        #expect(snapshot.menuBarGauges[0].toolTipText.contains("15m 额度"))
        #expect(snapshot.menuBarGauges[1].toolTipText.contains("1h 额度"))
    }

    @Test func codexQuotaSnapshotTracksCurrentCreditsAndLimitState() throws {
        let data = Data(
            """
            {
              "rateLimits": {
                "limitId": "codex",
                "primary": { "usedPercent": 100, "windowDurationMins": 300, "resetsAt": 1781976838 },
                "secondary": null,
                "planType": "business",
                "credits": { "hasCredits": true, "unlimited": false, "balance": "12.50" },
                "individualLimit": { "limit": "50", "remainingPercent": 24, "resetsAt": 1781976838, "used": "38" },
                "rateLimitReachedType": "workspace_member_usage_limit_reached",
                "spendControlReached": false
              },
              "rateLimitsByLimitId": null,
              "rateLimitResetCredits": { "availableCount": 1, "credits": [] }
            }
            """.utf8
        )

        let response = try JSONDecoder().decode(CodexRateLimitsResponse.self, from: data)
        let snapshot = CodexQuotaSnapshot(response: response)

        #expect(snapshot.credits?.balance == "12.50")
        #expect(snapshot.individualLimit?.remainingPercent == 24)
        #expect(snapshot.rateLimitReachedType == "workspace_member_usage_limit_reached")
        #expect(snapshot.toolTipText.contains("工作区用量上限已达到"))
        #expect(snapshot.toolTipText.contains("额外积分余额 12.50"))
        #expect(snapshot.toolTipText.contains("个人消费限额剩余 24%"))
    }

    @Test func codexQuotaPlaceholderGaugesShowNoDataState() {
        #expect(CodexQuotaGaugeState.placeholders.map(\.role) == [.shortTerm, .weekly])
        #expect(CodexQuotaGaugeState.placeholders.allSatisfy { $0.remainingPercent == nil })
        #expect(CodexQuotaGaugeState.placeholderToolTipText.contains("暂无数据"))
    }

    @Test func menuBarUsesOnlyTheLongTermQuotaGauge() {
        let gauges = [
            CodexQuotaGaugeState(
                role: .shortTerm,
                window: CodexQuotaWindowDisplay(
                    label: "5h",
                    usedPercent: 88,
                    windowDurationMins: 300,
                    resetsAt: nil
                )
            ),
            CodexQuotaGaugeState(
                role: .weekly,
                window: CodexQuotaWindowDisplay(
                    label: "一周",
                    usedPercent: 33,
                    windowDurationMins: 10_080,
                    resetsAt: nil
                )
            )
        ]

        let gauge = MenuBarStatusItemIcon.quotaGaugeForMenuBar(gauges)

        #expect(gauge.role == .weekly)
        #expect(gauge.remainingPercent == 67)
    }

    @Test func menuBarSystemMetricsFormatsCompactToolTip() {
        let metrics = MenuBarSystemMetrics(
            cpuUsagePercent: 57,
            gpuUsagePercent: 40,
            memoryUsagePercent: 77
        )

        #expect(metrics.toolTipText == "CPU 57% · GPU 40% · 内存 77%")
        #expect(MenuBarSystemMetrics.placeholders.toolTipText == "CPU -- · GPU -- · 内存 --")
    }

    @Test func menuBarMetricGaugesClampAndQuantizeUsage() {
        #expect(MenuBarStatusItemIcon.metricGaugeStep(for: nil) == nil)
        #expect(MenuBarStatusItemIcon.metricGaugeStep(for: -10) == 0)
        #expect(MenuBarStatusItemIcon.metricGaugeStep(for: 1) == 1)
        #expect(MenuBarStatusItemIcon.metricGaugeStep(for: 50) == 10)
        #expect(MenuBarStatusItemIcon.metricGaugeStep(for: 69) == 14)
        #expect(MenuBarStatusItemIcon.metricGaugeStep(for: 120) == 20)
    }

#if DIRECT_DISTRIBUTION
    @Test func codexQuotaFetcherDrainsStandardErrorWithoutBlocking() async throws {
        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vitals-codex-test-\(UUID().uuidString)")
        let script = """
        #!/bin/zsh
        /usr/bin/head -c 262144 /dev/zero >&2
        first_message=1
        while IFS= read -r line; do
          if (( first_message )); then
            first_message=0
            print -r -- '{"id":1,"result":{}}'
          elif [[ "$line" == *'rateLimits'* ]]; then
            print -r -- '{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":10,"windowDurationMins":300},"secondary":{"usedPercent":20,"windowDurationMins":10080},"planType":"plus"}}}'
          fi
        done
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        #expect(chmod(scriptURL.path, 0o700) == 0)
        defer { try? FileManager.default.removeItem(at: scriptURL) }

        let client = CodexAppServerQuotaClient(executableURL: scriptURL, timeout: 3)
        let snapshot = try await client.fetchSnapshot()

        #expect(snapshot.menuBarGauges.map(\.remainingPercent) == [90, 80])
    }
#endif

    @Test func monitorColorSchemeDefaultsToBalanced() {
        let defaults = UserDefaults(suiteName: "VitalsTests.colorScheme.default")!
        defaults.removePersistentDomain(forName: "VitalsTests.colorScheme.default")

        let settings = MonitorSettings(defaults: defaults)

        #expect(settings.colorSchemePreference == .balanced)
    }

    @Test func monitorColorSchemeLoadsPersistedValue() {
        let defaults = UserDefaults(suiteName: "VitalsTests.colorScheme.persisted")!
        defaults.removePersistentDomain(forName: "VitalsTests.colorScheme.persisted")
        defaults.set(MonitorColorSchemePreference.vibrant.rawValue, forKey: "settings.colorSchemePreference")

        let settings = MonitorSettings(defaults: defaults)

        #expect(settings.colorSchemePreference == .vibrant)
    }

    @Test func batteryChargingWattsUsesPositiveBatteryPower() {
        // PowerTelemetryData.BatteryPower 实测为正表示充电（功率流入电池）
        #expect(BatterySampler.chargingWatts(batteryPower: 2_573) == 2.573)
        // 充满/未充电时 BatteryPower 为 0，应显示 0 W 而非未知
        #expect(BatterySampler.chargingWatts(batteryPower: 0) == 0)
        // 放电为负，充电功率不适用
        #expect(BatterySampler.chargingWatts(batteryPower: -1_500) == nil)
    }
}
