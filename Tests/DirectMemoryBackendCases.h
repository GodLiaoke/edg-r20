void prepare() {
 DSTargetReset();gReady=true;fixtureAlive=true;fixtureRoot=0x6000;fixtureStart=42;fixtureMapValue=fixtureMap;
 fixtureFail=false;assert(DSTargetAttach("Fixture"));
}
int main() {
 fixtureSelfMode=true;assert(SelfTest());fixtureSelfMode=false;
 puts("SELFTEST PASS: production read/write/restore on host scratch");
 prepare();
 uint64_t value=0;const uint64_t address=fixtureBase+0x100;
 fixtureTaskQueries=0;
 DSTargetBeginFrame();DSTargetBeginFrame();
 for(int i=0;i<1000;++i)assert(DSTargetRead(address,&value,sizeof(value))==0 && value==0x5a5a5a5a5a5a5a5aULL);
 DSTargetEndFrame();assert(fixtureTaskQueries==1);DSTargetEndFrame();
 assert(fixtureTaskQueries==2);
 fixtureTaskQueries=0;assert(DSTargetRead(address,&value,sizeof(value))==0);assert(fixtureTaskQueries==1);
 auto timing=DSTargetGetReadTiming();assert(timing.sampledReads>=15 && timing.sampledNanoseconds>0);
 puts("FRAME PASS: 1000 reads use 2 full structure walks; outside-frame reads revalidate; timing sampled");
 fixtureFail=true;value=~0ULL;assert(DSTargetRead(address,&value,sizeof(value))==EIO && value==0);fixtureFail=false;
 assert(DSTargetWrite(address,nullptr,8)==EINVAL);assert(DSTargetWrite(address,nullptr,0)==0);
 auto writes=fixtureWrites.load();assert(DSTargetWrite(address,&value,sizeof(value))==0 && fixtureWrites==writes+1);
 puts("TRANSFER PASS: partial failure cleared; null write rejected; valid write dispatched");
 DSTargetBeginFrame();fixtureAlive=false;value=~0ULL;assert(DSTargetRead(address,&value,8)==ESRCH && value==0);
 DSTargetEndFrame();assert(!DSTargetIsAttached());
 prepare();DSTargetBeginFrame();const auto old=DSTargetGetSnapshot().generation;
 DSTargetReset();assert(DSTargetAttach("Fixture"));assert(DSTargetGetSnapshot().generation!=old);
 assert(DSTargetRead(address,&value,8)==ESRCH);assert(DSTargetWrite(address,&value,8)==ESRCH);DSTargetEndFrame();
 prepare();DSTargetBeginFrame();fixtureRoot=0x7000;assert(DSTargetRead(address,&value,8)==ESRCH);DSTargetEndFrame();assert(!DSTargetIsAttached());
 prepare();fixtureStart=43;assert(DSTargetRead(address,&value,8)==ESRCH);DSTargetBeginFrame();DSTargetEndFrame();assert(!DSTargetIsAttached());
 prepare();DSTargetBeginFrame();fixtureMapValue=0x9000;assert(DSTargetWrite(address,&value,8)==ESRCH);
 DSTargetEndFrame();assert(!DSTargetIsAttached());
 puts("LIFETIME PASS: exit, PID reuse, reset/reattach, root/map changes rejected; old frames cannot switch targets");
 prepare();fixtureEntered=false;fixtureRelease=false;
 auto blocked=std::async(std::launch::async,[&]{fixtureBlock=true;uint64_t b;return DSTargetRead(address,&b,8);});
 {std::unique_lock<std::mutex> l(fixtureGate);assert(fixtureGateCV.wait_for(l,std::chrono::seconds(2),[]{return fixtureEntered;}));}
 auto parallel=std::async(std::launch::async,[&]{uint64_t b;return DSTargetRead(address,&b,8);});
 assert(parallel.wait_for(std::chrono::seconds(2))==std::future_status::ready && parallel.get()==0);
 auto reset=std::async(std::launch::async,[]{DSTargetReset();});
 assert(reset.wait_for(std::chrono::milliseconds(20))==std::future_status::timeout);
 {std::lock_guard<std::mutex> l(fixtureGate);fixtureRelease=true;}fixtureGateCV.notify_all();
 assert(blocked.get()==0);reset.get();assert(!DSTargetIsAttached());
 prepare();std::vector<std::future<bool>> frames;
 for(int t=0;t<4;++t)frames.push_back(std::async(std::launch::async,[&]{
  DSTargetBeginFrame();uint64_t b;bool ok=true;
  for(int i=0;i<200;++i)ok=ok && DSTargetRead(address,&b,8)==0;
  DSTargetEndFrame();return ok;
 }));
 for(auto &f:frames)assert(f.get());
 DSTargetBeginFrame();DSMemoryUnbind();assert(DSTargetRead(address,&value,8)==ESRCH);DSTargetEndFrame();assert(!DSMemoryIsReady());
 puts("CONCURRENCY PASS: readers overlap; reset drains active transfers; four independent frames; unbind invalidates");
 prepare();
 {std::unique_lock<std::shared_mutex> l(gLock);
  auto query=std::async(std::launch::async,[]{return DSMemoryIsReady() && DSTargetIsAttached() && DSTargetGetGeneration()>1;});
  assert(query.wait_for(std::chrono::seconds(2))==std::future_status::ready && query.get());
 }
 puts("RENDER STATUS PASS: ready/attached/generation getters do not wait for the target lock");
}
