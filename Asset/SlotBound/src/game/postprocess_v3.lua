local M = {}

-- "AAA Indie" Cinematic Shader
-- Features:
-- 1. Bloom (Glow): Adds a soft glow to bright pixels (magic/neon feel).
-- 2. Cinematic Color Grading: Deepens shadows (purple/blue) and warms highlights (gold).
-- 3. Rich Tone Mapping: Boosts contrast and saturation for a "popping" look.
-- Removed: Chromatic Aberration, Vignette, Grain (to avoid eye strain).

local shader = love.graphics.newShader[[
    extern vec2 screenSize;
    
    // Settings
    const float bloomThreshold = 0.6;
    const float bloomIntensity = 0.6;
    const float bloomSpread = 1.5;
    
    vec3 getBloom(Image tex, vec2 uv, vec2 pixelSize) {
        vec3 sum = vec3(0.0);
        // 4-tap box blur for bloom
        vec2 off = pixelSize * bloomSpread;
        
        sum += Texel(tex, uv + vec2(-off.x, -off.y)).rgb;
        sum += Texel(tex, uv + vec2( off.x, -off.y)).rgb;
        sum += Texel(tex, uv + vec2(-off.x,  off.y)).rgb;
        sum += Texel(tex, uv + vec2( off.x,  off.y)).rgb;
        
        sum *= 0.25;
        
        // High-pass filter (only bright things glow)
        float brightness = max(sum.r, max(sum.g, sum.b));
        if (brightness < bloomThreshold) return vec3(0.0);
        
        return sum * bloomIntensity;
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
        vec4 source = Texel(tex, tc);
        vec3 rgb = source.rgb;
        
        // 1. Bloom (Glow)
        // Adds a soft light to bright areas
        vec2 pixelSize = 1.0 / screenSize;
        rgb += getBloom(tex, tc, pixelSize);
        
        // 2. Cinematic Color Grading
        // Convert to grayscale for luma
        float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
        
        // Shadow Tint (Deep Purple/Blue - fits the slot theme)
        vec3 shadowTint = vec3(0.02, 0.0, 0.05);
        // Highlight Tint (Warm Gold - fits the coin/rich theme)
        vec3 highlightTint = vec3(0.05, 0.04, 0.0);
        
        // Apply tints based on luma
        rgb += mix(shadowTint, highlightTint, luma);
        
        // 3. Contrast & Saturation Boost
        // Saturation
        rgb = mix(vec3(luma), rgb, 1.25);
        // Contrast (S-Curve)
        rgb = (rgb - 0.5) * 1.15 + 0.5;
        
        return vec4(rgb, source.a) * color;
    }
]]

function M.draw(canvas)
    local w, h = love.graphics.getDimensions()
    
    love.graphics.setShader(shader)
    shader:send('screenSize', {w, h})
    
    -- Draw the canvas to the screen with the shader applied
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(canvas, 0, 0)
    
    love.graphics.setShader()
end

return M
