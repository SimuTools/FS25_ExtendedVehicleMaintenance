EVMServiceDialog = {}
local EVMServiceDialog_mt = Class(EVMServiceDialog, YesNoDialog)

local function setElementText(element, text)
    if element ~= nil then
        element:setText(text)
    end
end

function EVMServiceDialog.new(target, customMt)
    local self = YesNoDialog.new(target, customMt or EVMServiceDialog_mt)
    self.vehicle = nil
    self.serviceMode = EVM.MODE_WORKSHOP
    return self
end

function EVMServiceDialog.register()
    EVMServiceDialog.INSTANCE = EVMServiceDialog.new()
    g_gui:loadGui(EVM.MOD_DIR .. "gui/EVMServiceDialog.xml", "EVMServiceDialog", EVMServiceDialog.INSTANCE)
end

function EVMServiceDialog.show(vehicle)
    local dialog = EVMServiceDialog.INSTANCE
    if dialog == nil or vehicle == nil then
        return
    end
    if EVM.buildPlan(vehicle, EVM.MODE_WORKSHOP) == nil then
        g_currentMission:showBlinkingWarning(EVM.getText("evm_msg_nothingToDo"), 2500)
        return
    end
    dialog.vehicle = vehicle
    dialog.serviceMode = EVM.MODE_WORKSHOP
    g_gui:showDialog("EVMServiceDialog")
end

function EVMServiceDialog:onCreate()
    if self.yesButton ~= nil then
        self.yesButton.onClickCallback = self.onClickOk
        self.yesButton.target = self
    end
    if self.noButton ~= nil then
        self.noButton.onClickCallback = self.onClickBack
        self.noButton.target = self
    end
end

function EVMServiceDialog:onOpen()
    EVMServiceDialog:superClass().onOpen(self)
    if self.dialogTitleElement ~= nil then
        self.dialogTitleElement:setText(EVM.getText("evm_ui_title"))
    end
    if self.serviceModeElement ~= nil then
        self.serviceModeElement:setTexts({
            EVM.getText("evm_ui_mode_workshop"),
            EVM.getText("evm_ui_mode_technician"),
            EVM.getText("evm_ui_mode_self"),
        })
        self.serviceModeElement:setState(self.serviceMode, true)
    end
    self:updatePreview()
end

function EVMServiceDialog:update(dt)
    EVMServiceDialog:superClass().update(self, dt)
    if self.serviceModeElement ~= nil then
        local state = self.serviceModeElement:getState()
        if state ~= nil and state ~= self.serviceMode then
            self.serviceMode = EVM.clamp(state, EVM.MODE_WORKSHOP, EVM.MODE_SELF)
            self:updatePreview()
        end
    end
    if self.vehicle == nil or self.vehicle.isDeleted then
        self:close()
    end
end

function EVMServiceDialog:updatePreview()
    local plan = self.vehicle ~= nil and not self.vehicle.isDeleted and EVM.buildPlan(self.vehicle, self.serviceMode) or nil
    if plan == nil then
        setElementText(self.vehicleValueText, "-")
        setElementText(self.damageValueText, "-")
        setElementText(self.costValueText, "-")
        setElementText(self.durationValueText, "-")
        setElementText(self.optionValueText, "-")
        return
    end

    local name = EVM.getVehicleName(self.vehicle)
    if #plan.entries > 1 then
        name = string.format("%s (+%d)", name, #plan.entries - 1)
    end
    local hours, minutes = EVM.formatHours(plan.hours)
    local option = EVM.getText(self.serviceMode == EVM.MODE_TECHNICIAN and "evm_ui_mode_technician" or (self.serviceMode == EVM.MODE_SELF and "evm_ui_mode_self" or "evm_ui_mode_workshop"))
    local quality = EVM.getQuality(self.serviceMode)
    if quality < 0.999 then
        option = string.format("%s (%d %%)", option, math.floor(quality * 100 + 0.5))
    end
    if self.serviceMode == EVM.MODE_SELF and plan.hasCritical then
        option = EVM.getText("evm_msg_criticalNoSelf")
    end

    setElementText(self.vehicleValueText, name)
    setElementText(self.damageValueText, string.format("%d %%", math.floor(plan.damage * 100 + 0.5)))
    setElementText(self.costValueText, g_i18n:formatMoney(plan.cost, 0, true, true))
    setElementText(self.durationValueText, string.format("%d:%02d h", hours, minutes))
    setElementText(self.optionValueText, option)
    if self.yesButton ~= nil then
        self.yesButton:setDisabled(self.serviceMode == EVM.MODE_SELF and plan.hasCritical)
    end
end

function EVMServiceDialog:onClickOk()
    local vehicle = self.vehicle
    local mode = self.serviceMode
    self:close()
    if vehicle ~= nil and not vehicle.isDeleted then
        EVMRequestEvent.sendEvent(vehicle, EVM.REQUEST_SERVICE, mode)
    end
end

function EVMServiceDialog:onClickBack()
    self:close()
end

function EVMServiceDialog:onClose()
    EVMServiceDialog:superClass().onClose(self)
    self.vehicle = nil
end
