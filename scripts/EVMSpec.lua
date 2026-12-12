EVMSpec = {}
EVMSpec.SPEC_NAME = g_currentModName .. ".extendedVehicleMaintenance"
EVMSpec.SPEC_TABLE = "spec_" .. EVMSpec.SPEC_NAME

function EVMSpec.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Wearable, specializations)
end

function EVMSpec.initSpecialization()
    local schema = Vehicle.xmlSchemaSavegame
    local key = "vehicles.vehicle(?)." .. EVMSpec.SPEC_NAME
    schema:register(XMLValueType.FLOAT, key .. "#lastServiceOperatingHours", "Operating hours at last service")
    schema:register(XMLValueType.FLOAT, key .. "#intervalHours", "Service interval in operating hours")
    schema:register(XMLValueType.FLOAT, key .. "#serviceEndHours", "Absolute game hour when the running service ends")
    schema:register(XMLValueType.INT, key .. "#serviceMode", "Running service mode")
    schema:register(XMLValueType.STRING, key .. "#failureType", "Active failure")
    schema:register(XMLValueType.FLOAT, key .. "#failureSeverity", "Failure severity")
    schema:register(XMLValueType.FLOAT, key .. "#batteryCharge", "Battery charge 0..1")
    schema:register(XMLValueType.FLOAT, key .. "#chargeEndHours", "Absolute game hour when battery charging ends")

    local legacyKey = key .. ".extendedVehicleMaintenance"
    schema:register(XMLValueType.FLOAT, legacyKey .. "#lastServiceOperatingTimeMs", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#hoursPool", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#daysPool", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#lastServiceGameTimeMs", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#serviceRemainingGameMs", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#serviceEndAbsHours", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#serviceHoursToAdd", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#serviceDaysToAdd", "Legacy")
    schema:register(XMLValueType.INT, legacyKey .. "#serviceMode", "Legacy")
    schema:register(XMLValueType.BOOL, legacyKey .. "#isServiceActive", "Legacy")
    schema:register(XMLValueType.STRING, legacyKey .. "#failureType", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#failureSeverity", "Legacy")
    schema:register(XMLValueType.INT, legacyKey .. "#failureWheelIndex", "Legacy")
    schema:register(XMLValueType.INT, legacyKey .. "#failureDriftDirection", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#batteryCharge", "Legacy")
    schema:register(XMLValueType.FLOAT, legacyKey .. "#batteryVoltage", "Legacy")
    schema:register(XMLValueType.STRING, legacyKey .. "#evmInstanceId", "Legacy")
end

function EVMSpec.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onLoadFinished", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onDelete", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onReadStream", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onWriteStream", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onReadUpdateStream", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onWriteUpdateStream", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdate", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onDraw", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onRegisterActionEvents", EVMSpec)
    SpecializationUtil.registerEventListener(vehicleType, "onEnterVehicle", EVMSpec)
end

function EVMSpec.registerOverwrittenFunctions(vehicleType)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getCanMotorRun", EVMSpec.getCanMotorRun)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getMotorNotAllowedWarning", EVMSpec.getMotorNotAllowedWarning)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getIsEnterable", EVMSpec.getIsEnterable)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getIsEnterableFromMenu", EVMSpec.getIsEnterable)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getCanBeTurnedOn", EVMSpec.getCanBeTurnedOn)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "updateVehiclePhysics", EVMSpec.updateVehiclePhysics)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getRepairPrice", EVMSpec.getRepairPrice)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "repairVehicle", EVMSpec.repairVehicle)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getSellPrice", EVMSpec.getSellPrice)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "showInfo", EVMSpec.showInfo)
end

