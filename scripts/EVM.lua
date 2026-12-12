EVM = {}
EVM.MOD_NAME = g_currentModName
EVM.MOD_DIR = g_currentModDirectory
EVM.SPEC_NAME = EVM.MOD_NAME .. ".extendedVehicleMaintenance"
EVM.SPEC_TABLE = "spec_" .. EVM.SPEC_NAME

EVM.MODE_WORKSHOP = 1
EVM.MODE_TECHNICIAN = 2
EVM.MODE_SELF = 3

EVM.FAILURES = { "engine", "flatTire", "rpmLimit", "hydraulicLeak", "brakeFault", "battery" }
EVM.FAILURE_INDEX = {}
for i, name in ipairs(EVM.FAILURES) do
    EVM.FAILURE_INDEX[name] = i
end

EVM.TIER_MINOR = 1
EVM.TIER_MAJOR = 2
EVM.TIER_CRITICAL = 3

EVM.QUICK_FIX = {
    flatTire = { cost = 80, label = "evm_fix_flatTire" },
    hydraulicLeak = { cost = 60, label = "evm_fix_hydraulicLeak" },
    brakeFault = { cost = 100, label = "evm_fix_brakeFault" },
    rpmLimit = { cost = 90, label = "evm_fix_rpmLimit" },
}

EVM.LIMP_HOME_MS = 30 * 60 * 1000
EVM.INTERACTION_DISTANCE = 4.5
EVM.BATTERY_CHARGE_COST = 5
EVM.BATTERY_CHARGE_HOURS = 0.25

EVM.REQUEST_SERVICE = 1
EVM.REQUEST_QUICK_FIX = 2
EVM.REQUEST_LIMP_HOME = 3
EVM.REQUEST_CHARGE = 4

EVM.config = {
    intervalHours = 25,
    breakdownBaseChance = 0.00025,
    breakdownMinDamage = 0.45,
    breakdownOverdueChance = 0.006,
    breakdownMaxChance = 0.012,
    breakdownCheckInterval = 60000,
    rpmLimit = 2000,
    workshopCostFactor = 2.2,
    technicianCostFactor = 3.8,
    selfRepairCostFactor = 0.35,
    damageCostFactor = 2.6,
    technicianDurationFactor = 1.25,
    selfRepairDurationFactor = 5.0,
    selfRepairExtraHours = 2.5,
    workshopQuality = 1.0,
    technicianQuality = 1.0,
    selfRepairQuality = 0.6,
    ageCostPerHour = 0.004,
    ageCostMax = 2.0,
    ageDurationPerHour = 0.003,
    ageDurationMax = 1.5,
}

EVM.categories = {
    harvester = { interval = 25, breakdownMult = 1.4, costFactor = 1.3 },
    tractor = { interval = 25, breakdownMult = 1.0, costFactor = 1.0 },
    trailer = { interval = 25, breakdownMult = 0.12, costFactor = 0.5 },
    implement = { interval = 25, breakdownMult = 0.25, costFactor = 0.6 },
    tool = { interval = 25, breakdownMult = 0.05, costFactor = 0.3 },
    default = { interval = 25, breakdownMult = 1.0, costFactor = 1.0 },
}

EVM.hud = {
    enabled = true,
    posX = 0.993,
    posY = 0.512,
    scale = 0.88,
}

EVM.vehicles = {}
EVM.nextGlobalBreakdownTime = 0

local function clamp(value, minValue, maxValue)
    return math.min(math.max(value, minValue), maxValue)
end
EVM.clamp = clamp

function EVM.getText(key, ...)
    local text = g_i18n:getText(key)
    if select("#", ...) > 0 then
        return string.format(text, ...)
    end
    return text
end

function EVM.getConfigPath()
    return getUserProfileAppPath() .. "modSettings/FS25_ExtendedVehicleMaintenance/evm_config.xml"
end

function EVM.loadConfig()
    local path = EVM.getConfigPath()
    if not fileExists(path) then
        createFolder(getUserProfileAppPath() .. "modSettings")
        createFolder(getUserProfileAppPath() .. "modSettings/FS25_ExtendedVehicleMaintenance")
        copyFile(EVM.MOD_DIR .. "evm_config.xml", path, false)
    end
    if not fileExists(path) then
        return
    end
    local xml = loadXMLFile("evmConfig", path)
    if xml == nil or xml == 0 then
        return
    end

    local cfg = EVM.config
    local function getF(key, default, minValue, maxValue)
        local value = getXMLFloat(xml, key)
        if value == nil then
            value = default
        end
        return clamp(value, minValue, maxValue)
    end

    local preset = getXMLString(xml, "evmConfig.difficulty#preset") or "normal"
    local breakdownMult, costMult, intervalMult = 1, 1, 1
    local i = 0
    while true do
        local key = string.format("evmConfig.difficultyPresets.preset(%d)", i)
        if not hasXMLProperty(xml, key) then
            break
        end
        if getXMLString(xml, key .. "#name") == preset then
            breakdownMult = getF(key .. "#breakdownMult", 1, 0, 10)
            costMult = getF(key .. "#costMult", 1, 0.1, 10)
            intervalMult = getF(key .. "#intervalMult", 1, 0.1, 10)
            break
        end
        i = i + 1
    end

    cfg.breakdownBaseChance = getF("evmConfig.breakdown#baseChance", 0.00025, 0, 0.001) * breakdownMult
    cfg.breakdownMinDamage = getF("evmConfig.breakdown#minDamage", 0.45, 0, 1)
    cfg.breakdownOverdueChance = getF("evmConfig.breakdown#overdueChance", 0.006, 0, 0.015) * breakdownMult
    cfg.breakdownMaxChance = getF("evmConfig.breakdown#maxChance", 0.012, 0, 0.03)
    cfg.breakdownCheckInterval = getF("evmConfig.breakdown#checkInterval", 60000, 45000, 600000)
    cfg.rpmLimit = getF("evmConfig.breakdown#rpmLimitValue", 2000, 900, 3500)

    cfg.workshopCostFactor = getF("evmConfig.costs#workshopFactor", 2.2, 0, 20) * costMult
    cfg.technicianCostFactor = getF("evmConfig.costs#technicianFactor", 3.8, 0, 20) * costMult
    cfg.selfRepairCostFactor = getF("evmConfig.costs#selfRepairFactor", 0.35, 0, 20) * costMult
    cfg.damageCostFactor = getF("evmConfig.costs#damageFactor", 2.6, 0, 20)

    cfg.technicianDurationFactor = getF("evmConfig.duration#technicianFactor", 1.25, 0.1, 20)
    cfg.selfRepairDurationFactor = getF("evmConfig.duration#selfRepairFactor", 5.0, 0.1, 20)
    cfg.selfRepairExtraHours = getF("evmConfig.duration#selfRepairExtraH", 2.5, 0, 48)

    cfg.workshopQuality = getF("evmConfig.quality#workshopInterval", 1.0, 0.1, 1.5)
    cfg.technicianQuality = getF("evmConfig.quality#technicianInterval", 1.0, 0.1, 1.5)
    cfg.selfRepairQuality = getF("evmConfig.quality#selfRepairInterval", 0.6, 0.1, 1.5)

    cfg.ageCostPerHour = getF("evmConfig.aging#costPerHour", 0.004, 0, 1)
    cfg.ageCostMax = getF("evmConfig.aging#costMax", 2.0, 0, 10)
    cfg.ageDurationPerHour = getF("evmConfig.aging#durationPerHour", 0.003, 0, 1)
    cfg.ageDurationMax = getF("evmConfig.aging#durationMax", 1.5, 0, 10)

    i = 0
    while true do
        local key = string.format("evmConfig.vehicleCategories.category(%d)", i)
        if not hasXMLProperty(xml, key) then
            break
        end
        local name = getXMLString(xml, key .. "#name")
        local category = name ~= nil and EVM.categories[name] or nil
        if category ~= nil then
            category.interval = getF(key .. "#hoursInterval", 25, 1, 500) * intervalMult
            category.breakdownMult = getF(key .. "#breakdownMult", category.breakdownMult, 0, 10)
            category.costFactor = getF(key .. "#costFactor", category.costFactor, 0, 10)
        end
        i = i + 1
    end

    local hud = EVM.hud
    local enabled = getXMLBool(xml, "evmConfig.hud#enabled")
    if enabled ~= nil then
        hud.enabled = enabled
    end
    hud.posX = getF("evmConfig.hud#posX", hud.posX, 0.05, 0.995)
    hud.posY = getF("evmConfig.hud#posY", hud.posY, 0.05, 0.95)
    hud.scale = getF("evmConfig.hud#scale", hud.scale, 0.55, 1.5)

    delete(xml)
