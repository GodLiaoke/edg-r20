#pragma once
#include <atomic>
#include <cstdint>
namespace espdiagnostics {
inline constexpr char Build[] = "sakura-hanabi-roothide-r18-player-ui";
inline constexpr uint64_t BuildToken() {
    uint64_t hash=14695981039346656037ULL;
    for (char c:Build) { if (!c) break; hash=(hash^static_cast<unsigned char>(c))*1099511628211ULL; }
    return hash;
}
inline constexpr bool BuildMatches(uint64_t token) { return token==BuildToken(); }
enum class Stage : uint32_t {
    Waiting, Paused, Backend, Canvas, World, Level, Actors, Controller,
    CameraManager, CameraRead, CameraEncrypted, CameraInvalid, NoEntities, Ready
};
inline std::atomic<Stage> Current{Stage::Waiting};
inline const char *Name(Stage value) {
    switch(value) {
        case Stage::Waiting:return "waiting-target";
        case Stage::Paused:return "paused";
        case Stage::Backend:return "backend";
        case Stage::Canvas:return "canvas";
        case Stage::World:return "world";
        case Stage::Level:return "level";
        case Stage::Actors:return "actors";
        case Stage::Controller:return "controller";
        case Stage::CameraManager:return "camera-manager";
        case Stage::CameraRead:return "camera-read";
        case Stage::CameraEncrypted:return "camera-encrypted";
        case Stage::CameraInvalid:return "camera-invalid";
        case Stage::NoEntities:return "no-entities";
        case Stage::Ready:return "frame-ready";
    }
    return "unknown";
}
inline const char *Label(Stage value) {
    switch(value) {
        case Stage::Waiting:return "等待游戏进程";
        case Stage::Paused:return "绘制已暂停";
        case Stage::Backend:return "内存后端未就绪";
        case Stage::Canvas:return "画布未就绪";
        case Stage::World:return "World 读取未通过";
        case Stage::Level:return "关卡读取未通过";
        case Stage::Actors:return "对象列表未通过";
        case Stage::Controller:return "控制器读取未通过";
        case Stage::CameraManager:return "相机对象未通过";
        case Stage::CameraRead:return "相机数据读取失败";
        case Stage::CameraEncrypted:return "相机数据带加密标记";
        case Stage::CameraInvalid:return "相机数值未通过";
        case Stage::NoEntities:return "当前帧没有绘制对象";
        case Stage::Ready:return "游戏绘制帧已生成";
    }
    return "等待数据";
}
class LogGate {
    bool first_ = true;
    Stage logged_ = Stage::Waiting;
    double last_ = 0;
public:
    bool Take(Stage stage,double now) {
        if (!first_ && now-last_<1.0) return false;
        if (!first_ && stage==logged_ && now-last_<5.0) return false;
        first_=false;logged_=stage;last_=now;return true;
    }
};
}