function EVMSpec:onLoad(savegame)
    local spec = self[EVMSpec.SPEC_TABLE]
    if spec == nil then
        spec = self.spec_extendedVehicleMaintenance or {}
        self[EVMSpec.SPEC_TABLE] = spec
    end
    spec.dirtyFlag = self:getNextDirtyFlag()
    spec.lastServiceOperatingTimeMs = 0
    spec.intervalHours = EVM.getCategory(self).interval
    spec.serviceEndHours = 0
    spec.serviceMode = 0
    spec.failureType = ""
    spec.failureSeverity = 0
    spec.pullDirection = 1
    spec.stallActive = false
    spec.stallUntil = 0
    spec.nextStallTime = 0
    spec.limpActive = false
    spec.limpUntil = 0
    spec.batteryCharge = 1
    spec.batterySyncCharge = 1
    spec.wasRunning = false
    spec.chargeEndHours = 0
    spec.breakdownTimer = EVM.config.breakdownCheckInterval + math.random(0, 30000)
    spec.nextBreakdownTime = g_time + math.random(25, 75) * 60 * 1000
    spec.actionEvents = {}
    spec.uiTimer = 0
    spec.lastFailureKey = ""
    spec.needsInitialOperatingTime = true

    if savegame ~= nil and savegame.xmlFile ~= nil then
        local xmlFile = savegame.xmlFile
        local key = savegame.key .. "." .. EVMSpec.SPEC_NAME
        local lastHours = xmlFile:getValue(key .. "#lastServiceOperatingHours")
        if lastHours ~= nil then
            spec.needsInitialOperatingTime = false
            spec.lastServiceOperatingTimeMs = lastHours * 3600000
            spec.intervalHours = xmlFile:getValue(key .. "#intervalHours", spec.intervalHours)
            spec.serviceEndHours = xmlFile:getValue(key .. "#serviceEndHours", 0)
            spec.serviceMode = xmlFile:getValue(key .. "#serviceMode", 0)
            spec.failureType = xmlFile:getValue(key .. "#failureType", "")
            spec.failureSeverity = xmlFile:getValue(key .. "#failureSeverity", 0)
            spec.batteryCharge = xmlFile:getValue(key .. "#batteryCharge", 1)
            spec.chargeEndHours = xmlFile:getValue(key .. "#chargeEndHours", 0)
        else
            local legacyKey = key .. ".extendedVehicleMaintenance"
            local legacyLast = xmlFile:getValue(legacyKey .. "#lastServiceOperatingTimeMs")
            if legacyLast ~= nil then
                spec.needsInitialOperatingTime = false
                spec.lastServiceOperatingTimeMs = legacyLast
                spec.intervalHours = xmlFile:getValue(legacyKey .. "#hoursPool", spec.intervalHours)
                spec.failureType = xmlFile:getValue(legacyKey .. "#failureType", "")
                spec.failureSeverity = xmlFile:getValue(legacyKey .. "#failureSeverity", 0)
                spec.batteryCharge = xmlFile:getValue(legacyKey .. "#batteryCharge", 1)
                if xmlFile:getValue(legacyKey .. "#isServiceActive", false) then
                    spec.serviceEndHours = xmlFile:getValue(legacyKey .. "#serviceEndAbsHours", 0)
                    spec.serviceMode = xmlFile:getValue(legacyKey .. "#serviceMode", EVM.MODE_WORKSHOP)
                end
            end
        end
    end

    if EVM.FAILURE_INDEX[spec.failureType] == nil then
        spec.failureType = ""
        spec.failureSeverity = 0
    end
    if spec.serviceMode < EVM.MODE_WORKSHOP or spec.serviceMode > EVM.MODE_SELF then
        spec.serviceMode = EVM.MODE_WORKSHOP
    end
    if spec.serviceEndHours <= 0 then
        spec.serviceEndHours = 0
        spec.serviceMode = 0
    end
    spec.intervalHours = EVM.clamp(spec.intervalHours, 1, 500)
    spec.failureSeverity = EVM.clamp(spec.failureSeverity, 0, 1)
    spec.batteryCharge = EVM.clamp(spec.batteryCharge, 0, 1)
    spec.batterySyncCharge = spec.batteryCharge
    spec.pullDirection = math.random() < 0.5 and -1 or 1

    EVM.vehicles[self] = true
end