end

function EVM.saveHudConfig()
    local path = EVM.getConfigPath()
    local xml
    if fileExists(path) then
        xml = loadXMLFile("evmConfig", path)
    end
    if xml == nil or xml == 0 then
        createFolder(getUserProfileAppPath() .. "modSettings")
        createFolder(getUserProfileAppPath() .. "modSettings/FS25_ExtendedVehicleMaintenance")
        xml = createXMLFile("evmConfig", path, "evmConfig")
    end
    if xml == nil or xml == 0 then
        return
    end
    setXMLBool(xml, "evmConfig.hud#enabled", EVM.hud.enabled)
    setXMLFloat(xml, "evmConfig.hud#posX", EVM.hud.posX)
    setXMLFloat(xml, "evmConfig.hud#posY", EVM.hud.posY)
    setXMLFloat(xml, "evmConfig.hud#scale", EVM.hud.scale)
    saveXMLFile(xml)
    delete(xml)
end

function EVM.getSpec(vehicle)
    if vehicle == nil then
        return nil
    end
    return vehicle[EVM.SPEC_TABLE]
end

function EVM.getAbsHours()
    local env = g_currentMission ~= nil and g_currentMission.environment or nil
    if env == nil then
        return 0
    end
    return (env.currentMonotonicDay or env.currentDay or 0) * 24 + (env.dayTime or 0) / 3600000
end

function EVM.getOperatingTimeMs(vehicle)
    if vehicle.getOperatingTime ~= nil then
        return vehicle:getOperatingTime() or 0
    end
    return vehicle.operatingTime or 0
end

function EVM.getDamage(vehicle)
    if vehicle.getDamageAmount ~= nil then
        return vehicle:getDamageAmount() or 0
    end
    return 0
end

function EVM.getVehicleName(vehicle)
    if vehicle.getFullName ~= nil then
        return vehicle:getFullName()
    end
    return vehicle:getName()
end

function EVM.getCategoryName(vehicle)
    if vehicle.spec_motorized ~= nil then
        if vehicle.spec_combine ~= nil then
            return "harvester"
        end
        return "tractor"
    end
    if vehicle.spec_trailer ~= nil then
        return "trailer"
    end
    if vehicle.spec_workArea ~= nil then
        return "implement"
    end
    return "tool"
end

function EVM.getCategory(vehicle)
    return EVM.categories[EVM.getCategoryName(vehicle)] or EVM.categories.default
end

function EVM.getRemainingHours(vehicle)
    local spec = EVM.getSpec(vehicle)
    if spec == nil then
        return math.huge
    end
    local operatingMs = EVM.getOperatingTimeMs(vehicle)
    local elapsedHours = math.max(0, (operatingMs - spec.lastServiceOperatingTimeMs) / 3600000)
    local totalHours = operatingMs / 3600000

    local ageFactor = 1
    if totalHours > 100 then
        ageFactor = 1 + math.min(0.55, math.log(1 + (totalHours - 100) / 300) * 0.32)
    end
    local damage = EVM.getDamage(vehicle)
    local damageFactor = 1
    if damage > 0.35 then
        damageFactor = 1 + math.min(0.35, (damage - 0.35) * 0.55)
    end
    local wear = clamp(ageFactor * damageFactor, 1, 1.7)

    return math.max(0, spec.intervalHours - elapsedHours * wear)
end

function EVM.isDue(vehicle)
    return EVM.getRemainingHours(vehicle) <= 0
end

function EVM.isInService(vehicle)
    local spec = EVM.getSpec(vehicle)
    return spec ~= nil and spec.serviceEndHours > 0
end

function EVM.getServiceRemainingHours(vehicle)
    local spec = EVM.getSpec(vehicle)
    if spec == nil or spec.serviceEndHours <= 0 then
        return 0
    end
    return math.max(0, spec.serviceEndHours - EVM.getAbsHours())
end

function EVM.getTier(severity)
    if severity >= 0.75 then
        return EVM.TIER_CRITICAL
    elseif severity >= 0.4 then
        return EVM.TIER_MAJOR
    end
    return EVM.TIER_MINOR
end

