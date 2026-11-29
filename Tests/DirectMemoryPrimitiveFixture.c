#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define min(a,b) ((a)<(b)?(a):(b))
#define koffsetof(type, field) offset_##type##_##field
enum { offset_task_map=2, offset_vm_map_pmap=3, offset_pmap_ttep=4 };
static uint64_t vm_real_kernel_page_size=4096;
static unsigned char memory[8*16384];
static int failPhysicalSlot=-1, procQueries=0;
static const uint64_t userBase=0x100000000, root=0x6000;
uint64_t proc_task(uint64_t proc) { ++procQueries;return proc==0x2000 ? 0x3000 : 0; }
uint64_t kread_ptr(uint64_t a) { return a==0x3002 ? 0x4000 : a==0x4003 ? 0x5000 : 0; }
uint64_t kread64(uint64_t a) { return a==0x5004 ? root : 0; }
uint64_t vtophys(uint64_t ttep,uint64_t va) {
 static const uint64_t slots[]={4,1,6};
 uint64_t p=vm_real_kernel_page_size;
 if(ttep!=root || va<userBase || (va-userBase)/p>=3)return 0;
 return slots[(va-userBase)/p]*p+(va-userBase)%p;
}
int physreadbuf(uint64_t pa,void* out,size_t n) {
 if(pa+n>sizeof(memory) || pa/vm_real_kernel_page_size==(uint64_t)failPhysicalSlot)return EIO;
 memcpy(out,memory+pa,n);return 0;
}
int physwritebuf(uint64_t pa,const void* in,size_t n) {
 if(pa+n>sizeof(memory) || pa/vm_real_kernel_page_size==(uint64_t)failPhysicalSlot)return EIO;
 memcpy(memory+pa,in,n);return 0;
}
// @PRODUCTION@
int main(int argc,char** argv) {
 bool baseline=argc>1 && strcmp(argv[1],"baseline")==0;
 for(int pass=0;pass<2;++pass) {
  size_t p=vm_real_kernel_page_size=pass ? 16384 : 4096;
  size_t n=p+24;uint64_t address=userBase+p-8;
  unsigned char *out=malloc(n), *input=malloc(n), *saved=malloc(n);
  for(size_t i=0;i<sizeof(memory);++i)memory[i]=(unsigned char)(i*17+i/p);
  for(size_t i=0;i<n;++i) { input[i]=(unsigned char)(i*7);saved[i]=memory[vtophys(root,address+i)]; }
  assert(vreadbuf(root,(void*)address,out,n)==0 && memcmp(out,saved,n)==0);
  procQueries=0;int rc=proc_vwritebuf(0x2000,(void*)address,input,n);
  if(baseline) { assert(rc!=0 && procQueries==2);assert(vreadbuf(root,(void*)address,out,n)==0 && memcmp(out,saved,n)==0); }
  else { assert(rc==0 && procQueries==1);assert(vreadbuf(root,(void*)address,out,n)==0 && memcmp(out,input,n)==0); }
  assert(vwritebuf(root,(void*)address,saved,n)==0);
  assert(vreadbuf(root,(void*)address,out,n)==0 && memcmp(out,saved,n)==0);
  failPhysicalSlot=1;assert(vreadbuf(root,(void*)address,out,n)!=0);assert(vwritebuf(root,(void*)address,input,n)!=0);failPhysicalSlot=-1;
  assert(vreadbuf(0,(void*)address,out,n)!=0);
  assert(vreadbuf(root,(void*)(userBase+3*p),out,1)!=0);
  assert(vreadbuf(root,(void*)address,out,0)==0);
  free(out);free(input);free(saved);
 }
 puts(baseline ? "BASELINE PASS: original proc writer defect reproduced (recursive dispatch); 4K/16K page reads/restoration checked"
               : "PRIMITIVES PASS: 4K/16K unaligned three-page transfers, write/read/restore, translation and physical failures");
}
