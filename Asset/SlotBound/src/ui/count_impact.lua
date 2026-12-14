local M = {}

local function now()
    return (love.timer and love.timer.getTime and love.timer.getTime()) or 0
end

local function playTick(state, ui)
    local t = now()
    if t - (state.lastSoundT or -10) < 0.035 then return end
    local loaded = rawget(_G, 'loadedAssets')
    local baseSound = loaded and loaded.audio and loaded.audio.buttonHover
    if not (baseSound and baseSound.clone) then return end

    local source = baseSound:clone()
    local volume = (ui and ui.menuSettings and ui.menuSettings.sfxVolume) or 1.0
    if source.setVolume then source:setVolume(volume * 0.28) end
    if source.setPitch then source:setPitch(1.15 + 0.03 * ((state.serial or 0) % 2)) end
    source:play()
    state.sounds = state.sounds or {}
    state.sounds[#state.sounds + 1] = source
    state.lastSoundT = t

    local playing = {}
    for _, item in ipairs(state.sounds) do
        if item and item.isPlaying and item:isPlaying() then playing[#playing + 1] = item end
    end
    state.sounds = playing
end

function M.track(state, value, ui)
    if not state then return end
    local current = math.floor((tonumber(value) or 0) + 0.5)
    if state.value == nil then
        state.value = current
        return
    end
    if current ~= state.value then
        local delta = current - state.value
        state.value = current
        state.impactT = now()
        state.serial = (state.serial or 0) + 1
        if delta < 0 then
            state.damageT = state.impactT
            state.damageSerial = state.serial
        end
        playTick(state, ui)
    end
end

function M.getPunch(state)
    if not state then return 1, 1, 0 end
    local elapsed = now() - (state.impactT or -10)
    local impact = 0
    if elapsed >= 0 and elapsed < 0.09 then impact = math.exp(-32 * elapsed) end
    local dir = (((state.serial or 0) % 2) == 0) and -1 or 1
    return 1 + 0.18 * impact, 1 - 0.09 * impact, dir * 1.5 * impact
end

function M.getDamageSlice(state)
    if not state then return 0, 0 end
    local elapsed = now() - (state.damageT or -10)
    if elapsed < 0 or elapsed >= 0.28 then return 0, 0 end
    local u = elapsed / 0.28
    local alpha = (u < 0.18) and (u / 0.18) or (1 - ((u - 0.18) / 0.82))
    alpha = math.max(0, math.min(1, alpha))
    local offset = (((state.damageSerial or 0) % 2) == 0) and -1 or 1
    return alpha, offset
end

return M