function EVM.needsService(vehicle)
    local spec = EVM.getSpec(vehicle)
    if spec == nil or spec.serviceEndHours > 0 then
        return false
    end
    if spec.failureType ~= "" or EVM.getDamage(vehicle) >= 0.02 then
        return true
    end
    if EVM.isDue(vehicle) then
        return true
    end
    return (EVM.getOperatingTimeMs(vehicle) - spec.lastServiceOperatingTimeMs) >= 3600000
end

function EVM.getTargets(rootVehicle)
    local targets = {}
    local function add(vehicle)
        if EVM.getSpec(vehicle) ~= nil then
            table.insert(targets, vehicle)
        end
        if vehicle.getAttachedImplements ~= nil then
            for _, implement in pairs(vehicle:getAttachedImplements()) do
                if implement.object ~= nil then
                    add(implement.object)
                end
            end
        end
    end
    add(rootVehicle)
    return targets
end

function EVM.getQuality(mode)
    if mode == EVM.MODE_TECHNICIAN then
        return EVM.config.technicianQuality
    elseif mode == EVM.MODE_SELF then
        return EVM.config.selfRepairQuality
    end
    return EVM.config.workshopQuality
end

function EVM.getServiceValues(vehicle, mode)
    local cfg = EVM.config
    local damage = EVM.getDamage(vehicle)
    local price = math.max(10000, vehicle:getPrice() or 0)
    local isMotorized = vehicle.spec_motorized ~= nil
    local category = EVM.getCategory(vehicle)
    local operatingHours = EVM.getOperatingTimeMs(vehicle) / 3600000

    local baseCost = math.max(isMotorized and 350 or 180, price * ((isMotorized and 0.0026 or 0.0016) + damage * 0.0032) * category.costFactor)
    local ageCost = 1 + math.min(operatingHours * cfg.ageCostPerHour, cfg.ageCostMax)
    local factor = cfg.workshopCostFactor
    if mode == EVM.MODE_TECHNICIAN then
        factor = cfg.technicianCostFactor
    elseif mode == EVM.MODE_SELF then
        factor = cfg.selfRepairCostFactor
    end
    local cost = math.floor(baseCost * factor * (1 + damage * cfg.damageCostFactor) * ageCost + 0.5)
    if mode == EVM.MODE_SELF then
        cost = math.max(25, cost)
    else
        cost = math.max(isMotorized and 750 or 350, cost)
    end

    local ageDuration = 1 + math.min(operatingHours * cfg.ageDurationPerHour, cfg.ageDurationMax)
    local hours = (1 + damage * 2.5 + (isMotorized and 0.5 or 0.2)) * ageDuration
    if mode == EVM.MODE_TECHNICIAN then
        hours = hours * cfg.technicianDurationFactor
    elseif mode == EVM.MODE_SELF then
        hours = hours * cfg.selfRepairDurationFactor + cfg.selfRepairExtraHours
    end

    return cost, hours
end

function EVM.buildPlan(rootVehicle, mode)
    local plan = { entries = {}, cost = 0, hours = 0, damage = 0, hasCritical = false }
    for _, vehicle in ipairs(EVM.getTargets(rootVehicle)) do
        if EVM.needsService(vehicle) then
            local cost, hours = EVM.getServiceValues(vehicle, mode)
            table.insert(plan.entries, vehicle)
            plan.cost = plan.cost + cost
            plan.hours = math.max(plan.hours, hours)
            plan.damage = math.max(plan.damage, EVM.getDamage(vehicle))
            local spec = EVM.getSpec(vehicle)
            if spec.failureType ~= "" and EVM.getTier(spec.failureSeverity) == EVM.TIER_CRITICAL then
                plan.hasCritical = true
            end
        end
    end
    if #plan.entries == 0 then
        return nil
    end
    return plan
end

function EVM.getFarmMoney(farmId)
    local farm = g_farmManager:getFarmById(farmId)
    if farm == nil then
        return 0
    end
    if farm.getBalance ~= nil then
        return farm:getBalance()
    end
    return farm.money or 0
end

function EVM.getConnectionFarmId(connection)
    if connection == nil or connection:getIsLocal() then
        return g_currentMission:getFarmId()
    end
    local userId = g_currentMission.userManager:getUserIdByConnection(connection)
    local farm = g_farmManager:getFarmByUserId(userId)
    if farm == nil then
        return nil
    end
    return farm.farmId
end

function EVM.sendMessage(connection, key, value)
    if connection == nil or connection:getIsLocal() then
        EVMMessageEvent.show(key, value)
    else
        connection:sendEvent(EVMMessageEvent.new(key, value))
    end
end

function EVM.handleRequest(vehicle, request, mode, connection)
    if g_server == nil or vehicle == nil then
        return
    end
    local rootVehicle = vehicle.rootVehicle or vehicle
    local spec = EVM.getSpec(rootVehicle)
    if spec == nil then
        return
    end
    local farmId = EVM.getConnectionFarmId(connection)
    if farmId == nil or farmId == FarmManager.SPECTATOR_FARM_ID or not g_currentMission.accessHandler:canFarmAccess(farmId, rootVehicle) then
        return
    end

    if request == EVM.REQUEST_SERVICE then
        EVM.startService(rootVehicle, mode, farmId, connection)
    elseif request == EVM.REQUEST_QUICK_FIX then
        EVM.applyQuickFix(rootVehicle, farmId, connection)
    elseif request == EVM.REQUEST_LIMP_HOME then
        EVM.applyLimpHome(rootVehicle, connection)
    elseif request == EVM.REQUEST_CHARGE then
        EVM.startCharging(rootVehicle, farmId, connection)
    end
end

