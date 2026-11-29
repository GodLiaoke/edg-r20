#!/usr/bin/env python3
"""Compile actual launcher predicates/termination logic with notification/process fixtures."""
import argparse
from pathlib import Path
import subprocess
import tempfile

root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--baseline',type=Path);args=p.parse_args()
source=((args.baseline or root)/'Application/ESPOverlay/Sources/LauncherViewController.mm').read_text()
start=source.index('static BOOL RuntimeReady(void)')
predicates=source[start:source.index('static NSString *ExecutablePath',start)]
start=source.index('static void TerminateRuntimeChild(')
termination=source[start:source.index('static uint64_t RuntimeState(',start)]
with tempfile.TemporaryDirectory(prefix='sakura-lifecycle-') as directory:
    tmp=Path(directory)
    test=tmp/'test.cpp'
    test.write_text('''#include "ESPDiagnostics.h"
#include <cassert>
#include <iostream>
#include <map>
#include <string>
#include <cerrno>
#include <sys/types.h>
#include <sys/wait.h>
#include <signal.h>
using BOOL=bool;
static const char *kRuntimeBuildState="build",*kRuntimeReadyState="ready",*kRuntimeDSReadyState="backend",
    *kRuntimeRenderReadyState="render",*kHUDVisibleState="visible";
std::map<std::string,uint64_t> state;
uint64_t RuntimeState(const char *key){return state[key];}
pid_t published=42;
pid_t RuntimePID(){return published;}
bool alive=true;int kills=0;
bool RuntimePIDIsAlive(pid_t){return alive;}
int fixture_kill(pid_t,int signal){++kills;if(signal==SIGKILL)alive=false;return 0;}
pid_t fixture_waitpid(pid_t,int *,int){errno=ECHILD;return -1;}
void fixture_usleep(unsigned){}
#define kill fixture_kill
#define waitpid fixture_waitpid
#define usleep fixture_usleep
'''+predicates+termination+'''
int main(){
state={{"ready",1},{"backend",1},{"render",1},{"visible",1}};
#ifdef BASELINE
assert(RuntimeReady() && RuntimeBackendReady());
TerminateRuntimeChild(42);assert(alive && kills==1);
std::cout<<"BASELINE REPRODUCED: ready HUD reused without build check; ECHILD incorrectly treated as exited\\n";
#else
assert(!RuntimeReady() && !RuntimeBackendReady());
state[kRuntimeBuildState]=espdiagnostics::BuildToken()+1;
assert(!RuntimeReady() && !RuntimeBackendReady());
state[kRuntimeBuildState]=espdiagnostics::BuildToken();
assert(RuntimeReady() && RuntimeBackendReady());
state[kHUDVisibleState]=0;assert(!RuntimeReady() && RuntimeBackendReady());
published=-1;assert(!RuntimeReady() && !RuntimeBackendReady());
TerminateRuntimeChild(42);assert(!alive && kills==2);
std::cout<<"LIFECYCLE PASS: legacy/mismatched HUD replaced; same-build hidden HUD reusable; ECHILD still checks liveness\\n";
#endif
}
''')
    exe=tmp/'test'
    subprocess.run(['clang++','-std=c++17','-Wall','-Wextra','-fsanitize=address,undefined','-g',
        *(['-DBASELINE'] if args.baseline else []),'-I',str(root/'Application/ESPOverlay/ESP'),str(test),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
