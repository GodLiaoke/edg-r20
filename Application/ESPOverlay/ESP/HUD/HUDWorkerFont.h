#pragma once
#include "imgui_internal.h"

namespace hudfont {
inline ImFontConfig Config() {
    ImFontConfig config;
    config.FontDataOwnedByAtlas = false; // Embedded font bytes are not heap-owned.
    config.OversampleH = config.OversampleV = 1;
    config.PixelSnapH = true;
    config.SizePixels = 30.0f;
    config.EllipsisChar = (ImWchar)0x0085;
    config.GlyphOffset.y = 1.0f;
    return config;
}

// Standalone atlas: UI glyph loading and texture retirement must never alter
// a worker list or a published snapshot. Bake once before the queue starts.
inline bool Prepare(ImFontAtlas &atlas, ImDrawListSharedData &shared,
                    const ImDrawListSharedData &ui, const void *bytes, int length) {
    ImFontConfig config = Config();
    ImFont *font = atlas.AddFontFromMemoryTTF(const_cast<void *>(bytes), length,
        config.SizePixels, &config, atlas.GetGlyphRangesChineseFull());
    atlas.RendererHasTextures = false;
    if (!font || !atlas.Build() || !atlas.TexData || !atlas.TexData->Pixels) return false;
    font->Flags |= ImFontFlags_LockBakedSizes | ImFontFlags_NoLoadGlyphs;
    atlas.Locked = true;
    shared.TexUvWhitePixel = atlas.TexUvWhitePixel;
    shared.TexUvLines = atlas.Builder->TexUvLines;
    shared.TexUvCorners = atlas.Builder->TexUvCorners;
    shared.Font = font;
    shared.FontAtlas = &atlas;
    shared.FontSize = config.SizePixels;
    shared.FontScale = 1.0f;
    shared.CurveTessellationMaxError = ui.CurveTessellationMaxError;
    shared.SetCircleTessellationMaxError(ui.CircleTessellationMaxError);
    shared.ClipRectFullscreen = ImVec4(-FLT_MAX, -FLT_MAX, FLT_MAX, FLT_MAX);
    shared.InitialDrawFlags = ui.InitialDrawFlags;
    return true;
}

inline void ReleaseUploadedPixels(ImFontAtlas &atlas) {
    IM_ASSERT(atlas.TexData && atlas.TexData->Status == ImTextureStatus_OK);
    atlas.Locked = false;
    atlas.ClearTexData(); // GPU owns the immutable copy; glyph UVs remain valid.
    atlas.Locked = true;
}
} // namespace hudfont