function EVM.startService(rootVehicle, mode, farmId, connection)
    if mode ~= EVM.MODE_WORKSHOP and mode ~= EVM.MODE_TECHNICIAN and mode ~= EVM.MODE_SELF then
        return
    end
    if EVM.isInService(rootVehicle) then
        EVM.sendMessage(connection, "evm_msg_alreadyInService")
        return
    end
    if (rootVehicle.getIsControlled ~= nil and rootVehicle:getIsControlled()) or rootVehicle:getIsAIActive() then
        EVM.sendMessage(connection, "evm_msg_vehicleInUse")
        return
    end
    local plan = EVM.buildPlan(rootVehicle, mode)
    if plan == nil then
        EVM.sendMessage(connection, "evm_msg_nothingToDo")
        return
    end
    if mode == EVM.MODE_SELF and plan.hasCritical then
        EVM.sendMessage(connection, "evm_msg_criticalNoSelf")
        return
    end
    if EVM.getFarmMoney(farmId) < plan.cost then
        EVM.sendMessage(connection, "evm_msg_noMoney")
        return
    end

    g_currentMission:addMoney(-plan.cost, farmId, MoneyType.VEHICLE_REPAIR, true, true)

    local endHours = EVM.getAbsHours() + plan.hours
    for _, vehicle in ipairs(plan.entries) do
        local spec = EVM.getSpec(vehicle)
        spec.serviceEndHours = endHours
        spec.serviceMode = mode
        if vehicle.getIsMotorStarted ~= nil and vehicle:getIsMotorStarted() then
            vehicle:stopMotor()
        end
        if vehicle.getIsTurnedOn ~= nil and vehicle:getIsTurnedOn() and vehicle.setIsTurnedOn ~= nil then
            vehicle:setIsTurnedOn(false)
        end
        vehicle:raiseDirtyFlags(spec.dirtyFlag)
    end

    if mode == EVM.MODE_WORKSHOP then
        EVM.teleportToWorkshop(rootVehicle)
    end

    local hours = math.floor(plan.hours)
    local minutes = math.floor((plan.hours - hours) * 60 + 0.5)
    EVM.sendMessage(connection, "evm_msg_serviceStarted", hours * 60 + minutes)
end

function EVM.teleportToWorkshop(rootVehicle)
    local mission = g_currentMission
    local places = mission.storeSpawnPlaces
    local place = places ~= nil and places[1] or nil
    if place == nil or mission.teleportVehicle == nil then
        return
    end
    local width = tonumber(place.width) or 10
    local length = tonumber(place.length) or 10
    local slots = math.max(1, math.floor(width / 8))
    EVM.workshopSlot = ((EVM.workshopSlot or -1) + 1) % slots
    local offset = (EVM.workshopSlot + 0.5) * (width / slots)
    local x = place.startX + place.dirX * offset + place.dirPerpX * length * 0.5
    local z = place.startZ + place.dirZ * offset + place.dirPerpZ * length * 0.5
    mission:teleportVehicle(rootVehicle, x, z, place.rotY or 0)
end

function EVM.finishService(vehicle)
    local spec = EVM.getSpec(vehicle)
    if spec == nil then
        return
    end
    local category = EVM.getCategory(vehicle)
    spec.intervalHours = math.max(1, category.interval * EVM.getQuality(spec.serviceMode))
    spec.lastServiceOperatingTimeMs = EVM.getOperatingTimeMs(vehicle)
    spec.serviceEndHours = 0
    spec.serviceMode = 0
    EVM.clearFailure(vehicle)
    if spec.batteryCharge < 0.5 then
        spec.batteryCharge = 0.5
    end
    if vehicle.setDamageAmount ~= nil then
        vehicle:setDamageAmount(0, true)
    end
    vehicle:raiseDirtyFlags(spec.dirtyFlag)
end

function EVM.setFailure(vehicle, failureType, severity)
    local spec = EVM.getSpec(vehicle)
    if spec == nil then
        return
    end
    spec.failureType = failureType
    spec.failureSeverity = clamp(severity, 0.1, 1)
    spec.pullDirection = math.random() < 0.5 and -1 or 1
    spec.stallActive = false
    spec.limpActive = false
    spec.limpUntil = 0
    spec.nextStallTime = g_time + math.random(1500, 6000)
    if failureType ~= "battery" and vehicle.setDamageAmount ~= nil then
        vehicle:setDamageAmount(clamp(math.max(EVM.getDamage(vehicle), 0.55 + spec.failureSeverity * 0.35), 0, 1), true)
    end
    if vehicle.getIsMotorStarted ~= nil and vehicle:getIsMotorStarted() and (failureType == "battery" or (failureType == "engine" and EVM.getTier(spec.failureSeverity) == EVM.TIER_CRITICAL)) then
        vehicle:stopMotor()
    end
    vehicle:raiseDirtyFlags(spec.dirtyFlag)
end

function EVM.clearFailure(vehicle)
    local spec = EVM.getSpec(vehicle)
    if spec == nil then
        return
    end
    spec.failureType = ""
    spec.failureSeverity = 0
    spec.stallActive = false
    spec.limpActive = false
    spec.limpUntil = 0
    vehicle:raiseDirtyFlags(spec.dirtyFlag)
end

function EVM.canQuickFix(vehicle)
    local spec = EVM.getSpec(vehicle)
    return spec ~= nil and spec.serviceEndHours <= 0 and EVM.QUICK_FIX[spec.failureType] ~= nil and EVM.getTier(spec.failureSeverity) == EVM.TIER_MINOR
end

function EVM.canLimpHome(vehicle)
    local spec = EVM.getSpec(vehicle)
    return spec ~= nil and spec.serviceEndHours <= 0 and not spec.limpActive and EVM.QUICK_FIX[spec.failureType] ~= nil and EVM.getTier(spec.failureSeverity) == EVM.TIER_MINOR
end

function EVM.findFailedVehicle(rootVehicle, check)
    for _, vehicle in ipairs(EVM.getTargets(rootVehicle)) do
        if check(vehicle) then
            return vehicle
        end
    end
    return nil
end

function EVM.applyQuickFix(rootVehicle, farmId, connection)
    local vehicle = EVM.findFailedVehicle(rootVehicle, EVM.canQuickFix)
    if vehicle == nil then
        return
    end
    local spec = EVM.getSpec(vehicle)
    local cost = EVM.QUICK_FIX[spec.failureType].cost
    if EVM.getFarmMoney(farmId) < cost then
        EVM.sendMessage(connection, "evm_msg_noMoney")
        return
    end
    g_currentMission:addMoney(-cost, farmId, MoneyType.VEHICLE_REPAIR, true, true)
    EVM.clearFailure(vehicle)
    if vehicle.setDamageAmount ~= nil then
        local damage = EVM.getDamage(vehicle)
        vehicle:setDamageAmount(math.max(damage - 0.05, math.min(damage, 0.18)), true)
    end
    EVM.sendMessage(connection, "evm_msg_quickFixDone")
end

