#!/usr/bin/env python3
"""Static contract checks for the shared target-frame aim/render path."""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
draw = (root / "Application/ESPOverlay/ESP/DrawESP.mm").read_text()

assert "class DSTargetFrameMemory final : public DSNativeAim::Memory" in draw
assert "DSTargetNativeAimMemory" not in draw
assert "TickNativeAimAssist(DSNativeAim::Memory &memory" in draw
assert "(void)controller.tick(memory," in draw
assert "TickNativeAimAssist(*memory," in draw

frame_begin = draw.index("DSTargetBeginFrame();")
frame_guard = draw.index("struct DSTargetFrameGuard", frame_begin)
frame_memory = draw.index("DSTargetFrameMemory frameMemory;", frame_guard)
aim_update = draw.index("NativeAimFrameUpdate aimUpdate", frame_memory)
frame_end = draw.index("DSTargetEndFrame();", frame_guard)
assert frame_begin < frame_guard < frame_memory < aim_update
assert "~DSTargetFrameGuard() { DSTargetEndFrame(); }" in draw[frame_guard:frame_end + 64]

point_select = draw.index("JuesheSelectAimPoint(skeleton, aimPart, boxRect, rayTarget)")
circle_gate = draw.index("DSNativeAim::TargetInsideCircle(", point_select)
target_publish = draw.index("aimUpdate.targetInRange = aimTargetInRange", circle_gate)
assert point_select < circle_gate < target_publish

print("AIM FRAME COHERENCE PASS: shared DSTarget frame memory; read/project/range/write ordering; same-frame rayTarget")
