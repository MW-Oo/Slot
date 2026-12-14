local M = {}

-- A "Polished Pixel Art" post-processing shader
-- Includes:
-- 1. Chromatic Aberration (Subtle lens fringe)
-- 2. Vignette (Focus center)
-- 3. Color Grading (Slight contrast/saturation boost)
-- 4. Scanlines (Very subtle, optional)

local shader = love.graphics.newShader[[
    extern vec2 screenSize;
    
    // Config
    const float aberrationStrength = 1.5; // Pixels of shift
    const float vignetteStrength = 0.35;
    const float vignetteSize = 0.65;
    const float contrast = 1.05;
    const float saturation = 1.1;
    const float brightness = 1.0;
    
    vec3 adjustContrast(vec3 color, float value) {
        return 0.5 + (color - 0.5) * value;
    }
    
    vec3 adjustSaturation(vec3 color, float value) {
        float gray = dot(color, vec3(0.299, 0.587, 0.114));
        return mix(vec3(gray), color, value);
    }

    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
        // 1. Chromatic Aberration
        // Shift Red and Blue channels slightly in opposite directions from center
        vec2 distFromCenter = tc - 0.5;
        
        // Calculate shift amount based on distance from center (more at edges)
        vec2 shift = distFromCenter * (aberrationStrength / screenSize);
        
        float r = Texel(tex, tc - shift).r;
        float g = Texel(tex, tc).g;
        float b = Texel(tex, tc + shift).b;
        float a = Texel(tex, tc).a;
        
        vec3 col = vec3(r, g, b);
        
        // 2. Color Grading
        col = col * brightness;
        col = adjustContrast(col, contrast);
        col = adjustSaturation(col, saturation);
        
        // 3. Vignette
        float len = length(distFromCenter);
        float vig = smoothstep(vignetteSize, vignetteSize - vignetteStrength, len);
        col *= vig;
        
        // 4. Subtle Scanlines (Optional, very faint)
        // float scanline = sin(sc.y * 0.5) * 0.04;
        // col -= scanline;

        return vec4(col, a) * color;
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
