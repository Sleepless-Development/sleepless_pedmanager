local Peds = require 'data'
local interact = GetResourceState('sleepless_interact'):find('start')

local DISABLE_HOMING_MISSILE_LOCKON = 434

---@param ped number
local function setPedUntargetable(ped)
    SetPedCanBeTargetted(ped, false)
    SetPedConfigFlag(ped, DISABLE_HOMING_MISSILE_LOCKON, true)
end

---@param resource string
---@return boolean
local function resourceStarted(resource)
    return GetResourceState(resource):find('start') ~= nil
end

--- `export` is resolved on `owner` because prompts records the invoking resource.
---@param options PromptEntry | PromptEntry[]
---@param owner string
---@return PromptEntry | PromptEntry[]
local function bindPromptExports(options, owner)
    if type(options) ~= 'table' then
        return options
    end

    local single = table.type(options) == 'hash' and options.label ~= nil
    local list = single and { options } or options
    local bound = {}

    for i = 1, #list do
        local option = list[i]
        if type(option) == 'table' and option.export and not option.onSelect then
            local exportName = option.export
            local copy = {}
            for key, value in pairs(option) do
                copy[key] = value
            end
            copy.export = nil
            copy.onSelect = function(response)
                exports[owner][exportName](nil, response)
            end
            bound[i] = copy
        else
            bound[i] = option
        end
    end

    if single then
        return bound[1]
    end

    return bound
end

---@param data PedConfig
local function spawnPed(data)
    if not data.ped then
        local pedData = data
        local pedModel = data.model

        lib.requestModel(pedModel, 5000)

        local coords = pedData.coords
        data.ped = CreatePed(5, pedModel, coords.x, coords.y, coords.z, coords.w, false, false)
        SetModelAsNoLongerNeeded(pedModel)

        lib.waitFor(function()
            if DoesEntityExist(data.ped) then return true end
        end)

        local currentPed = data.ped --[[@as number]]
        SetPedDefaultComponentVariation(currentPed)
        FreezeEntityPosition(currentPed, true)
        SetEntityInvincible(currentPed, true)
        SetBlockingOfNonTemporaryEvents(currentPed, true)
        SetPedFleeAttributes(currentPed, 0, false)
        setPedUntargetable(currentPed)

        if pedData.targetOptions then
            exports.ox_target:addLocalEntity(currentPed, pedData.targetOptions)
        end

        if interact and pedData.interactOptions then
            exports.sleepless_interact:addLocalEntity(currentPed, pedData.interactOptions)
        end

        if pedData.promptOptions and resourceStarted('sleepless_prompts') then
            exports.sleepless_prompts:addLocalEntity(
                currentPed,
                bindPromptExports(pedData.promptOptions, pedData.resource),
                pedData.promptSettings
            )
        end

        if pedData.animation then
            ClearPedTasksImmediately(currentPed)
            local dict = pedData.animation.dict
            local ownsPin = not HasAnimDictLoaded(dict)
            if ownsPin then
                lib.requestAnimDict(dict, 5000)
            end
            if HasAnimDictLoaded(dict) then
                TaskPlayAnim(currentPed, dict, pedData.animation.anim, 3.0, -8, -1, pedData.animation.flag,
                    0, false, false, false)
            end
            if ownsPin then
                RemoveAnimDict(dict)
            end
        end

        if pedData.scenario then
            ClearPedTasksImmediately(currentPed)
            TaskStartScenarioInPlace(currentPed, pedData.scenario, 0, false)
        end


        local propData = pedData.prop
        if propData then
            if type(propData.propModel) == "string" then
                pedData.prop.propModel = joaat(propData.propModel)
                propData.propModel = pedData.prop.propModel
            end
            lib.requestModel(propData.propModel, 5000)

            ---@diagnostic disable-next-line: param-type-mismatch
            local prop = CreateObject(propData.propModel, GetEntityCoords(currentPed), 0, 0, 1, false, false)
            pedData.prop.entity = prop

            SetModelAsNoLongerNeeded(propData.propModel)

            if type(propData.bone) == "string" then
                pedData.prop.bone = GetEntityBoneIndexByName(currentPed, pedData.prop.bone --[[@as string]])
                propData.bone = pedData.prop.bone
            end

            AttachEntityToEntity(
                prop,
                currentPed,
                GetPedBoneIndex(currentPed, propData?.bone --[[@as number]] or 28422),
                propData?.rot?.x or 0.0,
                propData?.rot?.y or 0.0,
                propData?.rot?.z or 0.0,
                propData?.pos?.x or 0.0,
                propData?.pos?.y or 0.0,
                propData?.pos?.z or 0.0,
                true, true, false, true, 0, true
            )
        end

        if pedData.onSpawn then
            pedData.onSpawn(data.ped)
        end

        if DoesEntityExist(currentPed) then
            setPedUntargetable(currentPed)
        end
    end