function EVM.applyLimpHome(rootVehicle, connection)
    local vehicle = EVM.findFailedVehicle(rootVehicle, EVM.canLimpHome)
    if vehicle == nil then
        return
    end
    local spec = EVM.getSpec(vehicle)
    spec.limpActive = true
    spec.limpUntil = g_time + EVM.LIMP_HOME_MS
    vehicle:raiseDirtyFlags(spec.dirtyFlag)
    EVM.sendMessage(connection, "evm_msg_limpHomeDone")
end

function EVM.startCharging(vehicle, farmId, connection)
    local spec = EVM.getSpec(vehicle)
    if spec == nil or vehicle.spec_motorized == nil or spec.chargeEndHours > 0 then
        return
    end
    if spec.batteryCharge >= 0.95 then
        EVM.sendMessage(connection, "evm_msg_batteryFull")
        return
    end
    if EVM.getFarmMoney(farmId) < EVM.BATTERY_CHARGE_COST then
        EVM.sendMessage(connection, "evm_msg_noMoney")
        return
    end
    g_currentMission:addMoney(-EVM.BATTERY_CHARGE_COST, farmId, MoneyType.VEHICLE_RUNNING_COSTS, true, true)
    spec.chargeEndHours = EVM.getAbsHours() + EVM.BATTERY_CHARGE_HOURS
    vehicle:raiseDirtyFlags(spec.dirtyFlag)
    EVM.sendMessage(connection, "evm_msg_chargeStarted", math.floor(EVM.BATTERY_CHARGE_HOURS * 60 + 0.5))
end

function EVM.getFailureText(failureType)
    if failureType == nil or failureType == "" then
        return ""
    end
    return EVM.getText("evm_failure_" .. failureType)
end

function EVM.formatHours(hours)
    local totalMinutes = math.max(0, math.floor(hours * 60 + 0.5))
    return math.floor(totalMinutes / 60), totalMinutes % 60
end

function EVM.getNearbyVehicle()
    local player = g_localPlayer
    if player == nil or player.rootNode == nil or player:getIsInVehicle() then
        return nil
    end
    local px, _, pz = getWorldTranslation(player.rootNode)
    local best, bestDistance = nil, math.huge
    for vehicle in pairs(EVM.vehicles) do
        if vehicle.rootNode ~= nil and vehicle == vehicle.rootVehicle and g_currentMission.accessHandler:canPlayerAccess(vehicle) then
            local vx, _, vz = getWorldTranslation(vehicle.rootNode)
            local distance = MathUtil.vector2Length(px - vx, pz - vz)
            local size = vehicle.size ~= nil and math.max(vehicle.size.length or 0, vehicle.size.width or 0) or 0
            local maxDistance = EVM.INTERACTION_DISTANCE + size * 0.5
            if distance < maxDistance and distance < bestDistance then
                best, bestDistance = vehicle, distance
            end
        end
    end
    return best
end

function EVM.registerPlayerActions(inputComponent)
    if inputComponent.player == nil or not inputComponent.player.isOwner then
        return
    end
    g_inputBinding:beginActionEventsModification(PlayerInputComponent.INPUT_CONTEXT_NAME)
    g_inputBinding:removeActionEventsByTarget(EVM)
    local _, serviceId = g_inputBinding:registerActionEvent(InputAction.EVM_OPEN_SERVICE, EVM, EVM.onServiceAction, false, true, false, false)
    local _, chargeId = g_inputBinding:registerActionEvent(InputAction.EVM_CHARGE_BATTERY, EVM, EVM.onChargeAction, false, true, false, false)
    g_inputBinding:endActionEventsModification()
    EVM.serviceActionId = serviceId
    EVM.chargeActionId = chargeId
    for _, id in ipairs({ serviceId, chargeId }) do
        if id ~= nil then
            g_inputBinding:setActionEventTextPriority(id, GS_PRIO_HIGH)
            g_inputBinding:setActionEventTextVisibility(id, false)
            g_inputBinding:setActionEventActive(id, false)
        end
    end
end

function EVM.updatePlayerActions()
    local vehicle = EVM.getNearbyVehicle()
    EVM.nearbyVehicle = vehicle

    local serviceVisible, serviceActive, serviceText = false, false, ""
    local chargeVisible, chargeText = false, ""
    if vehicle ~= nil then
        local spec = EVM.getSpec(vehicle)
        if EVM.isInService(vehicle) then
            local hours, minutes = EVM.formatHours(EVM.getServiceRemainingHours(vehicle))
            serviceVisible = true
            serviceText = EVM.getText("evm_action_serviceRunning", hours, minutes)
        elseif EVM.buildPlan(vehicle, EVM.MODE_WORKSHOP) ~= nil then
            serviceVisible = true
            serviceActive = true
            serviceText = EVM.getText("evm_action_openMenu", EVM.getVehicleName(vehicle))
        end
        if vehicle.spec_motorized ~= nil and spec.serviceEndHours <= 0 then
            if spec.chargeEndHours > 0 then
                local hours, minutes = EVM.formatHours(math.max(0, spec.chargeEndHours - EVM.getAbsHours()))
                chargeVisible = true
                chargeText = EVM.getText("evm_action_charging", hours * 60 + minutes)
            elseif spec.batteryCharge < 0.95 then
                chargeVisible = true
                chargeText = EVM.getText("evm_action_charge", g_i18n:formatMoney(EVM.BATTERY_CHARGE_COST, 0, true, true), math.floor(EVM.BATTERY_CHARGE_HOURS * 60 + 0.5))
            end
        end
    end

    if EVM.serviceActionId ~= nil then
        g_inputBinding:setActionEventActive(EVM.serviceActionId, serviceActive)
        g_inputBinding:setActionEventTextVisibility(EVM.serviceActionId, serviceVisible)
        if serviceVisible then
            g_inputBinding:setActionEventText(EVM.serviceActionId, serviceText)
        end
    end
    if EVM.chargeActionId ~= nil then
        local spec = vehicle ~= nil and EVM.getSpec(vehicle) or nil
        g_inputBinding:setActionEventActive(EVM.chargeActionId, chargeVisible and spec ~= nil and spec.chargeEndHours <= 0)
        g_inputBinding:setActionEventTextVisibility(EVM.chargeActionId, chargeVisible)
        if chargeVisible then
            g_inputBinding:setActionEventText(EVM.chargeActionId, chargeText)
        end
    end
end

function EVM.onServiceAction()
    local vehicle = EVM.getNearbyVehicle()
    if vehicle == nil or EVM.isInService(vehicle) then
        return
    end
    EVMServiceDialog.show(vehicle)
