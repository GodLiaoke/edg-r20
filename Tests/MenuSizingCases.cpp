#include "ui/shell.h"
#include <cmath>
#include <cstdio>
int main() {
    int failures=0;
    for(auto screen:{ImVec2(2532,1170),ImVec2(1170,2532),ImVec2(2388,1668),ImVec2(1334,750)}) {
        const auto size=hb::MenuSize(screen);
        const bool fits=size.x<=screen.x*.84f+.01f && size.y<=screen.y*.74f+.01f &&
            std::abs(size.x/size.y-1050.f/680.f)<.001f;
        if(!fits) ++failures;
        printf("%s screen=%.0fx%.0f menu=%.1fx%.1f height=%.1f%%\n",fits?"PASS":"FAIL",screen.x,screen.y,size.x,size.y,size.y/screen.y*100.f);
    }
    printf("MENU SIZE %s: failures=%d\n",failures?"FAIL":"PASS",failures);
    return failures?1:0;
}