function EVMSpec:onLoadFinished(savegame)
    local spec = self[EVMSpec.SPEC_TABLE]
    if spec.needsInitialOperatingTime then
        spec.lastServiceOperatingTimeMs = EVM.getOperatingTimeMs(self)
    end
    spec.needsInitialOperatingTime = false
end

function EVMSpec:onDelete()
    EVM.vehicles[self] = nil
    if EVM.nearbyVehicle == self then
        EVM.nearbyVehicle = nil
    end
end

function EVMSpec:saveToXMLFile(xmlFile, key, usedModNames)
    local spec = self[EVMSpec.SPEC_TABLE]
    xmlFile:setValue(key .. "#lastServiceOperatingHours", spec.lastServiceOperatingTimeMs / 3600000)
    xmlFile:setValue(key .. "#intervalHours", spec.intervalHours)
    xmlFile:setValue(key .. "#serviceEndHours", spec.serviceEndHours)
    xmlFile:setValue(key .. "#serviceMode", spec.serviceMode)
    xmlFile:setValue(key .. "#failureType", spec.failureType)
    xmlFile:setValue(key .. "#failureSeverity", spec.failureSeverity)
    xmlFile:setValue(key .. "#batteryCharge", spec.batteryCharge)
    xmlFile:setValue(key .. "#chargeEndHours", spec.chargeEndHours)
end

function EVMSpec.writeState(spec, streamId)
    streamWriteFloat32(streamId, spec.lastServiceOperatingTimeMs / 3600000)
    streamWriteFloat32(streamId, spec.intervalHours)
    streamWriteFloat32(streamId, spec.serviceEndHours)
    streamWriteUIntN(streamId, spec.serviceMode, 2)
    streamWriteUIntN(streamId, EVM.FAILURE_INDEX[spec.failureType] or 0, 3)
    streamWriteUInt8(streamId, math.floor(spec.failureSeverity * 255 + 0.5))
    streamWriteBool(streamId, spec.pullDirection > 0)
    streamWriteBool(streamId, spec.stallActive)
    streamWriteBool(streamId, spec.limpActive)
    streamWriteUInt8(streamId, math.floor(spec.batteryCharge * 255 + 0.5))
    streamWriteFloat32(streamId, spec.chargeEndHours)
end

function EVMSpec.readState(spec, streamId)
    spec.lastServiceOperatingTimeMs = streamReadFloat32(streamId) * 3600000
    spec.intervalHours = streamReadFloat32(streamId)
    spec.serviceEndHours = streamReadFloat32(streamId)
    spec.serviceMode = streamReadUIntN(streamId, 2)
    spec.failureType = EVM.FAILURES[streamReadUIntN(streamId, 3)] or ""
    spec.failureSeverity = streamReadUInt8(streamId) / 255
    spec.pullDirection = streamReadBool(streamId) and 1 or -1
    spec.stallActive = streamReadBool(streamId)
    spec.limpActive = streamReadBool(streamId)
    spec.batteryCharge = streamReadUInt8(streamId) / 255
    spec.chargeEndHours = streamReadFloat32(streamId)
end

function EVMSpec:onReadStream(streamId, connection)
    EVMSpec.readState(self[EVMSpec.SPEC_TABLE], streamId)
end

function EVMSpec:onWriteStream(streamId, connection)
    EVMSpec.writeState(self[EVMSpec.SPEC_TABLE], streamId)
end

function EVMSpec:onReadUpdateStream(streamId, timestamp, connection)
    if connection:getIsServer() then
        if streamReadBool(streamId) then
            EVMSpec.readState(self[EVMSpec.SPEC_TABLE], streamId)
        end
    end
end

function EVMSpec:onWriteUpdateStream(streamId, connection, dirtyMask)
    if not connection:getIsServer() then
        local spec = self[EVMSpec.SPEC_TABLE]
        if streamWriteBool(streamId, bit32.band(dirtyMask, spec.dirtyFlag) ~= 0) then
            EVMSpec.writeState(spec, streamId)
        end
    end
end

function EVMSpec.getTimeScale()
    local mission = g_currentMission
    if mission.getEffectiveTimeScale ~= nil then
        return mission:getEffectiveTimeScale()
    end
    return mission.missionInfo.timeScale or 1
