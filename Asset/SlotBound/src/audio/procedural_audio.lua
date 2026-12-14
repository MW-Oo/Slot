local M = {}

local function generateCoinClink()
    local duration = 0.12
    local sampleRate = 44100
    local numSamples = math.floor(duration * sampleRate)
    local sd = love.sound.newSoundData(numSamples, sampleRate, 16, 1)
    for i = 0, numSamples - 1 do
        local t = i / sampleRate
        local env = math.exp(-45 * t)
        local noise = (math.random() * 2 - 1) * 0.08
        local wave = 0.6 * math.sin(2 * math.pi * 3200 * t) + 0.4 * math.sin(2 * math.pi * 4800 * t)
        local sample = env * (wave + noise)
        sd:setSample(i, sample)
    end
    local ok, src = pcall(love.audio.newSource, sd, 'static')
    if ok and src then return src end
    return nil
end

local function generateNormalWin()
    local duration = 0.35
    local sampleRate = 44100
    local numSamples = math.floor(duration * sampleRate)
    local sd = love.sound.newSoundData(numSamples, sampleRate, 16, 1)
    for i = 0, numSamples - 1 do
        local t = i / sampleRate
        local sample = 0
        if t < 0.08 then
            local env = math.exp(-22 * t)
            sample = env * math.sin(2 * math.pi * 523 * t) -- C5
        else
            local t2 = t - 0.08
            local env = math.exp(-14 * t2)
            -- Mix fundamental and octave for rich sound
            sample = env * (0.85 * math.sin(2 * math.pi * 659 * t2) + 0.15 * math.sin(2 * math.pi * 1318 * t2)) -- E5
        end
        sd:setSample(i, sample * 0.65)
    end
    local ok, src = pcall(love.audio.newSource, sd, 'static')
    if ok and src then return src end
    return nil
end

local function generateRareWin()
    local duration = 0.6
    local sampleRate = 44100
    local numSamples = math.floor(duration * sampleRate)
    local sd = love.sound.newSoundData(numSamples, sampleRate, 16, 1)
    local freqs = { 523, 659, 784, 1046 } -- C5, E5, G5, C6
    local noteSpacing = 0.08
    for i = 0, numSamples - 1 do
        local t = i / sampleRate
        local sample = 0
        for noteIdx = 1, #freqs do
            local noteStart = (noteIdx - 1) * noteSpacing
            if t >= noteStart then
                local dt = t - noteStart
                local env = math.exp(-12 * dt)
                local freq = freqs[noteIdx]
                local phase = 2 * math.pi * freq * dt
                -- Triangle wave with slight square harmonics
                local tri = math.abs((phase / math.pi) % 2 - 1) * 2 - 1
                local sq = math.sin(phase) >= 0 and 1 or -1
                sample = sample + env * (tri * 0.75 + sq * 0.1)
            end
        end
        sd:setSample(i, sample * 0.45)
    end
    local ok, src = pcall(love.audio.newSource, sd, 'static')
    if ok and src then return src end
    return nil
end

local function generateLegendWin()
    local duration = 1.3
    local sampleRate = 44100
    local numSamples = math.floor(duration * sampleRate)
    local sd = love.sound.newSoundData(numSamples, sampleRate, 16, 1)
    local freqs = { 523, 659, 784, 987, 1046, 1318, 1568, 2093 } -- C5 up to C7 major 7th arpeggio
    local noteSpacing = 0.06
    for i = 0, numSamples - 1 do
        local t = i / sampleRate
        local sample = 0
        
        -- 1. Bass drop
        local bassEnv = math.exp(-2.5 * t)
        local bassFreq = 120 - 75 * (t / duration)
        local bass = math.sin(2 * math.pi * bassFreq * t)
        sample = sample + bass * bassEnv * 0.6
        
        -- 2. Fanfare arpeggio
        for noteIdx = 1, #freqs do
            local noteStart = (noteIdx - 1) * noteSpacing
            if t >= noteStart then
                local dt = t - noteStart
                local env = math.exp(-7 * dt)
                local freq = freqs[noteIdx]
                local phase = 2 * math.pi * freq * dt
                local tri = math.abs((phase / math.pi) % 2 - 1) * 2 - 1
                local saw = ((phase / math.pi) % 2) - 1
                sample = sample + env * (tri * 0.55 + saw * 0.2)
            end
        end
        
        -- 3. Epic chord release (after notes complete)
        if t > 0.48 then
            local dt = t - 0.48
            local env = math.exp(-4 * dt)
            local f1 = 2093 + 12 * math.sin(2 * math.pi * 6 * dt) -- vibrato C7
            local f2 = 2637 + 12 * math.sin(2 * math.pi * 6 * dt + 2) -- vibrato E7
            local ch1 = math.sin(2 * math.pi * f1 * dt)
            local ch2 = math.sin(2 * math.pi * f2 * dt)
            sample = sample + env * (ch1 + ch2) * 0.3
        end
        
        sd:setSample(i, sample * 0.4)
    end
    local ok, src = pcall(love.audio.newSource, sd, 'static')
    if ok and src then return src end
    return nil
