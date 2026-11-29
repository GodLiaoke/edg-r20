#pragma once
#include <vector>
#include <array>
#include <cstdint>
#include <cstring>
#include <cmath>
#include <algorithm>
namespace hb {
struct CharacterVertex {float x,y,u,v;};
struct CharacterLayer {
    uint32_t id=0,kind=0;std::array<float,4> wave{};
    std::vector<uint8_t> image,mask;
    std::vector<CharacterVertex> base;
    std::vector<int16_t> poses;
    std::vector<uint16_t> topology;
};
struct CharacterMesh {size_t layer;std::vector<CharacterVertex> vertices;};
struct CharacterData {
    std::vector<CharacterLayer> layers;uint32_t frameCount=0;float period=0;
    bool Parse(const void* bytes,size_t length) {
        layers.clear();frameCount=0;period=0;
        struct Reader {const uint8_t* p;size_t left;const void* Take(size_t n){if(n>left)return nullptr;auto* b=p;p+=n;left-=n;return b;}
            bool Read(void* v,size_t n){auto* b=Take(n);if(!b)return false;memcpy(v,b,n);return true;}} r{(const uint8_t*)bytes,length};
        auto* magic=r.Take(8);uint32_t count=0;
        if(!magic||memcmp(magic,"HBC0001",8)||!r.Read(&count,4)||!r.Read(&period,4)||!r.Read(&frameCount,4)||count>128||!count||frameCount<2||frameCount>2048||!std::isfinite(period)||period<=0)return false;
        std::vector<CharacterLayer> parsed;
        for(uint32_t i=0;i<count;++i){CharacterLayer l;uint32_t n=0,indices=0,png=0,mask=0;
            if(!r.Read(&l.id,4)||!r.Read(&n,4)||!r.Read(&indices,4)||!r.Read(&png,4)||!r.Read(&mask,4)||!r.Read(&l.kind,4)||!r.Read(l.wave.data(),16)||!n||n>16384||indices>65535||indices%3||png>32*1024*1024||mask>32*1024*1024)return false;
            for(float v:l.wave)if(!std::isfinite(v))return false;
            auto* p=(const uint8_t*)r.Take(png);if(!p)return false;l.image.assign(p,p+png);p=(const uint8_t*)r.Take(mask);if(!p)return false;l.mask.assign(p,p+mask);
            if(size_t(frameCount)*n*2>32*1024*1024)return false;
            l.base.resize(n);l.topology.resize(indices);l.poses.resize(size_t(frameCount)*n*2);
            if(!r.Read(l.base.data(),n*sizeof(CharacterVertex))||!r.Read(l.topology.data(),indices*2)||!r.Read(l.poses.data(),l.poses.size()*2))return false;
            for(auto v:l.base)if(!std::isfinite(v.x)||!std::isfinite(v.y)||!std::isfinite(v.u)||!std::isfinite(v.v))return false;
            for(auto index:l.topology)if(index>=n)return false;parsed.push_back(std::move(l));
        }
        if(r.left)return false;layers=std::move(parsed);return true;
    }
    std::vector<CharacterMesh> Pose(float time) const {
        std::vector<CharacterMesh> meshes;if(layers.empty()||!std::isfinite(time))return meshes;
        float at=std::fmod(std::max(time,0.f),period)/period*(frameCount-1),k=at-floorf(at);size_t a=size_t(at),b=std::min(a+1,size_t(frameCount-1));
        std::vector<CharacterVertex> clip;uint32_t clipEnd=UINT32_MAX;
        for(size_t li=0;li<layers.size();++li){const auto& l=layers[li];size_t n=l.base.size();auto posed=l.base;
            for(size_t j=0;j<n;++j){posed[j].x+=(l.poses[a*n*2+j*2]*(1-k)+l.poses[b*n*2+j*2]*k)/32;posed[j].y+=(l.poses[a*n*2+j*2+1]*(1-k)+l.poses[b*n*2+j*2+1]*k)/32;}
            if(l.kind==3){clip.clear();for(auto i:l.topology)clip.push_back(posed[i]);clipEnd=(uint32_t)l.wave[0];continue;}
            CharacterMesh mesh{li,{}};
            if(clip.empty()){for(auto i:l.topology)mesh.vertices.push_back(posed[i]);}
            else {
                auto side=[](const CharacterVertex& p,const CharacterVertex& q,const CharacterVertex& r){return(q.x-p.x)*(r.y-p.y)-(q.y-p.y)*(r.x-p.x);};
                for(size_t ci=0;ci+2<clip.size();ci+=3){float sign=side(clip[ci],clip[ci+1],clip[ci+2])>=0?1.f:-1.f;
                    for(size_t ti=0;ti+2<l.topology.size();ti+=3){std::vector<CharacterVertex> polygon{posed[l.topology[ti]],posed[l.topology[ti+1]],posed[l.topology[ti+2]]};
                        for(int edge=0;edge<3&&!polygon.empty();++edge){auto p=clip[ci+edge],q=clip[ci+(edge+1)%3];std::vector<CharacterVertex> next;auto previous=polygon.back();float before=side(p,q,previous)*sign;
                            for(auto current:polygon){float after=side(p,q,current)*sign;if((before>=0)!=(after>=0)){float f=before/(before-after);next.push_back({previous.x+(current.x-previous.x)*f,previous.y+(current.y-previous.y)*f,previous.u+(current.u-previous.u)*f,previous.v+(current.v-previous.v)*f});}if(after>=0)next.push_back(current);previous=current;before=after;}polygon=std::move(next);
                        }
                        for(size_t j=1;j+1<polygon.size();++j){mesh.vertices.push_back(polygon[0]);mesh.vertices.push_back(polygon[j]);mesh.vertices.push_back(polygon[j+1]);}
                        if(mesh.vertices.size()>65536)return {};
                    }
                }
            }
            if(l.id==clipEnd){clip.clear();clipEnd=UINT32_MAX;}if(!mesh.vertices.empty())meshes.push_back(std::move(mesh));
        }return meshes;
    }
};
}
