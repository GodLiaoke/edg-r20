// Included by run_direct_memory_tests.py around the production backend slice.
#include "DSMemory.h"
#include "DOPMemoryCore.h"
#include <algorithm>
#include <atomic>
#include <cassert>
#include <chrono>
#include <cstdio>
#include <cstdarg>
#include <cstring>
#include <future>
#include <mutex>
#include <shared_mutex>
#include <thread>
#include <unistd.h>
#include <vector>
#include <condition_variable>
#define koffsetof(type, field) offset_##type##_##field
constexpr uint64_t offset_proc_pid=1, offset_task_map=2, offset_vm_map_pmap=3, offset_pmap_ttep=4;
constexpr uint32_t PROC_PIDTBSDINFO=1, PROC_PIDREGIONINFO=2, VM_PROT_READ=1, VM_PROT_EXECUTE=4;
constexpr uint32_t MH_MAGIC_64=0xfeedfacf, MH_EXECUTE=2, CPU_TYPE_ARM64=0x100000c;
struct proc_bsdinfo { uint64_t pbi_start_tvsec, pbi_start_tvusec; };
struct proc_regioninfo { uint64_t pri_address, pri_size; uint32_t pri_protection; };
struct mach_header_64 { uint32_t magic,cputype,cpusubtype,filetype,ncmds,sizeofcmds,flags,reserved; };
constexpr uint64_t fixtureBase=0x100000000, fixtureProc=0x2000, fixtureTask=0x3000, fixtureMap=0x4000, fixturePmap=0x5000;
std::atomic<uint64_t> fixtureRoot{0x6000}, fixtureStart{42}, fixtureMapValue{fixtureMap};
std::atomic<bool> fixtureAlive{true}, fixtureFail{false};
std::atomic<uint64_t> fixtureTaskQueries{0}, fixtureReads{0}, fixtureWrites{0};
thread_local bool fixtureBlock=false;
std::mutex fixtureGate;
std::condition_variable fixtureGateCV;
bool fixtureEntered=false, fixtureRelease=false;
bool fixtureSelfMode=false;
uint64_t proc_task(uint64_t proc) { ++fixtureTaskQueries; return proc==fixtureProc ? fixtureTask : 0; }
uint64_t proc_find(pid_t) { return fixtureProc; }
uint64_t kread_ptr(uint64_t addr) {
 if(addr==fixtureTask+offset_task_map) return fixtureMapValue;
 if(addr==fixtureMap+offset_vm_map_pmap) return fixturePmap;
 return 0;
}
uint64_t kread64(uint64_t addr) { return addr==fixturePmap+offset_pmap_ttep ? fixtureRoot.load() : 0; }
uint32_t kread32(uint64_t) { return fixtureAlive ? 123 : 0; }
int proc_name(int, void* out, uint32_t n) { std::snprintf((char*)out,n,"Fixture");return 7; }
int proc_listallpids(void* out,int) { if(out) *(pid_t*)out=123;return 1; }
int proc_pidinfo(int pid,int kind,uint64_t cursor,void* out,int n) {
 if(pid!=123 || !fixtureAlive) return 0;
 if(kind==PROC_PIDTBSDINFO) { *(proc_bsdinfo*)out={fixtureStart.load(),0};return n; }
 if(kind==PROC_PIDREGIONINFO && cursor==0) { *(proc_regioninfo*)out={fixtureBase,16384,VM_PROT_READ|VM_PROT_EXECUTE};return n; }
 return 0;
}
int vreadbuf(uint64_t root,const void* addr,void* out,size_t n) {
 ++fixtureReads;
 if(fixtureBlock) {
  std::unique_lock<std::mutex> l(fixtureGate);fixtureEntered=true;fixtureGateCV.notify_all();
  fixtureGateCV.wait(l,[]{return fixtureRelease;});
 }
 if(root!=fixtureRoot.load()) return EFAULT;
 if(fixtureSelfMode) { std::memcpy(out,addr,n);return 0; }
 if(fixtureFail) { std::memset(out,0xab,n/2);return EIO; }
 if((uint64_t)addr==fixtureBase && n==sizeof(mach_header_64)) {
  *(mach_header_64*)out={MH_MAGIC_64,CPU_TYPE_ARM64,0,MH_EXECUTE,1,0,0,0};return 0;
 }
 std::memset(out,0x5a,n);return 0;
}
int vwritebuf(uint64_t root,const void* addr,const void* in,size_t n) {
 ++fixtureWrites;
 if(root!=fixtureRoot.load())return EFAULT;
 if(fixtureSelfMode)std::memcpy(const_cast<void*>(addr),in,n);
 return 0;
}
int proc_vreadbuf(uint64_t proc,const void* addr,void* out,size_t n) { return vreadbuf(proc==fixtureProc ? fixtureRoot.load() : 0,addr,out,n); }
int jbclient_dopamine_get_root() { return -1; }
int jbclient_initialize_primitives() { return 0; }
void DSDiagnosticsLog(const char*,const char*,...) {}