end

local function generatePrismWin()
    local duration = 1.7
    local sampleRate = 44100
    local numSamples = math.floor(duration * sampleRate)
    local sd = love.sound.newSoundData(numSamples, sampleRate, 16, 1)
    
    local bubbleFreqs = { 1046, 1175, 1318, 1568, 1760, 2093, 1760, 1568, 1318, 1175 }
    local spacing = 0.05
    
    for i = 0, numSamples - 1 do
        local t = i / sampleRate
        local sample = 0
        
        -- 1. Laser filter sweep
        local sweepPhase = (t * 2) % 1.0
        local freqStart = 2600 - 2100 * sweepPhase
        local laser = math.sin(2 * math.pi * freqStart * t)
        local laserEnv = math.exp(-1.4 * t)
        sample = sample + laser * laserEnv * 0.3
        
        -- 2. FM Synthesized Bubble Arpeggio (cycles up and down)
        for idx = 1, #bubbleFreqs * 3 do
            local noteIdx = ((idx - 1) % #bubbleFreqs) + 1
            local noteStart = (idx - 1) * spacing
            if t >= noteStart and t < noteStart + 0.15 then
                local dt = t - noteStart
                local env = math.max(0, 1 - dt / 0.15) * math.sin(dt * math.pi / 0.15)
                local freq = bubbleFreqs[noteIdx]
                -- FM synthesis: Modulator sweeps pitch
                local modulator = 3 * math.sin(2 * math.pi * 6 * dt)
                local carrier = math.sin(2 * math.pi * freq * dt + modulator)
                sample = sample + env * carrier * 0.35
            end
        end
        
        -- 3. Rainbow glitter noise
        local noiseEnv = math.exp(-3.5 * t) * (math.cos(2 * math.pi * 10 * t) * 0.4 + 0.6)
        local noise = (math.random() * 2 - 1) * noiseEnv * 0.12
        sample = sample + noise
        
        -- 4. Cosmic sub hum
        local sub = math.sin(2 * math.pi * 50 * t) * math.exp(-1.0 * t) * 0.4
        sample = sample + sub
        
        sd:setSample(i, sample * 0.42)
    end
    local ok, src = pcall(love.audio.newSource, sd, 'static')
    if ok and src then return src end
    return nil
end

function M.loadProceduralAudio(audioTable)
    if not love or not love.sound or not love.sound.newSoundData or not love.audio or not love.audio.newSource then
        return false
    end
    
    print("[procedural_audio] Generating custom synth sounds...")
    
    local normalWin = generateNormalWin()
    local rareWin = generateRareWin()
    local legendWin = generateLegendWin()
    local prismWin = generatePrismWin()
    local coinClink = generateCoinClink()
    
    if normalWin then audioTable.custom_win = normalWin end
    if rareWin then audioTable.custom_winrare = rareWin end
    if legendWin then audioTable.custom_winlegend = legendWin end
    if prismWin then audioTable.custom_winprism = prismWin end
    if coinClink then audioTable.coinClink = coinClink end
    
    print("[procedural_audio] Synthesized sounds successfully loaded.")
    return true
end

return M