end

function EVMSpec.isInUse(vehicle)
    if vehicle.getIsMotorStarted ~= nil then
        return vehicle:getIsMotorStarted()
    end
    if vehicle.getIsTurnedOn ~= nil and vehicle:getIsTurnedOn() then
        return true
    end
    local root = vehicle.rootVehicle
    return root ~= nil and root ~= vehicle and root.getIsMotorStarted ~= nil and root:getIsMotorStarted() and math.abs(root:getLastSpeed()) > 1
end

function EVMSpec.serverTick(vehicle, dt)
    local spec = vehicle[EVMSpec.SPEC_TABLE]
    if spec == nil or vehicle.isDeleted then
        return
    end
    local now = g_time
    local hours = EVM.getAbsHours()

    if spec.serviceEndHours > 0 then
        if hours >= spec.serviceEndHours then
            EVM.finishService(vehicle)
        end
        return
    end

    if spec.limpActive and now >= spec.limpUntil then
        spec.limpActive = false
        vehicle:raiseDirtyFlags(spec.dirtyFlag)
    end

    if vehicle.spec_motorized ~= nil then
        EVMSpec.updateBattery(vehicle, spec, dt, hours)
        EVMSpec.updateStall(vehicle, spec, now)
    end

    EVMSpec.updateBreakdown(vehicle, spec, dt, now)
end

function EVMSpec.updateBattery(vehicle, spec, dt, hours)
    local running = vehicle:getIsMotorStarted()
    if spec.chargeEndHours > 0 then
        if hours >= spec.chargeEndHours then
            spec.chargeEndHours = 0
            spec.batteryCharge = 1
            spec.batterySyncCharge = 1
            if spec.failureType == "battery" then
                EVM.clearFailure(vehicle)
            end
            vehicle:raiseDirtyFlags(spec.dirtyFlag)
        end
        spec.wasRunning = running
        return
    end

    local capacity = EVM.getBatteryCapacity(vehicle)
    local gameHours = dt * EVMSpec.getTimeScale() / 3600000
    local current = -EVM.getElectricalLoad(vehicle)
    if running then
        local alternator = EVM.getAlternatorCurrent(vehicle)
        current = current + alternator
        if current > 0 then
            local acceptance = capacity * 0.3
            if spec.batteryCharge > 0.8 then
                acceptance = acceptance * EVM.clamp((1 - spec.batteryCharge) / 0.2, 0.02, 1)
            end
            current = math.min(current, acceptance)
        end
    end

    local charge = spec.batteryCharge + current * gameHours / capacity
    if running and not spec.wasRunning then
        charge = charge - EVM.BATTERY.crankAh / capacity
    end
    spec.wasRunning = running
    spec.batteryCharge = EVM.clamp(charge, 0, 1)

    if spec.failureType == "battery" then
        if spec.batteryCharge >= EVM.BATTERY.recoverCharge then
            EVM.clearFailure(vehicle)
        end
    elseif spec.failureType == "" and not running and spec.batteryCharge < EVM.getMinStartCharge() then
        EVM.setFailure(vehicle, "battery", 1)
    end

    if math.abs(spec.batteryCharge - spec.batterySyncCharge) >= 0.004 then
        spec.batterySyncCharge = spec.batteryCharge
        vehicle:raiseDirtyFlags(spec.dirtyFlag)
    end
end

function EVMSpec.updateStall(vehicle, spec, now)
    if spec.failureType ~= "engine" or EVM.getTier(spec.failureSeverity) == EVM.TIER_CRITICAL then
        if spec.stallActive then
            spec.stallActive = false
            vehicle:raiseDirtyFlags(spec.dirtyFlag)
        end
        return
    end
    if spec.stallActive then
        if now >= spec.stallUntil then
            spec.stallActive = false
            spec.nextStallTime = now + math.random(8000, 30000) * (1.3 - spec.failureSeverity)
            vehicle:raiseDirtyFlags(spec.dirtyFlag)
        end
    elseif vehicle:getIsMotorStarted() and now >= spec.nextStallTime then
        spec.stallActive = true
        spec.stallUntil = now + 2800 + spec.failureSeverity * 2200
        vehicle:stopMotor()
        vehicle:raiseDirtyFlags(spec.dirtyFlag)
    end
