static std::shared_ptr<HUDESPRenderFrame> MakeFrame(ImDrawListSharedData &shared,int rectangles,uint64_t generation,bool offsets=false) {
    auto frame=std::make_shared<HUDESPRenderFrame>();
    frame->drawSnapshot=std::make_unique<ImDrawDataSnapshot>();
    frame->displaySize=ImVec2(1194,834);frame->sampleTime=10+generation/90.0;frame->generation=generation;
    frame->drawLists.emplace_back(std::make_unique<ImDrawList>(&shared));
    auto &list=*frame->drawLists.front();
    list._ResetForNewFrame();list._SetPixelDensity(1.f);
    if(offsets)list.Flags|=ImDrawListFlags_AllowVtxOffset;
    list.PushClipRect(ImVec2(0,0),frame->displaySize);
    for(int i=0;i<rectangles;++i)list.AddRectFilled(ImVec2(10+i%100,20),ImVec2(15+i%100,25),0xFFFFFFFF);
    list.PopClipRect();list._PopUnusedDrawCmd();
    ImDrawData staged;staged.Valid=true;staged.DisplaySize=frame->displaySize;staged.FramebufferScale=ImVec2(1,1);
    staged.CmdLists.push_back(&list);
#ifdef BASELINE
    frame->drawSnapshot->SnapUsingSwap(&staged,frame->sampleTime);
#else
    assert(hudsnapshot::Snapshot(*frame->drawSnapshot,staged,frame->sampleTime));
#endif
    return frame;
}
static void Submit(const std::shared_ptr<HUDESPRenderFrame> &frame,HUDESPProjectionSmoother *smoother=nullptr) {
    ImDrawData combined;combined.Valid=true;
    if(smoother) {
        for(auto &list:smoother->drawLists)combined.AddDrawList(list.get());
    } else {
        for(auto *list:frame->drawSnapshot->DrawData.CmdLists)combined.AddDrawList(list);
    }
    assert(combined.TotalVtxCount==frame->drawSnapshot->DrawData.CmdLists[0]->VtxBuffer.Size);
    assert(combined.TotalIdxCount==frame->drawSnapshot->DrawData.CmdLists[0]->IdxBuffer.Size);
}
static void Callback(const ImDrawList *,const ImDrawCmd *){}
int main(int argc,char **argv) {
    ImGui::CreateContext();
    {
        ImDrawListSharedData shared;
        auto frame=MakeFrame(shared,1,1);
        HUDESPProjectionSmoother smoother;
        if(argc>1 && std::string(argv[1])=="snapshot") {
            Submit(frame);
        } else {
            assert(HUDUpdateProjectionSmoother(smoother,{},frame,frame->sampleTime));
            Submit(frame,&smoother);
        }
#ifndef BASELINE
        std::shared_ptr<HUDESPRenderFrame> previous;
        for(unsigned i=2;i<1002;++i) {
            previous=frame;frame=MakeFrame(shared,i%7?20:0,i);
            assert(HUDUpdateProjectionSmoother(smoother,previous,frame,frame->sampleTime+0.005));
            Submit(frame,&smoother);Submit(frame);
        }
        std::cout<<"SNAPSHOT PASS: actual ImGui AddDrawList; 1000 empty/nonempty/reallocation cycles; smoothed and direct paths\n";
        frame=MakeFrame(shared,18000,1003,true);
        assert(frame->drawSnapshot->DrawData.TotalVtxCount==72000);
        assert(HUDUpdateProjectionSmoother(smoother,{},frame,frame->sampleTime));
        Submit(frame,&smoother);Submit(frame);
        std::cout<<"LARGE MESH PASS: 72000 vertices with 16-bit indices and per-command VtxOffset\n";
        for(unsigned i=0;i<100;++i) {
            auto &producer=*frame->drawLists.front();
            producer._ResetForNewFrame();producer._SetPixelDensity(1.f);producer.PushClipRect(ImVec2(0,0),frame->displaySize);
            for(unsigned j=0;j<i%31;++j)producer.AddRectFilled(ImVec2(1,1),ImVec2(2,2),0xFFFFFFFF);
            producer.PopClipRect();producer._PopUnusedDrawCmd();
            ImDrawData staged;staged.Valid=true;staged.CmdLists.push_back(&producer);
            ++frame->generation;frame->sampleTime+=1.0/90.0;
            assert(hudsnapshot::Snapshot(*frame->drawSnapshot,staged,frame->sampleTime));
            assert(HUDUpdateProjectionSmoother(smoother,{},frame,frame->sampleTime));
            Submit(frame,&smoother);Submit(frame);
        }
        std::cout<<"REUSE PASS: 100 buffer-swap cycles on the same producer, snapshot and smoother\n";

        ImDrawList source(&shared),copy(nullptr);
        source._ResetForNewFrame();source._SetPixelDensity(1.f);source.PushClipRect(ImVec2(0,0),ImVec2(100,100));
        source.AddRectFilled(ImVec2(1,1),ImVec2(2,2),0xFFFFFFFF);
        unsigned payload=0x12345678;
        source.AddCallback(Callback,&payload,sizeof(payload));
        source.PopClipRect();source._PopUnusedDrawCmd();
        assert(hudsnapshot::Copy(copy,source));
        bool callbackFound=false;
        for(const auto &cmd:copy.CmdBuffer)if(cmd.UserCallback) {
            callbackFound=true;assert(cmd.UserCallbackData!=&payload);
            assert(*static_cast<const unsigned*>(cmd.UserCallbackData)==payload);
            assert(cmd.UserCallbackData==copy._CallbacksDataBuf.Data+cmd.UserCallbackDataOffset);
        }
        assert(callbackFound);ImDrawData data;data.AddDrawList(&copy);
        copy.IdxBuffer[0]=65535;assert(!hudsnapshot::Seal(copy));
        assert(hudsnapshot::Copy(copy,source));copy.CmdBuffer[0].IdxOffset=1000000;
        assert(!hudsnapshot::Seal(copy));
        assert(hudsnapshot::Copy(copy,source));copy.CmdBuffer[0].VtxOffset=1000000;
        assert(!hudsnapshot::Seal(copy));
        std::cout<<"VALIDATION PASS: owned callback payload; bad index/count/vertex offsets rejected; ImGui assertions remain enabled\n";
#endif
    }
    ImGui::DestroyContext();
    return 0;
}
