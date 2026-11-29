#pragma once
#include <atomic>
#include <cmath>
#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>

namespace huddiscovery {
struct Scope {
    uint64_t generation=0,base=0,world=0,level=0;
    bool operator==(const Scope &b) const {return generation==b.generation&&base==b.base&&world==b.world&&level==b.level;}
};
// One metadata scan in flight, one immutable result. Never queues display frames.
template<class Snapshot> class Latest {
    mutable std::mutex mutex_;
    Scope scope_{};
    std::atomic_uint64_t epoch_{1};
    bool running_=false;
    double next_=0,last_=0,publishedAt_=0;
    std::shared_ptr<const Snapshot> published_;
public:
    struct Request { Scope scope; uint64_t epoch; };
    std::optional<Request> Begin(Scope scope,double now) {
        std::lock_guard<std::mutex> lock(mutex_);
        if(!(scope==scope_) || !std::isfinite(now) || now<last_) {
            scope_=scope;epoch_.fetch_add(1);published_.reset();next_=0;
        }
        last_=now;
        if(running_ || !std::isfinite(now) || now<next_) return {};
        running_=true;return Request{scope,epoch_.load()};
    }
    bool Current(const Request &request) const {return epoch_.load()==request.epoch;}
    void Complete(const Request &request,std::shared_ptr<const Snapshot> snapshot,double now) {
        std::lock_guard<std::mutex> lock(mutex_);
        running_=false;
        if(Current(request) && request.scope==scope_) {
            // Metadata addresses do not drive projection; camera, positions and
            // bones are read live. A slower discovery cadence prevents a full
            // actor/class scan from repeatedly competing with display reads.
            published_=std::move(snapshot);publishedAt_=now;next_=now+(published_?.75:.05);
        }
    }
    std::shared_ptr<const Snapshot> Get(Scope scope,double now) const {
        std::lock_guard<std::mutex> lock(mutex_);
        if(!(scope==scope_) || !std::isfinite(now) || now<publishedAt_ || now-publishedAt_>3.0)return {};
        return published_;
    }
    void Cancel() {
        std::lock_guard<std::mutex> lock(mutex_);
        if(published_ || scope_.world) {scope_={};epoch_.fetch_add(1);published_.reset();next_=0;}
    }
};
}