end

function EVMSpec.updateBreakdown(vehicle, spec, dt, now)
    if spec.failureType ~= "" or not EVMSpec.isInUse(vehicle) then
        return
    end
    spec.breakdownTimer = spec.breakdownTimer - dt
    if spec.breakdownTimer > 0 then
        return
    end
    spec.breakdownTimer = EVM.config.breakdownCheckInterval + math.random(0, 30000)
    if now < spec.nextBreakdownTime or now < EVM.nextGlobalBreakdownTime then
        return
    end

    local cfg = EVM.config
    local categoryName = EVM.getCategoryName(vehicle)
    local category = EVM.getCategory(vehicle)
    local damage = EVM.getDamage(vehicle)
    local remaining = EVM.getRemainingHours(vehicle)
    local used = 1 - EVM.clamp(remaining / math.max(1, spec.intervalHours), 0, 1)
    local wear = 0
    if used > 0.3 then
        wear = ((used - 0.3) / 0.7) ^ 2
    end

    local chance = cfg.breakdownBaseChance * category.breakdownMult * (0.2 + 0.8 * wear)
    if damage > cfg.breakdownMinDamage then
        chance = chance + (damage - cfg.breakdownMinDamage) * 0.07 * category.breakdownMult
    end
    if remaining <= 0 then
        chance = chance + cfg.breakdownOverdueChance * category.breakdownMult
    elseif remaining <= 3 then
        chance = chance + 0.015 * category.breakdownMult
    end
    chance = EVM.clamp(chance, 0, cfg.breakdownMaxChance)
    if math.random() > chance then
        return
    end

    local roll = math.random()
    local failure
    if vehicle.spec_motorized == nil then
        if roll < 0.6 then
            failure = "flatTire"
        elseif roll < 0.85 then
            failure = "hydraulicLeak"
        else
            failure = "brakeFault"
        end
    elseif categoryName == "harvester" then
        if roll < 0.25 then
            failure = "engine"
        elseif roll < 0.45 then
            failure = "flatTire"
        elseif roll < 0.65 then
            failure = "rpmLimit"
        elseif roll < 0.82 then
            failure = "hydraulicLeak"
        else
            failure = "brakeFault"
        end
    else
        if roll < 0.33 then
            failure = "engine"
        elseif roll < 0.56 then
            failure = "flatTire"
        elseif roll < 0.75 then
            failure = "rpmLimit"
        elseif roll < 0.9 then
            failure = "hydraulicLeak"
        else
            failure = "brakeFault"
        end
    end

    EVM.setFailure(vehicle, failure, damage + (remaining <= 0 and 0.35 or 0.15))
    EVM.nextGlobalBreakdownTime = now + 18 * 60 * 1000
    spec.nextBreakdownTime = now + 75 * 60 * 1000
end