end

function EVM.onChargeAction()
    local vehicle = EVM.getNearbyVehicle()
    if vehicle == nil then
        return
    end
    EVMRequestEvent.sendEvent(vehicle, EVM.REQUEST_CHARGE, 0)
end

function EVM.getConsoleVehicle()
    local vehicle = g_localPlayer ~= nil and g_localPlayer:getCurrentVehicle() or nil
    if vehicle ~= nil then
        vehicle = vehicle.rootVehicle
        if EVM.getSpec(vehicle) ~= nil then
            return vehicle
        end
        return nil
    end
    return EVM.getNearbyVehicle()
end

function EVM.getConsoleTarget()
    if g_server == nil then
        return nil, "EVM: only available in single player or as host"
    end
    local vehicle = EVM.getConsoleVehicle()
    if vehicle == nil then
        return nil, "EVM: enter a vehicle or stand next to it"
    end
    return vehicle
end

function EVM:consoleStatus()
    local vehicle = EVM.getConsoleVehicle()
    if vehicle == nil then
        return "EVM: enter a vehicle or stand next to it"
    end
    local lines = {}
    for _, target in ipairs(EVM.getTargets(vehicle)) do
        local spec = EVM.getSpec(target)
        local service = "-"
        if spec.serviceEndHours > 0 then
            local hours, minutes = EVM.formatHours(EVM.getServiceRemainingHours(target))
            service = string.format("%d:%02d h", hours, minutes)
        end
        table.insert(lines, string.format("%s | next service %.1f h | damage %d %% | failure %s | service running %s | battery %d %%",
            EVM.getVehicleName(target), EVM.getRemainingHours(target), math.floor(EVM.getDamage(target) * 100 + 0.5),
            spec.failureType ~= "" and spec.failureType or "-", service, math.floor(spec.batteryCharge * 100 + 0.5)))
    end
    return table.concat(lines, "\n")
end

function EVM:consoleClearService()
    local vehicle, message = EVM.getConsoleTarget()
    if vehicle == nil then
        return message
    end
    for _, target in ipairs(EVM.getTargets(vehicle)) do
        local spec = EVM.getSpec(target)
        spec.serviceEndHours = 0
        spec.serviceMode = 0
        target:raiseDirtyFlags(spec.dirtyFlag)
    end
    return "EVM: service lock removed from " .. EVM.getVehicleName(vehicle)
end

function EVM:consoleClearFailure()
    local vehicle, message = EVM.getConsoleTarget()
    if vehicle == nil then
        return message
    end
    for _, target in ipairs(EVM.getTargets(vehicle)) do
        local spec = EVM.getSpec(target)
        if spec.failureType == "battery" then
            spec.batteryCharge = math.max(spec.batteryCharge, 0.5)
            spec.batterySyncCharge = spec.batteryCharge
        end
        EVM.clearFailure(target)
    end
    return "EVM: failures cleared on " .. EVM.getVehicleName(vehicle)
end

function EVM:consoleHudReset()
    EVM.hud.enabled = true
    EVM.hud.posX, EVM.hud.posY, EVM.hud.scale = 0.993, 0.512, 0.88
    EVM.saveHudConfig()
    return "EVM: HUD reset"
end

function EVM:loadMap()
    EVM.loadConfig()
    EVMServiceDialog.register()
    addConsoleCommand("evmStatus", "Shows the maintenance status of the current or nearby vehicle", "consoleStatus", EVM)
    addConsoleCommand("evmClearService", "Removes a stuck service lock from the current or nearby vehicle", "consoleClearService", EVM)
    addConsoleCommand("evmClearFailure", "Removes the active failure from the current or nearby vehicle", "consoleClearFailure", EVM)
    addConsoleCommand("evmHudReset", "Resets position and size of the maintenance HUD", "consoleHudReset", EVM)
end

function EVM:deleteMap()
    removeConsoleCommand("evmStatus")
    removeConsoleCommand("evmClearService")
    removeConsoleCommand("evmClearFailure")
    removeConsoleCommand("evmHudReset")
    if EVM.hudEditMode then
        EVM.setHudEditMode(false)
    end
    EVM.vehicles = {}
    EVM.serviceActionId = nil
    EVM.chargeActionId = nil
    EVM.nearbyVehicle = nil
end

function EVM:update(dt)
    if g_server ~= nil then
        EVM.serverTimer = (EVM.serverTimer or 0) + dt
        if EVM.serverTimer >= 1000 then
            local step = EVM.serverTimer
            EVM.serverTimer = 0
            for vehicle in pairs(EVM.vehicles) do
                EVMSpec.serverTick(vehicle, step)
            end
        end
    end
    if g_client == nil or g_localPlayer == nil then
        return
    end
    EVM.actionTimer = (EVM.actionTimer or 0) - dt
    if EVM.actionTimer <= 0 then
        EVM.actionTimer = 250
        if g_localPlayer:getIsInVehicle() then
            EVM.nearbyVehicle = nil
            if EVM.serviceActionId ~= nil then
                g_inputBinding:setActionEventTextVisibility(EVM.serviceActionId, false)
            end
            if EVM.chargeActionId ~= nil then
                g_inputBinding:setActionEventTextVisibility(EVM.chargeActionId, false)
            end
        else
            EVM.updatePlayerActions()
        end
    end
    if EVM.hudEditMode then
        g_inputBinding:setShowMouseCursor(true)
    end
end

function EVM:draw()
    local vehicle = EVM.nearbyVehicle
    if vehicle ~= nil and EVM.isInService(vehicle) and g_currentMission.addExtraPrintText ~= nil then
        local hours, minutes = EVM.formatHours(EVM.getServiceRemainingHours(vehicle))
        g_currentMission:addExtraPrintText(EVM.getText("evm_info_lockedCountdown", EVM.getVehicleName(vehicle), hours, minutes))
    end
end

function EVM.setHudEditMode(active)
    EVM.hudEditMode = active
    EVM.hudDrag = nil
    g_inputBinding:setShowMouseCursor(active)
    local vehicle = g_localPlayer ~= nil and g_localPlayer:getCurrentVehicle() or nil
    local enterable = vehicle ~= nil and vehicle.spec_enterable or nil
    if active then
        local camera = enterable ~= nil and enterable.activeCamera or nil
        if camera ~= nil then
            EVM.hudCamera = camera
            EVM.hudCameraRotatable = camera.isRotatable
            camera.isRotatable = false
        end
    else
        if EVM.hudCamera ~= nil then
            EVM.hudCamera.isRotatable = EVM.hudCameraRotatable
            EVM.hudCamera = nil
        end
        EVM.saveHudConfig()
    end
