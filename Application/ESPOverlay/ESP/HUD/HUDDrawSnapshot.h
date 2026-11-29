#pragma once
#include "imgui_threaded_rendering.h"
#include <cstdint>

namespace hudsnapshot {
// Render copies have their own buffers. ImDrawData::AddDrawList in this ImGui
// version also checks builder cursors; a buffer-only copy leaves those null or
// pointing into the producer. Validate output before rebasing to owned storage.
inline bool Seal(ImDrawList &list) {
    list._PopUnusedDrawCmd();
    const uint64_t vertices=static_cast<uint64_t>(list.VtxBuffer.Size);
    const uint64_t indices=static_cast<uint64_t>(list.IdxBuffer.Size);
    for (ImDrawCmd &cmd:list.CmdBuffer) {
        if (uint64_t(cmd.IdxOffset)+cmd.ElemCount>indices || cmd.VtxOffset>vertices) return false;
        for (unsigned i=0;i<cmd.ElemCount;++i)
            if (uint64_t(cmd.VtxOffset)+list.IdxBuffer[cmd.IdxOffset+i]>=vertices) return false;
        if (cmd.UserCallback && cmd.UserCallbackDataOffset!=-1 && cmd.UserCallbackDataSize>0) {
            if (cmd.UserCallbackDataOffset<0 ||
                uint64_t(cmd.UserCallbackDataOffset)+cmd.UserCallbackDataSize>
                    static_cast<uint64_t>(list._CallbacksDataBuf.Size)) return false;
            cmd.UserCallbackData=list._CallbacksDataBuf.Data+cmd.UserCallbackDataOffset;
        }
    }
    const unsigned offset=list.CmdBuffer.empty()?0:list.CmdBuffer.back().VtxOffset;
    const uint64_t current=(list.Flags&ImDrawListFlags_AllowVtxOffset)?vertices-offset:vertices;
    if (sizeof(ImDrawIdx)==2 && current>=65536) return false;
    list._VtxWritePtr=list.VtxBuffer.Size?list.VtxBuffer.Data+list.VtxBuffer.Size:nullptr;
    list._IdxWritePtr=list.IdxBuffer.Size?list.IdxBuffer.Data+list.IdxBuffer.Size:nullptr;
    list._VtxCurrentIdx=static_cast<unsigned>(current);
    return true;
}
inline bool Copy(ImDrawList &destination,const ImDrawList &source) {
    destination.CmdBuffer=source.CmdBuffer;
    destination.IdxBuffer=source.IdxBuffer;
    destination.VtxBuffer=source.VtxBuffer;
    destination._CallbacksDataBuf=source._CallbacksDataBuf;
    destination.Flags=source.Flags;
    return Seal(destination);
}
inline bool Snapshot(ImDrawDataSnapshot &snapshot,ImDrawData &source,double time) {
    snapshot.SnapUsingSwap(&source,time);
    snapshot.DrawData.TotalVtxCount=snapshot.DrawData.TotalIdxCount=0;
    for (int i=0;i<snapshot.DrawData.CmdLists.Size;++i) {
        auto &dst=*snapshot.DrawData.CmdLists[i];
        const auto &src=*source.CmdLists[i];
        // The upstream swap helper only transfers Cmd/Idx/Vtx buffers.
        dst.Flags=src.Flags;
        dst._CallbacksDataBuf=src._CallbacksDataBuf;
        if (!Seal(dst)) {snapshot.DrawData.Valid=false;return false;}
        snapshot.DrawData.TotalVtxCount+=dst.VtxBuffer.Size;
        snapshot.DrawData.TotalIdxCount+=dst.IdxBuffer.Size;
    }
#ifndef IMGUI_DISABLE_OBSOLETE_FUNCTIONS
    snapshot.DrawData.CmdListsCount=snapshot.DrawData.CmdLists.Size;
#endif
    return true;
}
} // namespace hudsnapshot
