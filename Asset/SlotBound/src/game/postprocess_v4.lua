local M = {}

-- High Quality Pixel Art Shader (Clean, Sharp, No Blur)
-- Features:
-- 1. Subtle Color Grading (Cinematic Tone)
-- 2. Mild Vignette (Focus center)
-- 3. Very faint Film Grain (Texture/Anti-banding)
-- 4. No Bloom, No Aberration (To avoid eye strain and broken pixels)

local shaderCode = [[
    extern number time;
    
    // Settings
    const float VIGNETTE_INTENSITY = 0.15;
    const float VIGNETTE_ROUNDNESS = 0.5;
    const float GRAIN_INTENSITY = 0.02;
    const float CONTRAST = 1.0;
    const float SATURATION = 1.0;
    const float BRIGHTNESS = 1.0;
    
    // Random function for grain
    float random(vec2 st) {
        return fract(sin(dot(st.xy, vec2(12.9898,78.233))) * 43758.5453123);
    }

    // Color grading: Very subtle adjustment to unify tones
    vec3 colorGrade(vec3 color) {
        // Extremely subtle warm tint for a polished feel, but barely noticeable
        vec3 tint = vec3(1.01, 1.005, 1.0);
        return color * tint;
    }

    vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
        // 1. Sample the texture (Clean fetch)
        vec4 texColor = Texel(texture, texture_coords);
        vec3 rgb = texColor.rgb;

        // 2. Contrast & Brightness
        rgb = (rgb - 0.5) * CONTRAST + 0.5;
        rgb = rgb * BRIGHTNESS;

        // 3. Saturation
        float gray = dot(rgb, vec3(0.299, 0.587, 0.114));
        rgb = mix(vec3(gray), rgb, SATURATION);

        // 4. Color Grading (Subtle)
        rgb = colorGrade(rgb);

        // 5. Vignette (Soft edges)
        vec2 uv = texture_coords * (1.0 - texture_coords.yx);
        float vig = uv.x * uv.y * 15.0;
        vig = pow(vig, VIGNETTE_ROUNDNESS);
        rgb *= mix(1.0, vig, VIGNETTE_INTENSITY);

        // 6. Film Grain (Dithering)
        float noise = random(texture_coords + time * 0.1);
        rgb += (noise - 0.5) * GRAIN_INTENSITY;

        return vec4(rgb, texColor.a) * color;
    }
]]

local shader
local time = 0

function M.load()
    local ok, loaded = pcall(love.graphics.newShader, shaderCode)
    shader = (ok and loaded) or nil
end

function M.update(dt)
    time = time + dt
    -- Wrap to prevent GPU float32 precision loss after long play sessions.
    -- Grain noise only needs smooth variation, not absolute time.
    if time > 1000 then time = time % 1000 end
end

function M.draw(canvas)
    if not shader then M.load() end
    if not shader then
        love.graphics.setShader()
        love.graphics.setColor(1, 1, 1, 1)
        local oldFilterMin, oldFilterMag = canvas:getFilter()
        canvas:setFilter("nearest", "nearest")
        love.graphics.draw(canvas, 0, 0)
        canvas:setFilter(oldFilterMin, oldFilterMag)
        return
    end
    
    -- Send uniforms
    local okSend = pcall(shader.send, shader, "time", time)
    if not okSend then
        love.graphics.setShader()
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(canvas, 0, 0)
        return
    end
    
    love.graphics.setShader(shader)
    love.graphics.setColor(1, 1, 1, 1)
    
    -- Draw the canvas
    -- Use 'nearest' filter to keep pixels sharp if there's any scaling (though canvas should be 1:1)
    local oldFilterMin, oldFilterMag = canvas:getFilter()
    canvas:setFilter("nearest", "nearest")
    
    love.graphics.draw(canvas, 0, 0)
    
    canvas:setFilter(oldFilterMin, oldFilterMag)
    love.graphics.setShader()
end

return M