end

function EVM:mouseEvent(posX, posY, isDown, isUp, button)
    if not EVM.hudEditMode then
        return
    end
    local hud = EVM.hud
    if isUp and button == Input.MOUSE_BUTTON_LEFT then
        EVM.hudDrag = nil
        return
    end
    if isDown then
        if button == Input.MOUSE_BUTTON_LEFT then
            local rect = EVM.hudRect
            if rect ~= nil and posX >= rect.x - 0.01 and posX <= rect.x + rect.w + 0.01 and posY >= rect.y - 0.01 and posY <= rect.y + rect.h + 0.01 then
                EVM.hudDrag = { dx = hud.posX - posX, dy = hud.posY - posY }
            end
        elseif button == Input.MOUSE_BUTTON_RIGHT then
            EVM.setHudEditMode(false)
        elseif button == Input.MOUSE_BUTTON_MIDDLE then
            hud.posX, hud.posY, hud.scale = 0.993, 0.512, 0.88
        elseif button == Input.MOUSE_BUTTON_WHEEL_UP then
            hud.scale = math.min(1.5, hud.scale + 0.04)
        elseif button == Input.MOUSE_BUTTON_WHEEL_DOWN then
            hud.scale = math.max(0.55, hud.scale - 0.04)
        end
        return
    end
    if EVM.hudDrag ~= nil then
        hud.posX = clamp(posX + EVM.hudDrag.dx, 0.05, 0.995)
        hud.posY = clamp(posY + EVM.hudDrag.dy, 0.05, 0.95)
    end
end

function EVM.getIcon(name)
    EVM.icons = EVM.icons or {}
    if EVM.icons[name] == nil then
        EVM.icons[name] = Overlay.new(EVM.MOD_DIR .. "icons/" .. name .. ".dds", 0, 0, 0, 0)
    end
    return EVM.icons[name]
end

function EVM.drawHud(vehicle)
    local hud = EVM.hud
    local spec = EVM.getSpec(vehicle)
    if not hud.enabled or spec == nil then
        return
    end

    local unitY = hud.scale / 1080
    local unitX = unitY * g_screenHeight / g_screenWidth
    local segW, panelH = 112, 52
    local panelW = segW * 3
    local baseX = hud.posX - panelW * unitX
    local baseY = hud.posY - panelH * unitY
    EVM.hudRect = { x = baseX, y = baseY, w = panelW * unitX, h = panelH * unitY }

    local GREEN = { 0.56, 0.82, 0.31 }
    local WARN = { 0.94, 0.66, 0.19 }
    local ERR = { 1, 0.25, 0.2 }
    local BLUE = { 0.3, 0.62, 1 }
    local WHITE = { 1, 1, 1 }
    local LABEL = { 0.55, 0.59, 0.55 }

    local panel = EVM.getIcon("panel")
    panel:setPosition(baseX, baseY)
    panel:setDimension(panelW * unitX, panelH * unitY)
    panel:setColor(1, 1, 1, 1)
    panel:render()

    for i = 1, 2 do
        drawFilledRect(baseX + segW * i * unitX, baseY + 9 * unitY, math.max(unitX, 1 / g_screenWidth), (panelH - 18) * unitY, 1, 1, 1, 0.08)
    end

    local function segment(index, icon, value, label, color, valueColor, fill)
        local x0 = baseX + segW * index * unitX
        local overlay = EVM.getIcon(icon)
        overlay:setPosition(x0 + 13 * unitX, baseY + 18 * unitY)
        overlay:setDimension(24 * unitX, 24 * unitY)
        overlay:setColor(color[1], color[2], color[3], 1)
        overlay:render()

        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(true)
        setTextColor(valueColor[1], valueColor[2], valueColor[3], 1)
        renderText(x0 + 46 * unitX, baseY + 29 * unitY, 15 * unitY, value)
        setTextBold(false)
        setTextColor(LABEL[1], LABEL[2], LABEL[3], 1)
        renderText(x0 + 46 * unitX, baseY + 17 * unitY, 10 * unitY, label)

        local barX = x0 + 13 * unitX
        local barW = (segW - 26) * unitX
        drawFilledRect(barX, baseY + 8 * unitY, barW, 3 * unitY, 0.17, 0.19, 0.17, 1)
        drawFilledRect(barX, baseY + 8 * unitY, barW * EVM.clamp(fill, 0, 1), 3 * unitY, color[1], color[2], color[3], 1)
    end

    local voltage = EVM.getBatteryVoltage(vehicle)
    local batteryColor, batteryValueColor = GREEN, WHITE
    if spec.failureType == "battery" or spec.batteryCharge < EVM.getMinStartCharge() + 0.05 then
        batteryColor, batteryValueColor = ERR, ERR
    elseif spec.batteryCharge < 0.45 or voltage < 12 then
        batteryColor, batteryValueColor = WARN, WARN
    end

    local serviceColor, serviceValueColor = GREEN, WHITE
    local serviceValue, serviceFill
    if spec.serviceEndHours > 0 then
        local hours, minutes = EVM.formatHours(EVM.getServiceRemainingHours(vehicle))
        serviceValue = string.format("%d:%02d h", hours, minutes)
        serviceColor, serviceValueColor, serviceFill = BLUE, BLUE, 1
    else
        local remaining = EVM.getRemainingHours(vehicle)
        serviceFill = remaining / math.max(1, spec.intervalHours)
        if remaining <= 0 then
            serviceValue = EVM.getText("evm_hud_due")
            serviceColor, serviceValueColor, serviceFill = ERR, ERR, 1
        else
            serviceValue = string.format("%.0f h", math.ceil(remaining))
            if remaining <= 5 then
                serviceColor, serviceValueColor = WARN, WARN
            end
        end
    end

    local engineColor, engineValueColor, engineValue, engineFill = GREEN, WHITE, "OK", 1
    for _, target in ipairs(EVM.getTargets(vehicle)) do
        local targetSpec = EVM.getSpec(target)
        local failure = targetSpec.failureType
        if failure ~= "" and failure ~= "battery" then
            local color = EVM.getTier(targetSpec.failureSeverity) == EVM.TIER_MINOR and WARN or ERR
            if failure == "engine" or failure == "rpmLimit" then
                if engineColor == GREEN then
                    engineColor, engineValueColor = color, color
                    engineValue = EVM.getText("evm_hudFailure_" .. failure)
                    engineFill = 1 - targetSpec.failureSeverity
                end
            elseif spec.serviceEndHours <= 0 and serviceColor ~= ERR then
                serviceColor, serviceValueColor = color, color
                serviceValue = EVM.getText("evm_hudFailure_" .. failure)
            end
        end
    end

    segment(0, "battery", string.format("%.1f V", voltage), EVM.getText("evm_hud_label_battery"), batteryColor, batteryValueColor, spec.batteryCharge)
    segment(1, "service", serviceValue, EVM.getText("evm_hud_label_service"), serviceColor, serviceValueColor, serviceFill)
    segment(2, "engine", engineValue, EVM.getText("evm_hud_label_engine"), engineColor, engineValueColor, engineFill)

    if EVM.hudEditMode then
        local rect = EVM.hudRect
        local lineX, lineY = 2 * unitX, 2 * unitY
        drawFilledRect(rect.x, rect.y + rect.h - lineY, rect.w, lineY, 0.25, 0.9, 0.1, 0.95)
        drawFilledRect(rect.x, rect.y, rect.w, lineY, 0.25, 0.9, 0.1, 0.95)
        drawFilledRect(rect.x, rect.y, lineX, rect.h, 0.25, 0.9, 0.1, 0.95)
        drawFilledRect(rect.x + rect.w - lineX, rect.y, lineX, rect.h, 0.25, 0.9, 0.1, 0.95)
        setTextAlignment(RenderText.ALIGN_CENTER)
        setTextBold(false)
        setTextColor(1, 1, 0.4, 1)
        renderText(0.5, 0.93, 0.013, EVM.getText("evm_hud_editHint"))
    end

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextColor(1, 1, 1, 1)
    setTextBold(false)