function EVMSpec:onUpdate(dt, isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
    local spec = self[EVMSpec.SPEC_TABLE]
    if self.isServer and self.spec_motorized ~= nil and self == self.rootVehicle then
        EVMSpec.updateCollision(self, spec, dt)
    end
    if self.isClient and self == self.rootVehicle and self.getIsEntered ~= nil and self:getIsEntered() then
        spec.uiTimer = spec.uiTimer - dt
        if spec.uiTimer <= 0 then
            spec.uiTimer = 500
            EVMSpec.updateActionTexts(self, spec)
            EVMSpec.checkFailureWarning(self, spec)
        end
    end
end

function EVMSpec.updateCollision(vehicle, spec, dt)
    local now = g_time
    if spec.serviceEndHours > 0 or vehicle.getIsControlled == nil or not vehicle:getIsControlled() then
        spec.colGraceUntil = nil
        return
    end
    local x, _, z = getWorldTranslation(vehicle.rootNode)
    if spec.colGraceUntil == nil or dt > 250 then
        spec.colGraceUntil = now + 2500
    end
    local speed = math.abs(vehicle.lastSpeedReal or 0) * 3600
    if spec.colLastX ~= nil and dt > 0 then
        local jump = MathUtil.vector2Length(x - spec.colLastX, z - spec.colLastZ) / (dt / 1000) * 3.6
        if jump > 120 then
            spec.colGraceUntil = now + 1500
        end
    end
    spec.colLastX, spec.colLastZ = x, z

    if now < spec.colGraceUntil or speed > 180 then
        spec.colPeak = speed
        spec.colPeakTime = now
        return
    end

    if spec.colPeak == nil or speed >= spec.colPeak or now - spec.colPeakTime > 700 then
        spec.colPeak = speed
        spec.colPeakTime = now
    end

    local peak = spec.colPeak
    local drop = peak - speed
    local decel = drop / math.max((now - spec.colPeakTime) / 1000, dt / 1000, 0.016)
    local braking = false
    local drivable = vehicle.spec_drivable
    if drivable ~= nil then
        braking = (drivable.axisForward or 0) < -0.25 or drivable.doHandbrake == true
    end
    local decelLimit = braking and 110 or 50

    local impact = peak >= 7 and drop >= math.max(3, peak * 0.4) and decel >= decelLimit

    if impact and now >= (spec.colCooldownUntil or 0) then
        local speedFactor = EVM.clamp((math.min(peak, 80) - 5) / 40, 0.1, 1)
        local dropFactor = EVM.clamp(drop / 30, 0.1, 1)
        local impulseFactor = EVM.clamp(decel / 120, 0.25, 1.15)
        local damage = speedFactor * dropFactor * impulseFactor * 0.1
        spec.colCooldownUntil = now + 1500
        spec.colPeak = speed
        spec.colPeakTime = now
        if damage > 0.0005 and vehicle.setDamageAmount ~= nil then
            vehicle:setDamageAmount(EVM.clamp(EVM.getDamage(vehicle) + damage, 0, 1), true)
        end
    end
end

function EVMSpec.getFailureKey(vehicle)
    for _, target in ipairs(EVM.getTargets(vehicle)) do
        local spec = target[EVMSpec.SPEC_TABLE]
        if spec.failureType ~= "" then
            return spec.failureType
        end
    end
    return ""
end

function EVMSpec.checkFailureWarning(vehicle, spec)
    local key = EVMSpec.getFailureKey(vehicle)
    if key ~= spec.lastFailureKey then
        spec.lastFailureKey = key
        if key ~= "" then
            g_currentMission:showBlinkingWarning(EVM.getFailureText(key), 4000)
        end
    end
end

function EVMSpec:onEnterVehicle(isControlling)
    local spec = self[EVMSpec.SPEC_TABLE]
    spec.lastFailureKey = EVMSpec.getFailureKey(self)
    if not isControlling or self ~= self.rootVehicle then
        return
    end
    if spec.lastFailureKey ~= "" then
        g_currentMission:showBlinkingWarning(EVM.getFailureText(spec.lastFailureKey), 4000)
        return
    end
    local remaining = EVM.getRemainingHours(self)
    if remaining <= 0 then
        g_currentMission:showBlinkingWarning(EVM.getText("evm_msg_due"), 4000)
    elseif remaining <= 5 then
        g_currentMission:showBlinkingWarning(EVM.getText("evm_msg_soon", remaining), 4000)
    end
end

function EVMSpec:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if not self.isClient then
        return
    end
    local spec = self[EVMSpec.SPEC_TABLE]
    self:clearActionEventsTable(spec.actionEvents)
    if self ~= self.rootVehicle or not isActiveForInputIgnoreSelection then
        return
    end

    local _, quickFixId = self:addActionEvent(spec.actionEvents, InputAction.EVM_QUICK_FIX, self, EVMSpec.actionQuickFix, false, true, false, true, nil)
    local _, limpId = self:addActionEvent(spec.actionEvents, InputAction.EVM_LIMP_HOME, self, EVMSpec.actionLimpHome, false, true, false, true, nil)
    local _, hudId = self:addActionEvent(spec.actionEvents, InputAction.EVM_HUD_EDIT, self, EVMSpec.actionHudEdit, false, true, false, true, nil)
    spec.quickFixActionId = quickFixId
    spec.limpActionId = limpId
    if hudId ~= nil then
        g_inputBinding:setActionEventTextPriority(hudId, GS_PRIO_NORMAL)
        g_inputBinding:setActionEventTextVisibility(hudId, true)
        g_inputBinding:setActionEventText(hudId, EVM.getText("input_EVM_HUD_EDIT"))
    end
    EVMSpec.updateActionTexts(self, spec)
end

function EVMSpec.updateActionTexts(vehicle, spec)
    if spec.quickFixActionId ~= nil then
        local target = EVM.findFailedVehicle(vehicle, EVM.canQuickFix)
        local visible = target ~= nil
        g_inputBinding:setActionEventActive(spec.quickFixActionId, visible)
        g_inputBinding:setActionEventTextVisibility(spec.quickFixActionId, visible)
        if visible then
            local fix = EVM.QUICK_FIX[target[EVMSpec.SPEC_TABLE].failureType]
            g_inputBinding:setActionEventText(spec.quickFixActionId, EVM.getText("evm_action_quickFix", EVM.getText(fix.label), g_i18n:formatMoney(fix.cost, 0, true, true)))
            g_inputBinding:setActionEventTextPriority(spec.quickFixActionId, GS_PRIO_HIGH)
        end
    end
    if spec.limpActionId ~= nil then
        local visible = EVM.findFailedVehicle(vehicle, EVM.canLimpHome) ~= nil
        g_inputBinding:setActionEventActive(spec.limpActionId, visible)
        g_inputBinding:setActionEventTextVisibility(spec.limpActionId, visible)
        if visible then
            g_inputBinding:setActionEventText(spec.limpActionId, EVM.getText("evm_action_limpHome", math.floor(EVM.LIMP_HOME_MS / 60000)))
            g_inputBinding:setActionEventTextPriority(spec.limpActionId, GS_PRIO_HIGH)
        end
    end
end

function EVMSpec.actionQuickFix(self, actionName, inputValue)
    EVMRequestEvent.sendEvent(self, EVM.REQUEST_QUICK_FIX, 0)
end

function EVMSpec.actionLimpHome(self, actionName, inputValue)
    EVMRequestEvent.sendEvent(self, EVM.REQUEST_LIMP_HOME, 0)
end

function EVMSpec.actionHudEdit(self, actionName, inputValue)
    EVM.setHudEditMode(not EVM.hudEditMode)
end

function EVMSpec:onDraw(isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
    if self == self.rootVehicle and self.getIsEntered ~= nil and self:getIsEntered() then
        EVM.drawHud(self)
    end
end

function EVMSpec.getBlockReason(vehicle)
    local spec = vehicle[EVMSpec.SPEC_TABLE]
    if spec.serviceEndHours > 0 then
        return EVM.getText("evm_warning_inService")
    end
    if spec.failureType == "battery" then
        return EVM.getText("evm_failure_battery")
    end
    if spec.failureType == "engine" and (spec.stallActive or EVM.getTier(spec.failureSeverity) == EVM.TIER_CRITICAL) then
        return EVM.getText("evm_failure_engine")
    end
    return nil
end

function EVMSpec:getCanMotorRun(superFunc)
    if EVMSpec.getBlockReason(self) ~= nil then
        return false
    end
    return superFunc(self)
end

function EVMSpec:getMotorNotAllowedWarning(superFunc)
    local reason = EVMSpec.getBlockReason(self)
    if reason ~= nil then
        return reason
    end
    return superFunc(self)
end

function EVMSpec:getIsEnterable(superFunc)
    if self[EVMSpec.SPEC_TABLE].serviceEndHours > 0 then
        return false
    end
    return superFunc(self)
end

function EVMSpec:getCanBeTurnedOn(superFunc)
    if self[EVMSpec.SPEC_TABLE].serviceEndHours > 0 then
        return false
    end
    return superFunc(self)
end

function EVMSpec:updateVehiclePhysics(superFunc, axisForward, axisSide, doHandbrake, dt)
    local forwardCap = 1
    local brakeFactor = 1
    local pull = 0
    local speedCap = math.huge
    local pullSpeed = 3

    for _, target in ipairs(EVM.getTargets(self)) do
        local spec = target[EVMSpec.SPEC_TABLE]
        local failure = spec.failureType
        if failure ~= "" and failure ~= "battery" and failure ~= "engine" then
            local severity = spec.failureSeverity
            if spec.limpActive then
                severity = severity * 0.5
            end
            if failure == "flatTire" then
                forwardCap = math.min(forwardCap, EVM.clamp(0.72 - severity * 0.32, 0.32, 0.72))
                pull = pull + spec.pullDirection * (0.06 + severity * 0.14)
                speedCap = math.min(speedCap, 25)
            elseif failure == "rpmLimit" then
                forwardCap = math.min(forwardCap, 0.45)
                speedCap = math.min(speedCap, 18)
            elseif failure == "hydraulicLeak" then
                forwardCap = math.min(forwardCap, EVM.clamp(0.82 - severity * 0.32, 0.35, 0.82))
            elseif failure == "brakeFault" then
                brakeFactor = math.min(brakeFactor, EVM.clamp(0.48 - severity * 0.28, 0.12, 0.48))
                pull = pull + spec.pullDirection * (0.04 + severity * 0.1)
                pullSpeed = math.max(pullSpeed, 8)
            end
        end
    end

    if forwardCap < 1 or brakeFactor < 1 or pull ~= 0 or speedCap < math.huge then
        local speed = self:getLastSpeed()
        if axisForward > forwardCap then
            axisForward = forwardCap
        end
        if speed > speedCap and axisForward > 0 then
            axisForward = 0
        end
        if axisForward < 0 then
            axisForward = axisForward * brakeFactor
        end
        if speed > pullSpeed then
            axisSide = EVM.clamp(axisSide + pull, -1, 1)
        end
    end

    return superFunc(self, axisForward, axisSide, doHandbrake, dt)
end

function EVMSpec:getRepairPrice(superFunc)
    return 0
end

function EVMSpec:repairVehicle(superFunc, ...)
    if self.isClient and g_currentMission ~= nil and g_currentMission.hud ~= nil and g_currentMission:getFarmId() == self:getOwnerFarmId() then
        g_currentMission:showBlinkingWarning(EVM.getText("evm_warning_useService"), 4000)
    end
end

function EVMSpec:getSellPrice(superFunc)
    local storeItem = g_storeManager:getItemByXMLFilename(self.configFileName)
    if storeItem == nil or Vehicle.calculateSellPrice == nil or Wearable.calculateRepairPrice == nil then
        return superFunc(self)
    end
    local price = self:getPrice()
    local repairPrice = Wearable.calculateRepairPrice(price, EVM.getDamage(self))
    return Vehicle.calculateSellPrice(storeItem, self.age, self.operatingTime, price, repairPrice, self:getRepaintPrice())
end

function EVMSpec:showInfo(superFunc, box)
    local spec = self[EVMSpec.SPEC_TABLE]
    if spec.serviceEndHours > 0 then
        local hours, minutes = EVM.formatHours(EVM.getServiceRemainingHours(self))
        box:addLine(EVM.getText("evm_info_service"), EVM.getText("evm_info_serviceRunning", hours, minutes))
    else
        local remaining = EVM.getRemainingHours(self)
        if remaining <= 0 then
            box:addLine(EVM.getText("evm_info_service"), EVM.getText("evm_hud_due"))
        else
            box:addLine(EVM.getText("evm_info_service"), EVM.getText("evm_info_remaining", remaining))
        end
    end
    if spec.failureType ~= "" then
        box:addLine(EVM.getText("evm_info_failure"), EVM.getFailureText(spec.failureType))
    end
    superFunc(self, box)
end