end

---@param data PedConfig
local function dismissPed(data)
    if data.onDespawn then
        data.onDespawn(data.ped)
    end

    if data?.prop?.entity then
        DeleteEntity(data.prop.entity)
        data.prop.entity = nil
    end

    if DoesEntityExist(data.ped) then
        if data.targetOptions then
            exports.ox_target:removeLocalEntity(data.ped)
        end
        if data.interactOptions then
            exports.sleepless_interact:removeLocalEntity(data.ped)
        end
        if data.promptOptions and resourceStarted('sleepless_prompts') then
            exports.sleepless_prompts:removeLocalEntity(data.ped)
        end
        DeleteEntity(data.ped)
    end

    data.ped = nil
end

---@param value vector4 | vector3 | { x: number, y: number, z: number, w?: number, heading?: number } | number[]
---@param heading? number
---@return vector4
local function toVector4(value, heading)
    local valueType = type(value)

    if valueType == 'vector4' then
        return value
    end

    if valueType == 'vector3' then
        return vector4(value.x, value.y, value.z, (heading or 0.0) + 0.0)
    end

    assert(valueType == 'table', ('pedmanager expected coords, but got %s'):format(valueType))

    local x = value.x ~= nil and value.x or value[1]
    local y = value.y ~= nil and value.y or value[2]
    local z = value.z ~= nil and value.z or value[3]
    local w = value.w

    if w == nil then w = value.heading end
    if w == nil then w = value[4] end
    if w == nil then w = heading or 0.0 end

    assert(x ~= nil and y ~= nil and z ~= nil, 'pedmanager expected coords with x, y, and z')

    return vector4(x + 0.0, y + 0.0, z + 0.0, w + 0.0)
end

---@param coords vector4 | vector3 | table
---@param heading? number
---@return vector4[]
local function normalizeCoords(coords, heading)
    local coordType = type(coords)
    local single = coordType == 'vector4' or coordType == 'vector3'

    if not single and coordType == 'table' then
        single = (coords.x ~= nil and coords.y ~= nil and coords.z ~= nil)
            or (type(coords[1]) == 'number' and type(coords[2]) == 'number' and type(coords[3]) == 'number')
    end

    if single then
        return { toVector4(coords, heading) }
    end

    assert(coordType == 'table', ('pedmanager expected a vector4 or array of coords, but got %s'):format(coordType))

    local list = {}

    for i = 1, #coords do
        list[i] = toVector4(coords[i], heading)
    end

    assert(#list > 0, 'pedmanager expected at least one coord')

    return list
end

---@param data PedConfig
local function addPed(data)
    data.resource = GetInvokingResource() or 'sleepless_pedmanager'

    local coords = normalizeCoords(data.coords, data.heading)
    local points = {}

    for i = 1, #coords do
        local pedData = lib.table.clone(data)
        pedData.coords = coords[i]

        local point = lib.points.new({
            coords = pedData.coords.xyz,
            distance = pedData.renderDistance,
        })

        function point:onEnter()
            spawnPed(pedData)
        end

        function point:onExit()
            dismissPed(pedData)
            lib.hideContext()
        end

        RegisterNetEvent('onResourceStop', function(resourceName)
            if data.resource == resourceName or resourceName == GetCurrentResourceName() then
                dismissPed(pedData)
                point:remove()
            end
        end)

        points[i] = point
    end

    return #points == 1 and points[1] or points
end

exports('addPed', addPed)

CreateThread(function()
    for i = 1, #Peds do
        addPed(Peds[i])
    end
end)
