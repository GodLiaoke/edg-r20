#!/usr/bin/env python3
from pathlib import Path
import subprocess,tempfile,argparse
p=argparse.ArgumentParser();p.add_argument("--baseline",type=Path);a=p.parse_args()
R=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='sakura-hud-recovery-') as directory:
 exe=Path(directory)/'test'
 source=R/'Tests/HUDRecoveryTests.cpp'
 if a.baseline:
  text=(a.baseline/'Application/ESPOverlay/ESP/HUD/DrawGameView.mm').read_text()
  start=text.index('                    const bool frameHadSuccessfulReads =')
  end=text.index('                    // EndFrame rejects',start)
  block=text[start:end].replace('self.consecutiveReadFailureFrames','failures')
  source=Path(directory)/'baseline.cpp'
  source.write_text('#include <cassert>\n#include <iostream>\nunsigned resets=0;void DSTargetReset(){++resets;}\nint main(){unsigned failures=0;unsigned long libbase=1;bool g_initialized=true;struct Stats{unsigned successfulReads,failedReads;};Stats beforeReads{0,0},afterReads{1,0};bool currentFrameValid=false;for(int frame=0;frame<9000;++frame){\n'+block+'\n}assert(resets==1125);std::cout<<"BASELINE REPRODUCED: 9000 invalid data frames caused 1125 target resets despite successful reads\\n";}')
 subprocess.run(['clang++' ,'-std=c++17','-Wall','-Wextra','-fsanitize=address,undefined','-g','-I',str(R/'Application/ESPOverlay/ESP'),str(source),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
