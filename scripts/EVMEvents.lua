EVMRequestEvent = {}
local EVMRequestEvent_mt = Class(EVMRequestEvent, Event)

InitEventClass(EVMRequestEvent, "EVMRequestEvent")

function EVMRequestEvent.emptyNew()
    return Event.new(EVMRequestEvent_mt)
end

function EVMRequestEvent.new(vehicle, request, mode)
    local self = EVMRequestEvent.emptyNew()
    self.vehicle = vehicle
    self.request = request
    self.mode = mode
    return self
end

function EVMRequestEvent.sendEvent(vehicle, request, mode)
    if g_server ~= nil then
        EVM.handleRequest(vehicle, request, mode, nil)
    else
        g_client:getServerConnection():sendEvent(EVMRequestEvent.new(vehicle, request, mode))
    end
end

function EVMRequestEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.vehicle)
    streamWriteUIntN(streamId, self.request, 3)
    streamWriteUIntN(streamId, self.mode, 2)
end

function EVMRequestEvent:readStream(streamId, connection)
    self.vehicle = NetworkUtil.readNodeObject(streamId)
    self.request = streamReadUIntN(streamId, 3)
    self.mode = streamReadUIntN(streamId, 2)
    self:run(connection)
end

function EVMRequestEvent:run(connection)
    if not connection:getIsServer() and self.vehicle ~= nil and self.vehicle:getIsSynchronized() then
        EVM.handleRequest(self.vehicle, self.request, self.mode, connection)
    end
end

EVMMessageEvent = {}
local EVMMessageEvent_mt = Class(EVMMessageEvent, Event)

InitEventClass(EVMMessageEvent, "EVMMessageEvent")

function EVMMessageEvent.emptyNew()
    return Event.new(EVMMessageEvent_mt)
end

function EVMMessageEvent.new(key, value)
    local self = EVMMessageEvent.emptyNew()
    self.key = key
    self.value = value or 0
    return self
end

function EVMMessageEvent:writeStream(streamId, connection)
    streamWriteString(streamId, self.key)
    streamWriteInt32(streamId, self.value)
end

function EVMMessageEvent:readStream(streamId, connection)
    self.key = streamReadString(streamId)
    self.value = streamReadInt32(streamId)
    self:run(connection)
end

function EVMMessageEvent:run(connection)
    EVMMessageEvent.show(self.key, self.value)
end

function EVMMessageEvent.show(key, value)
    if g_currentMission == nil or key == nil or not g_i18n:hasText(key) then
        return
    end
    local text = g_i18n:getText(key)
    if string.find(text, "%%") ~= nil then
        if key == "evm_msg_serviceStarted" then
            text = string.format(text, math.floor((value or 0) / 60), (value or 0) % 60)
        else
            text = string.format(text, value or 0)
        end
    end
    g_currentMission:showBlinkingWarning(text, 3500)
end