end

EVM.BATTERY = {
    standby = 0.05,
    ignition = 3,
    engineConsumers = 18,
    lightWeights = { [0] = 9, [1] = 6, [2] = 6, [3] = 8 },
    otherLight = 2,
    beacon = 3,
    crankAh = 0.15,
    internalResistance = 0.012,
    recoverCharge = 0.3,
    minStartCharge = 0.15,
    minStartChargeCold = 0.3,
}

function EVM.getBatteryCapacity(vehicle)
    if vehicle.spec_combine ~= nil then
        return 180
    end
    return 120
end

function EVM.getMinStartCharge()
    local env = g_currentMission ~= nil and g_currentMission.environment or nil
    local weather = env ~= nil and env.weather or nil
    if weather ~= nil and weather.getCurrentTemperature ~= nil and weather:getCurrentTemperature() < 0 then
        return EVM.BATTERY.minStartChargeCold
    end
    return EVM.BATTERY.minStartCharge
end

function EVM.getElectricalLoad(vehicle)
    local cfg = EVM.BATTERY
    local load = cfg.standby
    if vehicle.getLightsTypesMask ~= nil then
        local mask = vehicle:getLightsTypesMask() or 0
        for bit = 0, 31 do
            if bit32.band(mask, 2 ^ bit) ~= 0 then
                load = load + (cfg.lightWeights[bit] or cfg.otherLight)
            end
        end
    end
    if vehicle.getBeaconLightsVisibility ~= nil and vehicle:getBeaconLightsVisibility() then
        load = load + cfg.beacon
    end
    if vehicle.getIsMotorStarted ~= nil and vehicle:getIsMotorStarted() then
        load = load + cfg.engineConsumers
    elseif vehicle.getMotorState ~= nil and MotorState ~= nil and vehicle:getMotorState() == MotorState.IGNITION then
        load = load + cfg.ignition
    end
    return load
end

function EVM.getAlternatorCurrent(vehicle)
    local maxCurrent = vehicle.spec_combine ~= nil and 150 or 95
    local motor = vehicle.getMotor ~= nil and vehicle:getMotor() or nil
    local factor = 0.6
    if motor ~= nil and motor.getLastModulatedMotorRpm ~= nil and motor.minRpm ~= nil and motor.maxRpm ~= nil and motor.maxRpm > motor.minRpm then
        factor = EVM.clamp(0.45 + (motor:getLastModulatedMotorRpm() - motor.minRpm) / (motor.maxRpm - motor.minRpm) * 0.9, 0.45, 1)
    end
    return maxCurrent * factor
end

function EVM.getBatteryVoltage(vehicle)
    local spec = EVM.getSpec(vehicle)
    if spec == nil then
        return 12.6
    end
    local load = EVM.getElectricalLoad(vehicle)
    if vehicle.getIsMotorStarted ~= nil and vehicle:getIsMotorStarted() then
        local net = EVM.getAlternatorCurrent(vehicle) - load
        if net >= 0 then
            return 14.4 - spec.batteryCharge * 0.3
        end
        return 12.6 + net * EVM.BATTERY.internalResistance
    end
    local openCircuit = 11.8 + spec.batteryCharge * 0.92
    return math.max(9, openCircuit - load * EVM.BATTERY.internalResistance * 4)
end

function EVM.addSpecializationToTypes(typeManager)
    if typeManager.typeName ~= "vehicle" then
        return
    end
    local specObject = g_specializationManager:getSpecializationObjectByName(EVM.SPEC_NAME)
    if specObject == nil then
        return
    end
    for typeName, typeEntry in pairs(typeManager:getTypes()) do
        local specs = typeEntry.specializations
        if typeEntry.specializationsByName[EVM.SPEC_NAME] == nil
            and SpecializationUtil.hasSpecialization(Wearable, specs)
            and (SpecializationUtil.hasSpecialization(Motorized, specs) or SpecializationUtil.hasSpecialization(Attachable, specs))
            and (Locomotive == nil or not SpecializationUtil.hasSpecialization(Locomotive, specs))
            and (SplineVehicle == nil or not SpecializationUtil.hasSpecialization(SplineVehicle, specs)) then
            typeManager:addSpecialization(typeName, EVM.SPEC_NAME)
        end
    end
end

TypeManager.validateTypes = Utils.prependedFunction(TypeManager.validateTypes, EVM.addSpecializationToTypes)

PlayerInputComponent.registerActionEvents = Utils.appendedFunction(PlayerInputComponent.registerActionEvents, EVM.registerPlayerActions)

addModEventListener(EVM)
